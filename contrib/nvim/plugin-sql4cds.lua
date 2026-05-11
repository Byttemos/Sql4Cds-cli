-- SQL 4 CDS integration: LSP + CLI bridge.
--
-- Provides:
--   :Sql4CdsRun       — pipe buffer/selection through `sql4cds` CLI, results in a vsplit.
--   :Sql4CdsConnect   — send connection/connect to the LSP so completion/hover work.
--                       Triggered automatically on LSP attach unless
--                       `vim.g.sql4cds_autoconnect = false`.
--   :Sql4CdsScratch   — open a temp .sql buffer wired to the LSP.
--
-- Default keymaps (gated on filetype=sql):
--   <leader>q   (visual) — run selection
--   <leader>rq          — run current buffer
--   <leader>rs          — open a sql scratchpad
local M = {}

local function get_env_url()
  return vim.g.sql4cds_url or vim.env.SQL4CDS_URL
end

-- :Sql4CdsRun ----------------------------------------------------------------

local function open_results_buffer()
  vim.cmd("vnew")
  vim.bo.bufhidden = "wipe"
  vim.bo.buftype = "nofile"
  vim.bo.swapfile = false
  vim.bo.filetype = "sql4cds-result"
  vim.api.nvim_buf_set_name(0, "Sql4Cds [" .. os.date("%H:%M:%S") .. "]")
end

local function run(opts)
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
  vim.api.nvim_buf_set_lines(0, 0, -1, false, output)

  if result.code ~= 0 then
    vim.notify("sql4cds exited with code " .. tostring(result.code), vim.log.levels.ERROR)
  end
end

-- :Sql4CdsConnect ------------------------------------------------------------

-- Track which (client_id, ownerUri) pairs have already been connected so we
-- don't spam connection/connect on every buffer-switch.
local connected = {}

local function connect(opts)
  opts = opts or {}
  local bufnr = opts.bufnr or vim.api.nvim_get_current_buf()
  local clients = vim.lsp.get_clients({ bufnr = bufnr, name = "sql4cds" })
  if #clients == 0 then
    vim.notify("sql4cds LSP not attached to this buffer", vim.log.levels.WARN)
    return
  end
  local client = clients[1]

  local url = opts.url or get_env_url()
  if not url then
    vim.notify("sql4cds: set vim.g.sql4cds_url or $SQL4CDS_URL", vim.log.levels.ERROR)
    return
  end

  local uri = vim.uri_from_bufnr(bufnr)
  local key = client.id .. "::" .. uri
  if connected[key] and not opts.force then
    return  -- already connected this buffer
  end

  -- Get a token via the CLI (uses the same MSAL cache as `sql4cds`).
  vim.notify("sql4cds: fetching access token…", vim.log.levels.INFO)
  vim.system({ "sql4cds", "token", "--url", url }, { text = true }, function(tok)
    vim.schedule(function()
      if tok.code ~= 0 then
        vim.notify("sql4cds token failed:\n" .. (tok.stderr or ""), vim.log.levels.ERROR)
        return
      end
      local token = (tok.stdout or ""):gsub("%s+$", "")
      if token == "" then
        vim.notify("sql4cds token: empty result", vim.log.levels.ERROR)
        return
      end

      local params = {
        ownerUri = uri,
        connection = {
          options = {
            authenticationType = "AzureMFA",
            url = url,
            azureAccountToken = token,
          },
        },
      }

      client:request("connection/connect", params, function(err, result)
        if err then
          vim.notify("sql4cds connection/connect error: " .. vim.inspect(err), vim.log.levels.ERROR)
          return
        end
        -- Server returns `true` immediately and pushes `connection/complete`
        -- later. Treat true as "request accepted".
        if result then
          connected[key] = true
        end
      end, bufnr)
    end)
  end)
end

-- :Sql4CdsScratch ------------------------------------------------------------

local function scratch()
  -- Real path so the LSP attaches (it keys on filetype + root_markers).
  local path = vim.fn.tempname() .. ".sql"
  vim.cmd("vnew " .. vim.fn.fnameescape(path))
  vim.api.nvim_buf_set_lines(0, 0, -1, false, {
    "-- sql4cds scratchpad. <leader>q on visual selection to run; <leader>rq for buffer.",
    "",
  })
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
end

-- Setup ----------------------------------------------------------------------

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

  vim.api.nvim_create_user_command("Sql4CdsConnect", function(opts)
    connect({ force = true, url = opts.args ~= "" and opts.args or nil })
  end, {
    nargs = "?",
    desc = "Re/connect the SQL 4 CDS LSP to your Dataverse environment",
  })

  vim.api.nvim_create_user_command("Sql4CdsScratch", scratch, {
    desc = "Open an empty .sql scratchpad in a vsplit",
  })

  vim.lsp.enable("sql4cds")

  -- Auto-connect on LSP attach (suppress with vim.g.sql4cds_autoconnect = false).
  vim.api.nvim_create_autocmd("LspAttach", {
    group = vim.api.nvim_create_augroup("sql4cds.autoconnect", { clear = true }),
    callback = function(args)
      if vim.g.sql4cds_autoconnect == false then return end
      local client = vim.lsp.get_client_by_id(args.data.client_id)
      if not client or client.name ~= "sql4cds" then return end
      if not get_env_url() then return end  -- silent if no URL configured
      connect({ bufnr = args.buf })
    end,
  })

  -- Filetype-scoped keymaps so they don't pollute non-SQL buffers.
  vim.api.nvim_create_autocmd("FileType", {
    group = vim.api.nvim_create_augroup("sql4cds.keymaps", { clear = true }),
    pattern = "sql",
    callback = function(args)
      local function map(mode, lhs, rhs, desc)
        vim.keymap.set(mode, lhs, rhs, { buffer = args.buf, desc = desc, silent = true })
      end
      map("x", "<leader>q",  ":Sql4CdsRun<CR>",   "Sql4Cds: run selection")
      map("n", "<leader>rq", ":Sql4CdsRun<CR>",   "Sql4Cds: run buffer")
    end,
  })

  -- Global maps for scratchpad creation (works from anywhere).
  vim.keymap.set("n", "<leader>rs", scratch, { desc = "Sql4Cds: scratchpad" })
end

return M
