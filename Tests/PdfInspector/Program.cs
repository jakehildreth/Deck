using System.Text.Json;
using iText.Kernel.Pdf;
using iText.Kernel.Pdf.Canvas.Parser;
using iText.Kernel.Pdf.Canvas.Parser.Data;
using iText.Kernel.Pdf.Canvas.Parser.Listener;
using iText.Kernel.Pdf.Xobject;
using SixLabors.ImageSharp;
using SixLabors.ImageSharp.PixelFormats;

namespace Deck.Tests.PdfInspector;

internal static class Program
{
    // Emit only independent PDF facts so Pester never inspects renderer internals.
    private static int Main(string[] args)
    {
        if (args.Length != 1)
        {
            Console.Error.WriteLine("Usage: PdfInspector <document.pdf>");
            return 2;
        }

        using var document = new PdfDocument(new PdfReader(args[0]));
        var result = new
        {
            NumberOfPages = document.GetNumberOfPages(),
            Pages = Enumerable.Range(1, document.GetNumberOfPages()).Select(number =>
            {
                var page = document.GetPage(number);
                var size = page.GetPageSize();
                var links = page.GetAnnotations()
                    .Select(annotation => annotation.GetPdfObject().GetAsDictionary(PdfName.A)?.GetAsString(PdfName.URI)?.GetValue())
                    .Where(uri => uri is not null)
                    .Select(uri => new { Uri = uri });
                var textRunListener = new TextRunListener();
                new PdfCanvasProcessor(textRunListener).ProcessPageContent(page);
                var resources = page.GetResources();
                var images = resources.GetResourceNames(PdfName.XObject)
                    .Select(name => resources.GetResourceObject(PdfName.XObject, name))
                    .OfType<PdfStream>()
                    .Select(stream => new PdfImageXObject(stream))
                    .Select(image => new { Width = image.GetWidth(), Height = image.GetHeight(), FirstPixel = GetFirstPixel(image) });
                var altTexts = Enumerable.Range(1, document.GetNumberOfPdfObjects())
                    .Select(document.GetPdfObject)
                    .OfType<PdfDictionary>()
                    .Where(item => item.Get(PdfName.Pg) == page.GetPdfObject() && item.Get(PdfName.Alt) is not null)
                    .Select(item => item.GetAsString(PdfName.Alt).ToUnicodeString());
                return new
                {
                    Width = size.GetWidth(),
                    Height = size.GetHeight(),
                    Text = PdfTextExtractor.GetTextFromPage(page),
                    Links = links,
                    Images = images,
                    AltTexts = altTexts,
                    TextRuns = textRunListener.Runs
                };
            })
        };
        Console.WriteLine(JsonSerializer.Serialize(result));
        return 0;
    }

    // Decode the first RGB sample without comparing renderer implementation details.
    private static string GetFirstPixel(PdfImageXObject image)
    {
        using var bitmap = Image.Load<Rgba32>(image.GetImageBytes());
        var pixel = bitmap[0, 0];
        return $"#{pixel.R:x2}{pixel.G:x2}{pixel.B:x2}";
    }
}

internal sealed record TextRunFact(string Text, float X, float EndX, float Y, float FontSize, float[]? FillColor, string FontName);

internal sealed class TextRunListener : IEventListener
{
    private float lastEnd;

    public List<TextRunFact> Runs { get; } = [];

    // Capture only rendered text facts; layout and color remain PDF-derived evidence.
    public void EventOccurred(IEventData data, EventType type)
    {
        if (type != EventType.RENDER_TEXT || data is not TextRenderInfo info)
        {
            return;
        }

        var start = info.GetBaseline().GetStartPoint();
        var end = info.GetBaseline().GetEndPoint().Get(0);
        var fillColor = info.GetGraphicsState().GetFillColor()?.GetColorValue();
        var fontName = info.GetFont().GetFontProgram().GetFontNames().GetFontName();
        if (Runs.Count > 0 && Math.Abs(start.Get(0) - lastEnd) < 0.01f)
        {
            var previous = Runs[^1];
            if (Math.Abs(previous.Y - start.Get(1)) < 0.01f && previous.FontName == fontName &&
                ((previous.FillColor is null && fillColor is null) || previous.FillColor?.SequenceEqual(fillColor) == true))
            {
                Runs[^1] = previous with { Text = previous.Text + info.GetText(), EndX = end };
                lastEnd = end;
                return;
            }
        }

        var fontSize = info.GetFontSize() * Math.Abs(info.GetGraphicsState().GetCtm().Get(0));
        Runs.Add(new TextRunFact(info.GetText(), start.Get(0), end, start.Get(1), fontSize, fillColor, fontName));
        lastEnd = end;
    }

    // Restrict processing to text events so image and clipping facts stay independent.
    public ICollection<EventType> GetSupportedEvents()
    {
        return [EventType.RENDER_TEXT];
    }
}
