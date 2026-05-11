# sql4cds-cli

A small Linux CLI for running SQL against Microsoft Dataverse, plus a thin
Neovim bridge that drives [Mark Carrington's SQL 4 CDS language
server](https://github.com/MarkMpn/Sql4Cds). Pipe-friendly output, device-code
auth, no IDE required. It doesn't do much, but _boy_ is it helpful!

```bash
sql4cds 'SELECT TOP 5 firstname, lastname FROM contact'
echo 'SELECT count(*) FROM account' | sql4cds | jq .
sql4cds --tsv 'SELECT name, statecode FROM account' | awk -F'\t' '$2 == "0"'
```

## Why this exists

What do you do when data exploration of Microslop's hyperabstracted database is gatekept?
_You stick it to the man, and find a way around it!_ <br>

[SQL 4 CDS](https://markcarrington.dev/sql-4-cds/) is the canonical way to
query and modify Dataverse with real SQL syntax — Mark's engine translates
T-SQL into FetchXML and Dataverse API calls, so DML stays safe and supported.
The official surfaces are an XrmToolBox plugin, an SSMS extension, and an
Azure Data Studio extension. ADS was retired by Microsoft in February 2026,
and the SSMS / XrmToolBox plugins are Windows-only — leaving Linux users
without a first-class option even though the underlying engine is plain .NET.

This repo fills that gap, with two pieces that are intentionally small and boring:

- **A CLI** (`sql4cds`) for the terminal: query, get TSV/JSON/pretty output,
  pipe to whatever shell tooling you like.
- **A Neovim bridge** (`contrib/nvim/`) that wires Mark's bundled language
  server into Neovim's native LSP (parse-error diagnostics, completion,
  hover, signature help against your real Dataverse schema) and adds a
  `:Sql4CdsRun` command that pipes buffers through the CLI.

The hard work lives in `MarkMpn.Sql4Cds.Engine` and
`MarkMpn.Sql4Cds.LanguageServer`. Credit and ❤️ to Mark, for his dedication
to maintaining the arguably most useful tool in my career so far.
I sincerely hope that this may help any .NET developer looking to 
make the switch to Team Penguin!


## Install

### CLI

Requires a .NET SDK (any of 8/9/10) and the .NET runtime that matches your
SDK. Build and publish:

```bash
git clone https://github.com/<you>/sql4cds-cli
cd sql4cds-cli
dotnet publish -c Release -o ~/.local/share/sql4cds-cli/ --no-self-contained
install -m755 contrib/sql4cds ~/.local/bin/sql4cds
```

`contrib/sql4cds` is a tiny shell wrapper:

```bash
#!/usr/bin/env bash
exec env DOTNET_ROLL_FORWARD=Major \
    dotnet "$HOME/.local/share/sql4cds-cli/sql4cds.dll" "$@"
```

`DOTNET_ROLL_FORWARD=Major` is only needed if you have .NET 9 or 10 but not
.NET 8; remove it once .NET 8 is on your machine.

### Language server (for editor integration only)

The SQL 4 CDS language server lives inside Mark's ADS extension bundle. There
is a helper script that downloads the latest release and drops the binary
into `~/.local/share/sql4cds-lsp/`:

```bash
./contrib/install-lsp.sh
```

The script extracts `MarkMpn.Sql4Cds.LanguageServer.dll` (and its native deps)
from the `.vsix`, writes a `~/.local/bin/sql4cds-lsp` launcher, and is
idempotent — re-run it whenever Mark cuts a release to upgrade.

## Configure

Set your Dataverse environment URL once and forget about it, 
or integrate it into the envvar management convetion of your choice:
<br>
_Note: I have considered implementing multiple environment management in the future._
_For now the envvar needs to be set manually, but can still be changed if needed._
```bash
export SQL4CDS_URL=https://yourorg.crm4.dynamics.com
```

…or pass `--url` per invocation. First run kicks off a device-code flow on
stderr; the token is cached at `~/.config/sql4cds-cli/msal-<sanitized>.cache`
(mode `0600`) and subsequent runs are silent.

By default `sql4cds` authenticates as the well-known Microsoft PowerApps
sample app (`51f81489-12ee-4a9e-aaae-a2591f45987d`), which is pre-consented
for Dataverse `user_impersonation` in most tenants. If yours requires its own
app registration, override via:

```bash
export SQL4CDS_CLIENT_ID=<your-app-id>
export SQL4CDS_TENANT=<your-tenant-id>     # default: organizations
```

## CLI usage

```
sql4cds [--url <env>] [--json|--tsv] [SQL]
sql4cds token [--url <env>]
```

| Option | Behavior |
|---|---|
| `--url <env>` | Dataverse environment URL (overrides `$SQL4CDS_URL`) |
| `--json` | JSON array output |
| `--tsv` | TSV output (also the default when stdout is piped) |
| `SQL` | the query (use `-` or omit to read from stdin) |
| `-h`, `--help` | help |

The default output when stdout is a terminal is a pretty box-drawing table.
Multi-statement scripts and result-set chaining are supported — each result
set renders separately.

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

### `sql4cds token`

Prints a current Dataverse access token to stdout (refreshes silently when
possible; otherwise runs device-code). Used by the Neovim bridge to bootstrap
the LSP server's connection — you usually don't run it by hand.

## Neovim integration

Copy the two files from `contrib/nvim/` into your config:

```bash
# 1. LSP config — picked up by `vim.lsp.enable("sql4cds")`
cp contrib/nvim/lsp-sql4cds.lua ~/.config/nvim/lsp/sql4cds.lua

# 2. Plugin module — exposes :Sql4CdsRun, :Sql4CdsConnect, :Sql4CdsScratch and keymaps
cp contrib/nvim/plugin-sql4cds.lua ~/.config/nvim/lua/sql4cds.lua
```

Then in your `init.lua`:

```lua
require("sql4cds").setup()
```

Set `vim.g.sql4cds_url` (or the `SQL4CDS_URL` env var) so the LSP knows which
environment to talk to:

```lua
vim.g.sql4cds_url = "https://yourorg.crm4.dynamics.com"
```

That's it. Open any `.sql` file and:

- The LSP attaches and **auto-connects** to your Dataverse env (first time:
  Mark's bundled server pops a browser for its own OAuth flow; thereafter
  silent).
- `<leader>rq` runs the buffer through `sql4cds`, results in a vsplit.
- `<leader>q` (visual mode) runs the selection.
- `<leader>rs` opens a fresh `.sql` scratchpad anywhere.
- `:Sql4CdsConnect [<url>]` re-connects manually (different env, after auth
  hiccup, etc.).

Auto-connect can be disabled with `vim.g.sql4cds_autoconnect = false`.

## Files this touches

| Path | What |
|---|---|
| `~/.config/sql4cds-cli/msal-<url>.cache` | MSAL token cache (mode `0600`) |
| `~/.local/share/sql4cds-cli/` | Published CLI binary |
| `~/.local/share/sql4cds-lsp/` | Extracted language-server binary |
| `~/.local/state/sql4cds-lsp/` | LSP logs |
| `~/.local/bin/sql4cds` | CLI launcher |
| `~/.local/bin/sql4cds-lsp` | LSP launcher (`install-lsp.sh` writes this) |

## Acknowledgements

- [Mark Carrington](https://markcarrington.dev/) — author of
  [SQL 4 CDS](https://github.com/MarkMpn/Sql4Cds). The engine and the
  language server are entirely his work; this repo is a thin Linux-friendly
  shell around them.
- [Data8](https://www.data-8.co.uk/) — sponsors of the upstream project.

## License

MIT — see [LICENSE](LICENSE). Does not extend to the bundled
`MarkMpn.Sql4Cds.LanguageServer.dll` retrieved by `install-lsp.sh`, which is
licensed by its author under his own terms.
