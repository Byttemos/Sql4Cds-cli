using Microsoft.Identity.Client;

namespace Sql4CdsCli;

/// <summary>
/// Device-code OAuth2 against Microsoft Entra, scoped to a specific Dataverse
/// environment. Tokens are cached on disk so subsequent CLI invocations don't
/// re-prompt.
/// </summary>
public static class Auth
{
    // Microsoft's well-known "Microsoft PowerApps and Microsoft Dynamics 365
    // Sample Application" client ID — pre-consented for Dataverse user_impersonation
    // in most tenants. Override via SQL4CDS_CLIENT_ID for a custom app reg.
    const string DefaultClientId = "51f81489-12ee-4a9e-aaae-a2591f45987d";
    const string DefaultTenant = "organizations";

    public static async Task<string> GetTokenAsync(string envUrl, CancellationToken ct = default)
    {
        var clientId = Environment.GetEnvironmentVariable("SQL4CDS_CLIENT_ID") ?? DefaultClientId;
        var tenant   = Environment.GetEnvironmentVariable("SQL4CDS_TENANT")    ?? DefaultTenant;

        var cacheDir = GetCacheDir();
        Directory.CreateDirectory(cacheDir);
        var cacheFile = Path.Combine(cacheDir, $"msal-{Sanitize(envUrl)}.cache");

        var app = PublicClientApplicationBuilder.Create(clientId)
            .WithAuthority($"https://login.microsoftonline.com/{tenant}")
            .Build();

        BindCache(app.UserTokenCache, cacheFile);

        var scopes = new[] { $"{envUrl.TrimEnd('/')}/.default" };

        var accounts = await app.GetAccountsAsync();
        var account = accounts.FirstOrDefault();
        if (account is not null)
        {
            try
            {
                var silent = await app.AcquireTokenSilent(scopes, account).ExecuteAsync(ct);
                return silent.AccessToken;
            }
            catch (MsalUiRequiredException)
            {
                // Fall through to device code.
            }
        }

        var result = await app.AcquireTokenWithDeviceCode(scopes, dc =>
        {
            Console.Error.WriteLine();
            Console.Error.WriteLine(dc.Message);
            Console.Error.WriteLine();
            return Task.CompletedTask;
        }).ExecuteAsync(ct);

        return result.AccessToken;
    }

    static string GetCacheDir()
    {
        var xdg = Environment.GetEnvironmentVariable("XDG_CONFIG_HOME");
        var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        var basePath = !string.IsNullOrEmpty(xdg) ? xdg : Path.Combine(home, ".config");
        return Path.Combine(basePath, "sql4cds-cli");
    }

    static string Sanitize(string url)
    {
        var s = new string(url.Where(c => char.IsLetterOrDigit(c) || c == '.' || c == '-').ToArray());
        return string.IsNullOrEmpty(s) ? "default" : s;
    }

    static void BindCache(ITokenCache cache, string cachePath)
    {
        cache.SetBeforeAccess(args =>
        {
            if (File.Exists(cachePath))
                args.TokenCache.DeserializeMsalV3(File.ReadAllBytes(cachePath));
        });
        cache.SetAfterAccess(args =>
        {
            if (args.HasStateChanged)
            {
                File.WriteAllBytes(cachePath, args.TokenCache.SerializeMsalV3());
                if (!OperatingSystem.IsWindows())
                    File.SetUnixFileMode(cachePath, UnixFileMode.UserRead | UnixFileMode.UserWrite);
            }
        });
    }
}
