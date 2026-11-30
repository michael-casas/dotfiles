-- envi-control.commands: the command registry (DESIGN §3).
--
-- name -> { fn, nargs, bang, complete, desc, destructive }. Loading this file
-- has no side effects, so scripts/check-keys.lua can read the names.
-- Bodies reach the viewer port through M.viewer, set by setup().
local M = {}

M.viewer = nil ---@type envi.Viewer?

local function hc()
  return require("envi-control.hc")
end

local function notify_err(what, err)
  vim.notify(hc().describe(what, err), vim.log.levels.ERROR, { title = "herdr-core" })
end

--- Refuse at once when core is known to be unreachable (no plain fallback).
local function core_ok(what)
  local err = hc().blocked()
  if err then
    local e = vim.deepcopy(err)
    e.hint = (e.hint or hc().DOWN_HINT) .. "; or :PlainTerminal for a terminal that is not kept"
    notify_err(what, e)
    return false
  end
  return true
end

--- Same rule as :Hc: shell syntax runs through the shell, plain words run
--- directly (so herdr-core sees `claude`, `pi`, … as the program).
---@param args string
---@return string[]|nil nil = a shell
function M.argv_of(args)
  args = vim.trim(args or "")
  if args == "" then
    return nil
  end
  if args:find("[|&;<>$`'\"*?(){}~]") then
    return { vim.o.shell, vim.o.shellcmdflag, args }
  end
  return vim.split(args, "%s+", { trimempty = true })
end

-- {t}: an address or a title, resolved through the viewer's event cache.
local function resolve(t)
  local v = M.viewer
  if not t or t == "" then
    return v.addr_of(0)
  end
  local terms = v.terms() or {}
  if terms[t] then
    return t
  end
  for addr, fact in pairs(terms) do
    if v.title(fact) == t then
      return addr
    end
  end
  if t:match("^[%w%-_]*/?t%d+$") then
    return t -- an address the cache has not seen yet
  end
end

