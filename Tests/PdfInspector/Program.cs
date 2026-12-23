using System.Text.Json;
using iText.Kernel.Pdf;
using iText.Kernel.Pdf.Canvas.Parser;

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
                return new
                {
                    Width = size.GetWidth(),
                    Height = size.GetHeight(),
                    Text = PdfTextExtractor.GetTextFromPage(page)
                };
            })
        };
        Console.WriteLine(JsonSerializer.Serialize(result));
        return 0;
    }
}
