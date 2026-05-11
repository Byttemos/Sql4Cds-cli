#!/usr/bin/env bash
# Download the latest azuredatastudio-sql4cds release vsix and extract the
# bundled language-server binary into ~/.local/share/sql4cds-lsp/.
#
# Why: the LSP server is a stdio LSP exe (.NET 8 dll) that's bundled inside
# Mark Carrington's ADS extension. ADS itself has been retired by Microsoft,
# but the dll runs fine standalone on Linux .NET (any of 8/9/10 via roll-forward).
# We extract just the dll + its dependencies; no other ADS bits are needed.
set -euo pipefail

REPO="MarkMpn/Sql4Cds"
DEST="${SQL4CDS_LSP_HOME:-$HOME/.local/share/sql4cds-lsp}"
BIN_DIR="${SQL4CDS_BIN_DIR:-$HOME/.local/bin}"

if ! command -v curl >/dev/null; then
    echo "error: curl is required" >&2
    exit 1
fi
if ! command -v unzip >/dev/null; then
    echo "error: unzip is required" >&2
    exit 1
fi

api_url="https://api.github.com/repos/${REPO}/releases/latest"
asset_url=$(curl -fsSL "$api_url" \
    | grep -oE '"browser_download_url": *"[^"]*azuredatastudio-sql4cds-[^"]*\.vsix"' \
    | head -n1 \
    | sed -E 's/.*"(https[^"]+)"/\1/')

if [ -z "$asset_url" ]; then
    echo "error: could not find azuredatastudio-sql4cds-*.vsix in the latest $REPO release" >&2
    exit 1
fi

tag=$(curl -fsSL "$api_url" | grep -oE '"tag_name": *"[^"]+"' | head -n1 | sed -E 's/.*"([^"]+)"/\1/')
echo "downloading $REPO $tag …"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

curl -fsSL "$asset_url" -o "$tmp/sql4cds.vsix"
unzip -q "$tmp/sql4cds.vsix" -d "$tmp/vsix"

src="$tmp/vsix/extension/out/sql4cdstoolsservice"
if [ ! -f "$src/MarkMpn.Sql4Cds.LanguageServer.dll" ]; then
    echo "error: language server dll not found in vsix at expected path" >&2
    exit 1
fi

mkdir -p "$DEST"
cp -r "$src/." "$DEST/"

mkdir -p "$BIN_DIR"
cat > "$BIN_DIR/sql4cds-lsp" <<EOF
#!/usr/bin/env bash
# Launcher for the SQL 4 CDS language server.
LOG_DIR="\${SQL4CDS_LSP_LOG_DIR:-\${XDG_STATE_HOME:-\$HOME/.local/state}/sql4cds-lsp}"
mkdir -p "\$LOG_DIR"
exec env DOTNET_ROLL_FORWARD=Major \\
    dotnet "$DEST/MarkMpn.Sql4Cds.LanguageServer.dll" \\
    "--log-dir=\$LOG_DIR" "\$@"
EOF
chmod +x "$BIN_DIR/sql4cds-lsp"

echo
echo "installed:"
echo "  binary:   $DEST/MarkMpn.Sql4Cds.LanguageServer.dll"
echo "  launcher: $BIN_DIR/sql4cds-lsp"
echo
echo "make sure $BIN_DIR is on your PATH and that .NET 8, 9, or 10 is installed."
