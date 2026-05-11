using MarkMpn.Sql4Cds.Engine;
using Microsoft.PowerPlatform.Dataverse.Client;
using Microsoft.Xrm.Sdk;

namespace Sql4CdsCli;

/// <summary>
/// Holds the live Dataverse + SQL 4 CDS connection. Auth happens once at
/// construction; the same token is reused for the lifetime of the process.
/// </summary>
public sealed class SqlContext : IDisposable
{
    readonly ServiceClient _svc;
    readonly Sql4CdsConnection _con;

    SqlContext(ServiceClient svc, Sql4CdsConnection con) { _svc = svc; _con = con; }

    public static async Task<SqlContext> ConnectAsync(string envUrl, CancellationToken ct = default)
    {
        var token = await Auth.GetTokenAsync(envUrl, ct);
        var svc = new ServiceClient(
            new Uri(envUrl),
            _ => Task.FromResult(token),
            useUniqueInstance: true);

        if (!svc.IsReady)
            throw new InvalidOperationException(
                $"Failed to connect to {envUrl}: {svc.LastError ?? "unknown error"}");

        var con = new Sql4CdsConnection(new IOrganizationService[] { svc });
        con.Open();
        return new SqlContext(svc, con);
    }

    public Sql4CdsCommand CreateCommand(string sql)
    {
        var cmd = _con.CreateCommand();
        cmd.CommandText = sql;
        return cmd;
    }

    public void Dispose()
    {
        _con.Dispose();
        _svc.Dispose();
    }
}
