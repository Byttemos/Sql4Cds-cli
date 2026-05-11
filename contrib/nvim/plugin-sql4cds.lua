-- SQL 4 CDS integration:
--   - Enables Mark Carrington's language server for parse-error diagnostics in SQL files.
--   - Provides :Sql4CdsRun to pipe the current buffer/selection through the `sql4cds` CLI
--     and drop results into a scratch split.
--
-- Editor smarts beyond diagnostics (completion, hover) require sending a
-- `connection/connect` message to the LSP server. That's deferred — for now the CLI
-- covers the execution path and the LSP covers parse errors.
local M = {}

local function open_results_buffer()
  vim.cmd("vnew")
  vim.bo.bufhidden = "wipe"
  vim.bo.buftype = "nofile"
  vim.bo.swapfile = false
  vim.bo.filetype = "sql4cds-result"
  vim.api.nvim_buf_set_name(0, "Sql4Cds [" .. os.date("%H:%M:%S") .. "]")
end

local function run(opts)
  -- range == 2 means a line range was given (visual selection or :a,bSql4CdsRun).
  local lines
  if opts.range == 2 then
    lines = vim.api.nvim_buf_get_lines(0, opts.line1 - 1, opts.line2, false)
  else
    lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  end
  local sql = table.concat(lines, "\n")
  if sql:match("^%s*$") then
    vim.notify("sql4cds: nothing to run", vim.log.levels.WARN)
    return
  end

  local cmd = { "sql4cds" }
  for arg in (opts.args or ""):gmatch("%S+") do
    table.insert(cmd, arg)
  end

  local result = vim.system(cmd, { stdin = sql, text = true }):wait()

  open_results_buffer()
  local output = {}
  if result.stderr and result.stderr ~= "" then
    for _, line in ipairs(vim.split(result.stderr, "\n", { plain = true })) do
      if line ~= "" then table.insert(output, "# " .. line) end
    end
    if result.stdout ~= "" then table.insert(output, "") end
  end
  for _, line in ipairs(vim.split(result.stdout or "", "\n", { plain = true })) do
    table.insert(output, line)
  end
  -- Trailing empty line from trailing \n is harmless; nvim shows a blank line.
  vim.api.nvim_buf_set_lines(0, 0, -1, false, output)

  if result.code ~= 0 then
    vim.notify("sql4cds exited with code " .. tostring(result.code), vim.log.levels.ERROR)
  end
end

function M.setup()
  vim.api.nvim_create_user_command("Sql4CdsRun", run, {
    range = true,
    nargs = "*",
    desc = "Pipe buffer/selection through sql4cds; results in a split",
    complete = function(arglead)
      local opts = { "--json", "--tsv", "--url" }
      return vim.tbl_filter(function(o) return vim.startswith(o, arglead) end, opts)
    end,
  })

  vim.lsp.enable("sql4cds")
end

return M
