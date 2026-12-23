using System.Diagnostics;
using System.Text.Json;
using Microsoft.Playwright;

namespace PdfEnginePrototype;

internal sealed class RenderRequest
{
    public string Input { get; set; } = "";
    public string Output { get; set; } = "";
}

internal static class Program
{
    // Renders every requested fixture in one browser process so startup cost is visible.
    private static async Task<int> Main(string[] args)
    {
        if (args.Length != 2)
        {
            Console.Error.WriteLine("Usage: Browser <chromium|chrome|msedge> <requests.json>");
            return 2;
        }

        var channel = args[0];
        var requests = JsonSerializer.Deserialize<RenderRequest[]>(
            await File.ReadAllTextAsync(args[1]),
            new JsonSerializerOptions { PropertyNameCaseInsensitive = true })
            ?? throw new InvalidDataException("The render request file is empty.");
        var results = new List<object>();
        using var playwright = await Playwright.CreateAsync();
        var launchOptions = new BrowserTypeLaunchOptions { Headless = true };
        if (channel != "chromium")
        {
            launchOptions.Channel = channel;
        }

        await using var browser = await playwright.Chromium.LaunchAsync(launchOptions);
        Console.WriteLine($"BROWSER_VERSION={browser.Version}");
        foreach (var request in requests)
        {
            var page = await browser.NewPageAsync();
            var stopwatch = Stopwatch.StartNew();
            await page.GotoAsync(new Uri(request.Input).AbsoluteUri, new() { WaitUntil = WaitUntilState.NetworkIdle });
            await page.EvaluateAsync("document.fonts.ready");
            var overflow = await page.EvaluateAsync<object>("""
                Array.from(document.querySelectorAll('.slide')).map((slide, index) => ({
                  slide: index + 1,
                  clientHeight: slide.clientHeight,
                  scrollHeight: slide.scrollHeight,
                  clientWidth: slide.clientWidth,
                  scrollWidth: slide.scrollWidth,
                  overflow: slide.scrollHeight > slide.clientHeight || slide.scrollWidth > slide.clientWidth
                }))
                """);
            await page.PdfAsync(new()
            {
                Path = request.Output,
                PrintBackground = true,
                PreferCSSPageSize = true,
                Tagged = true
            });
            stopwatch.Stop();
            results.Add(new
            {
                input = request.Input,
                output = request.Output,
                elapsedMilliseconds = stopwatch.ElapsedMilliseconds,
                overflow
            });
            await page.CloseAsync();
        }

        Console.WriteLine("METRICS_JSON=" + JsonSerializer.Serialize(results));
        return 0;
    }
}
