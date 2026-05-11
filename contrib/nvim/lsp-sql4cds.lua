-- SQL 4 CDS language server (Mark Carrington), via the extracted ADS extension binary.
--
-- Out of the box this gives you parse-error diagnostics for SQL files. Completion,
-- hover, and signature help all require an active Dataverse connection — which is
-- not standard LSP. Use :Sql4CdsConnect (see lua/henrik/sql4cds.lua) to bootstrap one.
return {
  cmd = { 'sql4cds-lsp' },
  filetypes = { 'sql' },
  -- The server doesn't really need a workspace root, but native LSP wants a marker
  -- to decide when to attach. Fall back to the buffer's directory if nothing else.
  root_markers = { '.sql4cds-env', '.git' },
  handlers = {
    -- The server occasionally publishes diagnostics with no `uri` field (likely a
    -- global "no connection" notification). nvim's default handler then crashes in
    -- uri_to_fname. Drop those silently; let well-formed diagnostics through.
    ['textDocument/publishDiagnostics'] = function(err, result, ctx, config)
      if not result or not result.uri then return end
      return vim.lsp.handlers['textDocument/publishDiagnostics'](err, result, ctx, config)
    end,
    -- Async result of `connection/connect`. The server returns `true` to the request
    -- immediately and pushes the actual outcome here.
    ['connection/complete'] = function(_, result)
      if not result then return end
      if result.errorMessage and result.errorMessage ~= '' then
        vim.notify('sql4cds connection failed: ' .. result.errorMessage, vim.log.levels.ERROR)
      else
        local host = (result.serverInfo and result.serverInfo.machineName)
          or (result.connectionSummary and result.connectionSummary.serverName)
          or 'Dataverse'
        vim.notify('sql4cds connected to ' .. host, vim.log.levels.INFO)
      end
    end,
  },
}
