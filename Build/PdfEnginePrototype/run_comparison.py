#!/usr/bin/env python3
"""Throwaway cross-platform PDF engine comparison for Deck issue 136."""

from __future__ import annotations

import functools
import http.server
import json
import os
import platform
import shutil
import subprocess
import sys
import threading
import time
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent
OUTPUT = ROOT / "output"
TOOLS = ROOT / ".tools"
VENV = TOOLS / "venv"
BROWSERS = TOOLS / "playwright-browsers"
BROWSER_PROJECT = ROOT / "Browser" / "Browser.csproj"
BROWSER_DLL = ROOT / "Browser" / "bin" / "Debug" / "net8.0" / "Browser.dll"
IS_WINDOWS = platform.system() == "Windows"
VENV_PYTHON = VENV / ("Scripts/python.exe" if IS_WINDOWS else "bin/python")


def run(command: list[str], env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    print("+", " ".join(str(part) for part in command), flush=True)
    return subprocess.run(command, check=True, text=True, capture_output=True, env=env)


def timed_step(metrics: list[dict], name: str, action) -> None:
    started = time.monotonic()
    action()
    metrics.append({"name": name, "seconds": round(time.monotonic() - started, 3)})


def directory_size(path: Path) -> int:
    return sum(file.stat().st_size for file in path.rglob("*") if file.is_file()) if path.exists() else 0


def setup() -> None:
    TOOLS.mkdir(exist_ok=True)
    metrics: list[dict] = []
    system = platform.system()
    if system == "Linux":
        timed_step(metrics, "Install WeasyPrint native libraries", lambda: run([
            "sudo", "apt-get", "update", "-qq"
        ]) and run([
            "sudo", "apt-get", "install", "-y", "-qq", "libpango-1.0-0", "libpangoft2-1.0-0", "libharfbuzz-subset0"
        ]))
    elif system == "Darwin":
        timed_step(metrics, "Install WeasyPrint native libraries", lambda: run(["brew", "install", "pango"]))

    def install_python() -> None:
        run([sys.executable, "-m", "venv", str(VENV)])
        packages = ["pymupdf==1.26.7"]
        if not IS_WINDOWS:
            packages.append("weasyprint==70.0")
        run([str(VENV_PYTHON), "-m", "pip", "install", "--disable-pip-version-check", *packages])

    timed_step(metrics, "Install pinned Python packages", install_python)
    if IS_WINDOWS:
        def install_weasyprint() -> None:
            archive = TOOLS / "weasyprint.zip"
            destination = TOOLS / "weasyprint"
            urllib.request.urlretrieve(
                "https://github.com/Kozea/WeasyPrint/releases/download/v70.0/weasyprint-windows-onedir.zip",
                archive,
            )
            with zipfile.ZipFile(archive) as bundle:
                bundle.extractall(destination)

        timed_step(metrics, "Install WeasyPrint 70.0 executable", install_weasyprint)

    timed_step(metrics, "Restore and build Playwright 1.66.1", lambda: run(["dotnet", "build", str(BROWSER_PROJECT)]))
    environment = os.environ.copy()
    environment["PLAYWRIGHT_BROWSERS_PATH"] = str(BROWSERS)
    timed_step(metrics, "Install matching Playwright Chromium", lambda: run([
        "pwsh", "-NoProfile", "-File", str(BROWSER_DLL.parent / "playwright.ps1"), "install", "chromium"
    ], environment))
    (OUTPUT / "metrics").mkdir(parents=True, exist_ok=True)
    (OUTPUT / "metrics" / "setup.json").write_text(json.dumps({
        "platform": platform.platform(),
        "machine": platform.machine(),
        "steps": metrics,
        "pythonEnvironmentBytes": directory_size(VENV),
        "weasyPrintExecutableBytes": directory_size(TOOLS / "weasyprint"),
        "playwrightBrowserBytes": directory_size(BROWSERS),
    }, indent=2), encoding="utf-8")


def prepare_fixtures(remote_base: str) -> list[tuple[str, Path]]:
    prepared = OUTPUT / "prepared"
    prepared.mkdir(parents=True, exist_ok=True)
    shutil.copytree(ROOT / "assets", prepared / "assets", dirs_exist_ok=True)
    requests = []
    for layout in ("landscape", "portrait"):
        css = (ROOT / "fixture.css").read_text(encoding="utf-8")
        css = css.replace("__ORIENTATION__", layout)
        css = css.replace("__SLIDE_HEIGHT__", "7.7in" if layout == "landscape" else "10.2in")
        css = css.replace("__CONTENT_HEIGHT__", "7.7in" if layout == "landscape" else "6.5in")
        (prepared / f"fixture-{layout}.css").write_text(css, encoding="utf-8")
        html = (ROOT / "fixture.html").read_text(encoding="utf-8").replace("__LAYOUT__", layout).replace("__REMOTE_BASE__", remote_base)
        html = html.replace("fixture.css", f"fixture-{layout}.css")
        path = prepared / f"{layout}.html"
        path.write_text(html, encoding="utf-8")
        requests.append((layout, path))
    css = (ROOT / "fixture.css").read_text(encoding="utf-8").replace("__ORIENTATION__", "landscape")
    css = css.replace("__SLIDE_HEIGHT__", "7.7in").replace("__CONTENT_HEIGHT__", "7.7in")
    css += "\n.slide { break-inside: auto !important; }\n"
    (prepared / "fixture-overflow.css").write_text(css, encoding="utf-8")
    html = (ROOT / "overflow.html").read_text(encoding="utf-8").replace("fixture.css", "fixture-overflow.css")
    path = prepared / "overflow.html"
    path.write_text(html, encoding="utf-8")
    requests.append(("overflow", path))
    return requests


def render() -> None:
    (OUTPUT / "pdf").mkdir(parents=True, exist_ok=True)
    (OUTPUT / "metrics").mkdir(parents=True, exist_ok=True)
    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(ROOT / "assets"))
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    remote_base = f"http://127.0.0.1:{server.server_port}"
    fixtures = prepare_fixtures(remote_base)
    environment = os.environ.copy()
    environment["PLAYWRIGHT_BROWSERS_PATH"] = str(BROWSERS)
    environment["DOTNET_ROLL_FORWARD"] = "Major"
    all_metrics = {}
    try:
        for engine in ("chromium", "chrome", "msedge", "weasyprint"):
            engine_metrics = {"runs": [], "errors": []}
            all_metrics[engine] = engine_metrics
            requests = [{"input": str(path), "output": str(OUTPUT / "pdf" / f"{engine}-{layout}-run{run_number}.pdf")}
                        for layout, path in fixtures for run_number in ((1, 2) if layout != "overflow" else (1,))]
            if engine != "weasyprint":
                request_path = OUTPUT / "metrics" / f"{engine}-requests.json"
                request_path.write_text(json.dumps(requests), encoding="utf-8")
                try:
                    started = time.monotonic()
                    result = run(["dotnet", str(BROWSER_DLL), engine, str(request_path)], environment)
                    engine_metrics["seconds"] = round(time.monotonic() - started, 3)
                    for line in result.stdout.splitlines():
                        if line.startswith("BROWSER_VERSION="):
                            engine_metrics["browserVersion"] = line.removeprefix("BROWSER_VERSION=")
                        elif line.startswith("METRICS_JSON="):
                            engine_metrics["runs"] = json.loads(line.removeprefix("METRICS_JSON="))
                    engine_metrics["stderr"] = result.stderr
                except (subprocess.CalledProcessError, FileNotFoundError) as error:
                    engine_metrics["errors"].append(str(error))
                    if isinstance(error, subprocess.CalledProcessError):
                        engine_metrics["stderr"] = error.stderr
                continue

            executable = (TOOLS / "weasyprint" / "onedir" / "weasyprint" / "weasyprint.exe") if IS_WINDOWS else (VENV / "bin" / "weasyprint")
            for request in requests:
                try:
                    started = time.monotonic()
                    result = run([str(executable), request["input"], request["output"]])
                    engine_metrics["runs"].append({**request, "elapsedMilliseconds": round((time.monotonic() - started) * 1000, 3), "stderr": result.stderr})
                except subprocess.CalledProcessError as error:
                    engine_metrics["errors"].append(str(error))
                    engine_metrics["stderr"] = error.stderr
    finally:
        server.shutdown()
    (OUTPUT / "metrics" / "render.json").write_text(json.dumps(all_metrics, indent=2), encoding="utf-8")
    run([str(VENV_PYTHON), str(ROOT / "inspect_pdfs.py")])


def main() -> None:
    command = sys.argv[1] if len(sys.argv) > 1 else "all"
    if command in ("all", "setup"):
        setup()
    if command in ("all", "render"):
        render()
    if command not in ("all", "setup", "render"):
        raise SystemExit("Usage: python3 run_comparison.py [all|setup|render]")


if __name__ == "__main__":
    main()
