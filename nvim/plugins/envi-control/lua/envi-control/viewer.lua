-- envi-control.viewer: the viewer port (DESIGN §1.3).
--
-- In envi, plugins/envi-control.lua passes hcmux's functions as the port. With
-- no port (the unit tests, or a bare Neovim), this built-in minimal viewer is
-- used: a buffer running `hc attach <addr>`, started through the adapter.
local hc = require("envi-control.hc")

local M = {}

---@class envi.Viewer
---@field open fun(argv: string[]|nil, o?: table): integer?, string?
---@field attach fun(addr: string, where?: string, o?: table): integer?
---@field run fun(spec: table): string?, any
---@field adopt fun(buf: integer, addr: string, opts?: table): integer?
---@field detach fun(buf?: integer)
---@field rename fun(title?: string, buf?: integer)
---@field addr_of fun(buf?: integer): string?
---@field buf_of fun(addr: string): integer?
---@field bufs fun(): integer[]
---@field terms fun(): table<string, table>
---@field title fun(fact?: table): string
---@field status? fun(fact?: table): string?
---@field pick? fun(o?: table)
---@field ready? fun(): boolean

local cache = {} ---@type table<string, table>

local function addr_of(buf)
  buf = (buf == nil or buf == 0) and vim.api.nvim_get_current_buf() or buf
  return vim.api.nvim_buf_is_valid(buf) and vim.b[buf].hcmux_addr or nil
end

local function buf_of(addr)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.b[buf].hcmux_addr == addr then
      return buf
    end
  end
end

local function title(fact)
  if not fact then
    return "?"
  end
  local l = fact.labels or {}
  return l["herdr.nvim.title"] or fact.name or (fact.argv and fact.argv[1]) or fact.address or "?"
end

local function adopt(buf, addr, opts)
  opts = opts or {}
  -- The marker goes on before the job starts: TermOpen fires inside jobstart.
  vim.b[buf].hcmux_addr = addr
  local ok, job = pcall(vim.api.nvim_buf_call, buf, function()
    return vim.fn.jobstart({ hc.bin, "attach", addr }, { term = true, on_exit = opts.on_exit })
  end)
  if not ok or type(job) ~= "number" or job <= 0 then
    vim.b[buf].hcmux_addr = nil
    return nil
  end
  return job
end

local function run(spec)
  local res, err = hc.wait_sync("terminal.run", hc.run_params(spec), hc.timeouts.run)
  if not (type(res) == "table" and res.address) then
    return nil, err or { kind = "protocol", message = "terminal.run returned no address" }
  end
  cache[res.address] = vim.tbl_extend("keep", res, { labels = spec.labels or {}, state = "live" })
  return res.address
end

---@type envi.Viewer
M.builtin = {
  run = run,
  adopt = adopt,
  open = function(argv, o)
    o = o or {}
    if o.where == "split" then
      vim.cmd("split")
    elseif o.where == "vsplit" then
      vim.cmd("vsplit")
    elseif o.where == "tab" then
      vim.cmd("tabnew")
    end
    local buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_set_current_buf(buf)
    local win = vim.api.nvim_get_current_win()
    local addr, err = run({
      argv = argv,
      cwd = o.cwd or vim.fn.getcwd(),
      labels = o.labels,
      size = { cols = vim.api.nvim_win_get_width(win), rows = vim.api.nvim_win_get_height(win) },
    })
    if not addr then
      pcall(vim.api.nvim_buf_delete, buf, { force = true })
      vim.notify(hc.describe("terminal not started", err), vim.log.levels.ERROR, { title = "herdr-core" })
      return nil
    end
    if not adopt(buf, addr) then
      return nil
    end
    return buf, addr
  end,
  attach = function(addr)
    local buf = buf_of(addr)
    if buf then
      vim.api.nvim_set_current_buf(buf)
      return buf
    end
    buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_set_current_buf(buf)
    return adopt(buf, addr) and buf or nil
  end,
  detach = function(buf)
    buf = (buf == nil or buf == 0) and vim.api.nvim_get_current_buf() or buf
    vim.b[buf].hcmux_closing = true
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
  end,
  rename = function(t, buf)
    local addr = addr_of(buf)
    if not addr or not t or t == "" then
      return
    end
    hc.label(addr, { ["herdr.nvim.title"] = t }, function(_, err)
      if err then
        return vim.notify(hc.describe("rename failed", err), vim.log.levels.ERROR, { title = "herdr-core" })
      end
      if cache[addr] then
        cache[addr].labels = vim.tbl_extend("force", cache[addr].labels or {}, { ["herdr.nvim.title"] = t })
      end
    end)
  end,
  addr_of = addr_of,
  buf_of = buf_of,
  bufs = function()
    return vim.tbl_filter(function(b)
      return vim.b[b].hcmux_addr ~= nil
    end, vim.api.nvim_list_bufs())
  end,
  terms = function()
    return cache
  end,
  title = title,
  ready = function()
    return false
  end,
}

M._cache = cache

return M
