using MarkMpn.Sql4Cds.Engine;
using Sql4CdsCli;

// Subcommand dispatch. The first positional, if it's a known verb, picks a mode.
if (args.Length > 0 && args[0] == "token")
    return await TokenMain(args[1..]);

return await QueryMain(args);

static async Task<int> QueryMain(string[] args)
{
    string? envUrl = null;
    string? sql = null;
    var format = OutputFormat.Auto;

    for (var i = 0; i < args.Length; i++)
    {
        switch (args[i])
        {
            case "--url" when i + 1 < args.Length: envUrl = args[++i]; break;
            case "--json": format = OutputFormat.Json; break;
            case "--tsv":  format = OutputFormat.Tsv;  break;
            case "-h" or "--help": PrintHelp(); return 0;
            default:
                if (args[i].StartsWith("--"))
                {
                    Console.Error.WriteLine($"Unknown option: {args[i]}");
                    return 2;
                }
                if (sql is not null)
                {
                    Console.Error.WriteLine("Only one SQL argument allowed (pipe via stdin for longer queries).");
                    return 2;
                }
                sql = args[i];
                break;
        }
    }

    envUrl ??= Environment.GetEnvironmentVariable("SQL4CDS_URL");
    if (string.IsNullOrWhiteSpace(envUrl))
    {
        Console.Error.WriteLine("Set --url or $SQL4CDS_URL to your Dataverse environment URL.");
        Console.Error.WriteLine("Example: --url https://yourorg.crm4.dynamics.com/");
        return 2;
    }

    if (sql is null || sql == "-")
    {
        sql = await Console.In.ReadToEndAsync();
    }
    if (string.IsNullOrWhiteSpace(sql))
    {
        Console.Error.WriteLine("No SQL provided (pass as arg, via stdin, or use `-` explicitly).");
        return 2;
    }

    try
    {
        using var ctx = await SqlContext.ConnectAsync(envUrl);
        using var cmd = ctx.CreateCommand(sql);
        using var reader = await cmd.ExecuteReaderAsync();
        Output.Render(reader, format);
        return 0;
    }
    catch (Sql4CdsException e)
    {
        Console.Error.WriteLine($"SQL error: {e.Message}");
        return 1;
    }
    catch (Exception e) when (e is not OperationCanceledException)
    {
        Console.Error.WriteLine($"Error: {e.Message}");
        return 1;
    }
}

static async Task<int> TokenMain(string[] args)
{
    string? envUrl = null;
    for (var i = 0; i < args.Length; i++)
    {
        switch (args[i])
        {
            case "--url" when i + 1 < args.Length: envUrl = args[++i]; break;
            case "-h" or "--help":
                Console.WriteLine("""
                    sql4cds token [--url <env>]

                    Print a Dataverse access token to stdout (uses cached creds when
                    possible; otherwise kicks off device-code auth). Used by editor
                    plugins to bootstrap the SQL 4 CDS language server's connection.
                    """);
                return 0;
            default:
                Console.Error.WriteLine($"Unknown arg to `token`: {args[i]}");
                return 2;
        }
    }

    envUrl ??= Environment.GetEnvironmentVariable("SQL4CDS_URL");
    if (string.IsNullOrWhiteSpace(envUrl))
    {
        Console.Error.WriteLine("Set --url or $SQL4CDS_URL.");
        return 2;
    }

    try
    {
        var token = await Auth.GetTokenAsync(envUrl);
        Console.WriteLine(token);
        return 0;
    }
    catch (Exception e)
    {
        Console.Error.WriteLine($"Error: {e.Message}");
        return 1;
    }
}

static void PrintHelp()
{
    Console.WriteLine("""
        sql4cds — run SQL against a Microsoft Dataverse environment

        Usage:
          sql4cds [--url <env>] [--json|--tsv] [SQL]
          sql4cds token [--url <env>]

        If SQL is omitted or `-`, the query is read from stdin.

        Options:
          --url <env>     Dataverse environment URL (default: $SQL4CDS_URL)
          --json          machine-readable JSON output
          --tsv           tab-separated output (also the default when stdout is piped)
          -h, --help      show this help

        Subcommands:
          token           Print a current access token (for plumbing into editor LSPs).

        Env:
          SQL4CDS_URL         Dataverse environment URL
          SQL4CDS_CLIENT_ID   Override default app registration (advanced)
          SQL4CDS_TENANT      Override default tenant (default: organizations)

        Examples:
          sql4cds --url https://org.crm4.dynamics.com 'SELECT TOP 5 firstname FROM contact'
          echo 'SELECT count(*) FROM account' | sql4cds | jq .
        """);
}