local function complete_terms(lead)
  local v = M.viewer
  local ret = {}
  for addr, fact in pairs(v and v.terms() or {}) do
    if fact.state ~= "finished" then
      for _, s in ipairs({ addr, v.title(fact) }) do
        if vim.startswith(s, lead) and not vim.tbl_contains(ret, s) then
          ret[#ret + 1] = s
        end
      end
    end
  end
  table.sort(ret)
  return ret
end

M.WHERE = { "left", "right", "above", "below", "tab", "float" }

local function complete_split(lead, line)
  local words = vim.split(line, "%s+", { trimempty = false })
  if #words <= 2 then
    return vim.tbl_filter(function(w)
      return vim.startswith(w, lead)
    end, M.WHERE)
  end
  return vim.fn.getcompletion(lead, "shellcmd")
end

-- Splits are made next to the current window, whatever 'splitright' says.
local LOCAL_SPLIT = {
  left = "leftabove vsplit",
  right = "rightbelow vsplit",
  above = "leftabove split",
  below = "rightbelow split",
}

-- Show a new terminal `where`; a window opened for it is closed again on failure.
local function open_in(argv, where)
  local v = M.viewer
  if where == "tab" or where == "float" then
    return v.open(argv, { where = where })
  end
  local made
  if LOCAL_SPLIT[where] then
    vim.cmd(LOCAL_SPLIT[where])
    made = vim.api.nvim_get_current_win()
  end
  local buf, addr = v.open(argv, { where = "current" })
  if not buf and made and vim.api.nvim_win_is_valid(made) then
    pcall(vim.api.nvim_win_close, made, true)
  end
  return buf, addr
end

local function open_terminal(a)
  if not core_ok("terminal not started") then
    return
  end
  open_in(M.argv_of(a.args), "current")
end

local function split_terminal(a)
  local where, rest = a.args:match("^%s*(%S+)%s*(.*)$")
  if not where or not vim.tbl_contains(M.WHERE, where) then
    return vim.notify(
      "SplitTerminal: give where first: " .. table.concat(M.WHERE, "|") .. " [cmd…]",
      vim.log.levels.ERROR,
      { title = "envi-control" }
    )
  end
  if not core_ok("terminal not started") then
    return
  end
  open_in(M.argv_of(rest), where)
end

local function pick_terminal()
  local v = M.viewer
  if v.pick then
    return v.pick()
  end
  local items = {}
  for addr, fact in pairs(v.terms() or {}) do
    if fact.state ~= "finished" then
      items[#items + 1] = addr
    end
  end
  table.sort(items)
  if #items == 0 then
    return vim.notify("no live terminals", vim.log.levels.INFO, { title = "herdr-core" })
  end
  vim.ui.select(items, {
    prompt = "Terminal",
    format_item = function(addr)
      return ("%s  %s"):format(addr, v.title(v.terms()[addr]))
    end,
  }, function(addr)
    if addr then
      v.attach(addr, "current")
    end
  end)
end

local function rename_terminal(a)
  local v = M.viewer
  if not v.addr_of(0) then
    return vim.notify(
      "RenameTerminal: this is not a herdr-core terminal",
      vim.log.levels.WARN,
      { title = "herdr-core" }
    )
  end
  v.rename(a.args ~= "" and a.args or nil, 0)
end

local function kill_terminal(a)
  local v = M.viewer
  local addr = resolve(a.args)
  if not addr then
    return vim.notify(
      a.args == "" and "KillTerminal: this is not a herdr-core terminal; give an address or a title"
        or ("KillTerminal: no terminal " .. a.args),
      vim.log.levels.WARN,
      { title = "herdr-core" }
    )
  end
  local title = v.title((v.terms() or {})[addr])
  local confirm = require("envi-control.confirm")
  local token = confirm.ask("kill", { { addr = addr, title = title } }, { bang = a.bang })
  if not token then
    return
  end
  local buf = v.buf_of(addr)
  if buf then
    vim.b[buf].hcmux_closing = true
  end
  hc().kill(addr, token, function(_, err)
    if err and err.core_kind ~= "not_found" then
      if buf and vim.api.nvim_buf_is_valid(buf) then
        vim.b[buf].hcmux_closing = nil
      end
      return notify_err("kill " .. addr .. " failed", err)
    end
    hc().rm(addr, token, function(_, rerr)
      if rerr and rerr.core_kind ~= "not_found" then
        notify_err("remove " .. addr .. " failed", rerr)
      end
      local terms = v.terms() or {}
      terms[addr] = nil
      buf = v.buf_of(addr)
      if buf then
        v.detach(buf)
      end
    end)
  end)
end

local function check_core()
  local v = M.viewer
  hc().status(function(s, err)
    if err then
      return notify_err("core " .. s.state, err)
    end
    local events = v and v.ready and (v.ready() and "events ok" or "events down") or nil
    local parts = { "core ok", "v" .. tostring(s.version or "?"), tostring(s.live or 0) .. " live" }
    if s.pid then
      table.insert(parts, 3, "pid " .. s.pid)
    end
    if events then
      parts[#parts + 1] = events
    end
    vim.notify(table.concat(parts, " · "), vim.log.levels.INFO, { title = "herdr-core" })
  end)
end

local plain_n = 0
local function plain_terminal(a)
  local law = require("envi-control.law")
  local argv = M.argv_of(a.args) or { vim.o.shell }
  vim.cmd("enew")
  local buf = vim.api.nvim_get_current_buf()
  vim.b[buf].envi_plain = "PlainTerminal"
  local job = law.plain("PlainTerminal", function()
    return vim.fn.jobstart(argv, { term = true })
  end)
  if type(job) ~= "number" or job <= 0 then
    return vim.notify("PlainTerminal: could not start " .. argv[1], vim.log.levels.ERROR, { title = "envi-control" })
  end
  plain_n = plain_n + 1
  pcall(vim.api.nvim_buf_set_name, buf, ("plain://%d/%s"):format(plain_n, vim.fs.basename(argv[1])))
  vim.cmd.startinsert()
end

-- Pane and tab commands the slice-1 Cmd extras need (DESIGN #28, #34, #35).
local function split_pane(a)
  local dir = vim.trim(a.args) ~= "" and vim.trim(a.args) or "right"
  if not LOCAL_SPLIT[dir] then
    return vim.notify("SplitPane: left|right|above|below", vim.log.levels.ERROR, { title = "envi-control" })
  end
  vim.cmd(LOCAL_SPLIT[dir])
end

local function open_tab(a)
  vim.cmd("tabnew")
  if a.args ~= "" then
    vim.t.name = a.args
  end
end

local function close_pane()
  local wins = vim.tbl_filter(function(w)
    return vim.api.nvim_win_get_config(w).relative == ""
  end, vim.api.nvim_tabpage_list_wins(0))
  local floating = vim.api.nvim_win_get_config(0).relative ~= ""
  if not floating and #wins <= 1 and #vim.api.nvim_list_tabpages() <= 1 then
    return vim.notify("ClosePane: last window; :detach leaves envi", vim.log.levels.INFO, { title = "envi-control" })
  end
  -- A terminal's buffer stays (hidden): its program keeps running.
  pcall(vim.api.nvim_win_close, 0, false)
end

---@class envi.Command
---@field fn fun(a: table)
---@field nargs string
---@field bang? boolean
---@field complete? string|fun(lead: string, line: string, pos: integer): string[]
---@field desc string
---@field destructive? boolean

---@type table<string, envi.Command>
M.registry = {
  OpenTerminal = {
    fn = open_terminal,
    nargs = "*",
    complete = "shellcmd",
    desc = "New herdr-core terminal in this window (no cmd: a shell)",
  },
  SplitTerminal = {
    fn = split_terminal,
    nargs = "+",
    complete = complete_split,
    desc = "New herdr-core terminal in a split, tab or float: {left|right|above|below|tab|float} [cmd…]",
  },
  PickTerminal = { fn = pick_terminal, nargs = "0", desc = "Pick a live herdr-core terminal" },
  RenameTerminal = {
    fn = rename_terminal,
    nargs = "?",
    complete = function()
      return {}
    end,
    desc = "Rename this terminal (a label every Neovim sees)",
  },
  KillTerminal = {
    fn = kill_terminal,
    nargs = "?",
    bang = true,
    complete = complete_terms,
    desc = "End a terminal's program and remove it (asks; ! skips)",
    destructive = true,
  },
  CheckCore = { fn = check_core, nargs = "0", desc = "Show herdr-core's state, version and live terminals" },
  PlainTerminal = {
    fn = plain_terminal,
    nargs = "*",
    complete = "shellcmd",
    desc = "Escape hatch: a plain Neovim terminal that is not kept",
  },
  SplitPane = {
    fn = split_pane,
    nargs = "?",
    complete = function(lead)
      return vim.tbl_filter(function(w)
        return vim.startswith(w, lead)
      end, { "left", "right", "above", "below" })
    end,
    desc = "Split this window: left|right|above|below",
  },
  OpenTab = {
    fn = open_tab,
    nargs = "?",
    complete = function()
      return {}
    end,
    desc = "New tab page [name]",
  },
  ClosePane = { fn = close_pane, nargs = "0", desc = "Close this window; a terminal keeps running" },
}

--- Create every user command. Idempotent.
---@param viewer envi.Viewer
function M.setup(viewer)
  M.viewer = viewer
  for name, c in pairs(M.registry) do
    vim.api.nvim_create_user_command(name, function(a)
      c.fn(a)
    end, {
      nargs = c.nargs == "0" and 0 or c.nargs,
      bang = c.bang or nil,
      complete = c.complete,
      desc = c.desc,
      force = true,
    })
  end
end

-- Exposed for tests.
M._resolve = resolve
M._open_in = open_in

return M
