#!/usr/bin/env python3
"""Extract comparable PDF facts and render pages for visual inspection."""

from __future__ import annotations

import hashlib
import json
import re
from pathlib import Path

import pymupdf

ROOT = Path(__file__).resolve().parent
PDF_DIR = ROOT / "output" / "pdf"
RENDER_DIR = ROOT / "output" / "renders"


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def inspect(path: Path) -> dict:
    document = pymupdf.open(path)
    pages = []
    render_hashes = []
    destination = RENDER_DIR / path.stem
    destination.mkdir(parents=True, exist_ok=True)
    for index, page in enumerate(document):
        text = page.get_text()
        drawing = page.get_text("dict")
        colors = sorted({span["color"] for block in drawing["blocks"] if "lines" in block
                         for line in block["lines"] for span in line["spans"]})
        pixmap = page.get_pixmap(matrix=pymupdf.Matrix(1, 1), alpha=False)
        pixmap.save(destination / f"page-{index + 1}.png")
        render_hashes.append(sha256(pixmap.samples))
        pages.append({
            "number": index + 1,
            "widthPoints": round(page.rect.width, 2),
            "heightPoints": round(page.rect.height, 2),
            "text": text,
            "links": [link.get("uri") for link in page.get_links() if link.get("uri")],
            "images": len(page.get_images(full=True)),
            "fonts": sorted({font[3] for font in page.get_fonts(full=True)}),
            "textColors": colors,
            "renderSha256": render_hashes[-1],
        })
    match = re.match(r"(.+)-(landscape|portrait|overflow)-run(\d)", path.stem)
    engine, layout, run_number = match.groups()
    return {
        "engine": engine,
        "layout": layout,
        "run": int(run_number),
        "file": path.name,
        "bytes": path.stat().st_size,
        "pdfSha256": sha256(path.read_bytes()),
        "pageCount": len(document),
        "expectedPageCount": 1 if layout == "overflow" else 3,
        "containsDeckTitle": any("Deck PDF engine prototype" in page["text"] for page in pages),
        "containsNotes": any("speaker notes" in page["text"] or "Content notes" in page["text"] for page in pages),
        "containsOverflowMarker": any("OVERFLOW_END_MARKER" in page["text"] for page in pages),
        "pages": pages,
        "renderHashes": render_hashes,
    }


def main() -> None:
    results = [inspect(path) for path in sorted(PDF_DIR.glob("*.pdf"))]
    comparisons = []
    for first in results:
        if first["run"] != 1:
            continue
        second = next((item for item in results if item["engine"] == first["engine"]
                       and item["layout"] == first["layout"] and item["run"] == 2), None)
        if second:
            comparisons.append({
                "engine": first["engine"],
                "layout": first["layout"],
                "pdfBytesEqual": first["pdfSha256"] == second["pdfSha256"],
                "renderedPagesEqual": first["renderHashes"] == second["renderHashes"],
            })
    report = {"documents": results, "repeatability": comparisons}
    output = ROOT / "output" / "inspection.json"
    output.write_text(json.dumps(report, indent=2), encoding="utf-8")
    lines = ["# PDF engine prototype summary", "", "| Engine | Layout | Pages | Links | Images | Colors | Repeat render |", "|---|---|---:|---:|---:|---:|---|"]
    for item in results:
        if item["run"] != 1:
            continue
        repeat = next((entry for entry in comparisons if entry["engine"] == item["engine"] and entry["layout"] == item["layout"]), None)
        lines.append("| {engine} | {layout} | {pages} | {links} | {images} | {colors} | {repeat} |".format(
            engine=item["engine"], layout=item["layout"], pages=item["pageCount"],
            links=sum(len(page["links"]) for page in item["pages"]),
            images=max(page["images"] for page in item["pages"]),
            colors=len(set().union(*(set(page["textColors"]) for page in item["pages"]))),
            repeat="same" if repeat and repeat["renderedPagesEqual"] else "different" if repeat else "n/a",
        ))
    (ROOT / "output" / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(json.dumps({"documents": len(results), "repeatability": comparisons}, indent=2))


if __name__ == "__main__":
    main()
