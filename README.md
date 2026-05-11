# sql4cds-cli

A small Linux CLI for running SQL against Microsoft Dataverse, built on
[`MarkMpn.Sql4Cds.Engine`](https://www.nuget.org/packages/MarkMpn.Sql4Cds.Engine/).
Pipe-friendly output, device-code auth, no IDE required.

```bash
sql4cds 'SELECT TOP 5 firstname, lastname FROM contact'
echo 'SELECT count(*) FROM account' | sql4cds | jq .
sql4cds --tsv 'SELECT name, statecode FROM account' | awk -F'\t' '$2 == "0"'
```

## Install

Requires the .NET SDK (any of 8/9/10). Build and publish:

```bash
git clone <this-repo> ~/Code/sql4cds-cli
cd ~/Code/sql4cds-cli
dotnet publish -c Release -o ~/.local/share/sql4cds-cli/ --no-self-contained
install -m755 contrib/sql4cds ~/.local/bin/sql4cds   # tiny shell launcher
```

The launcher is just:

```bash
#!/usr/bin/env bash
exec env DOTNET_ROLL_FORWARD=Major \
    dotnet "$HOME/.local/share/sql4cds-cli/sql4cds.dll" "$@"
```

`DOTNET_ROLL_FORWARD=Major` is only needed if you have .NET 9/10 but not .NET 8;
remove it once .NET 8 is your default runtime.

## Configure

Set your Dataverse environment URL:

```bash
export SQL4CDS_URL=https://yourorg.crm4.dynamics.com
```

or pass `--url` per invocation. First run kicks off a device-code flow in your
browser; the token is cached at `~/.config/sql4cds-cli/msal-<sanitized-url>.cache`
(mode `0600`) and subsequent runs are silent.

By default `sql4cds` authenticates as the well-known Microsoft PowerApps sample
app (`51f81489-12ee-4a9e-aaae-a2591f45987d`), which is pre-consented for
Dataverse `user_impersonation` in most tenants. If yours requires a custom app
registration, override via:

```bash
export SQL4CDS_CLIENT_ID=<your-app-id>
export SQL4CDS_TENANT=<your-tenant-id>     # default: organizations
```

## Usage

```
sql4cds [--url <env>] [--json|--tsv] [SQL]
```

| Option | Behavior |
|---|---|
| `--url <env>` | Dataverse environment URL (overrides `$SQL4CDS_URL`) |
| `--json` | JSON array output |
| `--tsv` | TSV output (also the default when stdout is piped) |
| `SQL` | the query (use `-` or omit to read from stdin) |
| `-h`, `--help` | help |

The default output when stdout is a terminal is a pretty box-drawing table.
Multi-statement scripts and result-set chaining (`reader.NextResult()`) are
supported — each set renders separately.

DML works the same way:

```bash
sql4cds <<'EOF'
UPDATE contact
SET    statecode = 1, statuscode = 2
WHERE  emailaddress1 IS NULL
EOF
```

The engine routes UPDATE/DELETE/INSERT through the supported Dataverse API
(not the unsafe TDS layer) — same semantics as SQL 4 CDS in XrmToolBox or
SSMS.

## Neovim integration

Two pieces are needed (this repo only ships the CLI; the nvim bits live in
your nvim config).

1. **`:Sql4CdsRun` user command** — pipes the current buffer (or visual
   selection) through `sql4cds`, drops results into a scratch split.
2. **LSP** — extract Mark's language server from the latest
   `azuredatastudio-sql4cds-X.Y.Z.vsix` GitHub Release; the bundled
   `MarkMpn.Sql4Cds.LanguageServer.dll` is a stdio LSP server that works
   directly with nvim's native LSP. Out of the box you get parse-error
   diagnostics; completion and hover require a `connection/connect`
   bootstrap which is not yet wired up.

See `contrib/nvim/` in this repo for copy-pasteable Lua snippets.

## Files

| Path | What |
|---|---|
| `~/.config/sql4cds-cli/msal-<url>.cache` | MSAL token cache (mode `0600`) |
| `~/.local/share/sql4cds-cli/` | Published binary |
| `~/.local/bin/sql4cds` | Launcher script |

## License

MIT.
