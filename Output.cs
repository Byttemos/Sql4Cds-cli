using System.Data.Common;
using System.Text.Json;

namespace Sql4CdsCli;

public enum OutputFormat { Auto, Human, Tsv, Json }

public static class Output
{
    public static void Render(DbDataReader reader, OutputFormat requested)
    {
        var fmt = requested == OutputFormat.Auto
            ? (Console.IsOutputRedirected ? OutputFormat.Tsv : OutputFormat.Human)
            : requested;

        var first = true;
        do
        {
            if (!first)
            {
                if (fmt == OutputFormat.Json) Console.WriteLine();
                else Console.WriteLine();
            }
            first = false;

            var cols = Enumerable.Range(0, reader.FieldCount).Select(reader.GetName).ToArray();
            switch (fmt)
            {
                case OutputFormat.Json:  RenderJson(reader, cols); break;
                case OutputFormat.Tsv:   RenderTsv(reader, cols);  break;
                default:                 RenderHuman(reader, cols); break;
            }
        } while (reader.NextResult());
    }

    static void RenderTsv(DbDataReader r, string[] cols)
    {
        Console.WriteLine(string.Join('\t', cols));
        while (r.Read())
            Console.WriteLine(string.Join('\t', Enumerable.Range(0, cols.Length).Select(i => Fmt(r.GetValue(i)))));
    }

    static void RenderJson(DbDataReader r, string[] cols)
    {
        var sb = new System.Text.StringBuilder();
        sb.Append('[');
        var first = true;
        while (r.Read())
        {
            if (!first) sb.Append(',');
            first = false;
            var dict = new Dictionary<string, object?>();
            for (var i = 0; i < cols.Length; i++)
            {
                var v = r.GetValue(i);
                dict[cols[i]] = v is DBNull ? null : v;
            }
            sb.Append(JsonSerializer.Serialize(dict));
        }
        sb.Append(']');
        Console.WriteLine(sb);
    }

    static void RenderHuman(DbDataReader r, string[] cols)
    {
        // Buffer rows so we can size columns. Cheap for typical interactive query sizes.
        var rows = new List<string[]>();
        while (r.Read())
            rows.Add(Enumerable.Range(0, cols.Length).Select(i => Fmt(r.GetValue(i))).ToArray());

        var widths = cols.Select((c, i) => Math.Max(c.Length,
            rows.Select(row => row[i].Length).DefaultIfEmpty(0).Max())).ToArray();

        Console.WriteLine(string.Join(" │ ", cols.Select((c, i) => c.PadRight(widths[i]))));
        Console.WriteLine(string.Join("─┼─", widths.Select(w => new string('─', w))));
        foreach (var row in rows)
            Console.WriteLine(string.Join(" │ ", row.Select((v, i) => v.PadRight(widths[i]))));
        Console.WriteLine();
        Console.WriteLine($"({rows.Count} row{(rows.Count == 1 ? "" : "s")})");
    }

    static string Fmt(object? v) => v switch
    {
        null => "",
        DBNull => "",
        bool b => b ? "true" : "false",
        DateTime dt => dt.ToString("yyyy-MM-ddTHH:mm:ss"),
        _ => (v.ToString() ?? "").Replace('\t', ' ').Replace('\n', ' ').Replace('\r', ' '),
    };
}
