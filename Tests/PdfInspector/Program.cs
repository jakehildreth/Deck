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
                var contentListener = new PageContentListener();
                new PdfCanvasProcessor(contentListener).ProcessPageContent(page);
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
                    Images = contentListener.Images,
                    AltTexts = altTexts,
                    TextRuns = contentListener.Runs,
                    Paths = contentListener.Paths
                };
            })
        };
        Console.WriteLine(JsonSerializer.Serialize(result));
        return 0;
    }

    // Decode the first RGB sample without comparing renderer implementation details.
    internal static string GetFirstPixel(PdfImageXObject image)
    {
        using var bitmap = Image.Load<Rgba32>(image.GetImageBytes());
        var pixel = bitmap[0, 0];
        return $"#{pixel.R:x2}{pixel.G:x2}{pixel.B:x2}";
    }
}

internal sealed record TextRunFact(string Text, float X, float EndX, float Y, float FontSize, float[]? FillColor, string FontName);

internal sealed record PathFact(float X, float Y, float Width, float Height, float[]? FillColor, float[]? StrokeColor, string Operation);

internal sealed record ImageFact(float Width, float Height, string FirstPixel, float X, float Y, float DisplayWidth, float DisplayHeight);

internal sealed class PageContentListener : IEventListener
{
    private float lastEnd;

    public List<TextRunFact> Runs { get; } = [];

    public List<PathFact> Paths { get; } = [];

    public List<ImageFact> Images { get; } = [];

    // Capture rendered text, images, and path bounds without consulting renderer internals.
    public void EventOccurred(IEventData data, EventType type)
    {
        if (type == EventType.RENDER_IMAGE && data is ImageRenderInfo imageInfo)
        {
            var image = imageInfo.GetImage();
            var matrix = imageInfo.GetImageCtm();
            var displayWidth = Math.Sqrt(Math.Pow(matrix.Get(iText.Kernel.Geom.Matrix.I11), 2) + Math.Pow(matrix.Get(iText.Kernel.Geom.Matrix.I12), 2));
            var displayHeight = Math.Sqrt(Math.Pow(matrix.Get(iText.Kernel.Geom.Matrix.I21), 2) + Math.Pow(matrix.Get(iText.Kernel.Geom.Matrix.I22), 2));
            Images.Add(new ImageFact(image.GetWidth(), image.GetHeight(), Program.GetFirstPixel(image),
                matrix.Get(iText.Kernel.Geom.Matrix.I31), matrix.Get(iText.Kernel.Geom.Matrix.I32),
                (float)displayWidth, (float)displayHeight));
            return;
        }
        if (type == EventType.RENDER_PATH && data is PathRenderInfo pathInfo)
        {
            CapturePath(pathInfo);
            return;
        }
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

    // Transform path vertices into page coordinates for independent geometry assertions.
    private void CapturePath(PathRenderInfo info)
    {
        var matrix = info.GetGraphicsState().GetCtm();
        var points = info.GetPath().GetSubpaths()
            .SelectMany(subpath => subpath.GetSegments())
            .SelectMany(segment => segment.GetBasePoints())
            .Select(point => new
            {
                X = matrix.Get(iText.Kernel.Geom.Matrix.I11) * point.GetX() + matrix.Get(iText.Kernel.Geom.Matrix.I21) * point.GetY() + matrix.Get(iText.Kernel.Geom.Matrix.I31),
                Y = matrix.Get(iText.Kernel.Geom.Matrix.I12) * point.GetX() + matrix.Get(iText.Kernel.Geom.Matrix.I22) * point.GetY() + matrix.Get(iText.Kernel.Geom.Matrix.I32)
            })
            .ToArray();
        if (points.Length == 0)
        {
            return;
        }

        var minimumX = points.Min(point => point.X);
        var maximumX = points.Max(point => point.X);
        var minimumY = points.Min(point => point.Y);
        var maximumY = points.Max(point => point.Y);
        Paths.Add(new PathFact((float)minimumX, (float)minimumY, (float)(maximumX - minimumX),
            (float)(maximumY - minimumY), info.GetGraphicsState().GetFillColor()?.GetColorValue(),
            info.GetGraphicsState().GetStrokeColor()?.GetColorValue(), info.GetOperation().ToString()));
    }

    // Request text, images, and vector paths so rendered facts remain observable.
    public ICollection<EventType> GetSupportedEvents()
    {
        return [EventType.RENDER_TEXT, EventType.RENDER_PATH, EventType.RENDER_IMAGE];
    }
}
