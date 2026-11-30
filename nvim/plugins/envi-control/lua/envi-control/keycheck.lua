-- envi-control.keycheck: the conflict rules over keys.lua (DESIGN §5.3).
-- Pure functions; used by scripts/check-keys.lua and, for the rules that
-- need no fixture, by keymap.apply() before it installs anything.
--
--   1 duplicate lhs        two rows, same mode, same normalised lhs
--   2 prefix shadowing     one lhs a strict prefix of another (unless group)
--   3 baseline collision   lhs already mapped in the real config (fixture),
--                          unless the row says replaces = "<that desc>"
--   4 missing pieces       no desc, or a command not in the registry
--   7 mac extras           mac-extra without alacritty, or chars ≠ ESC[<cp>;9u
--   8 policy               a platform "all" row using <D-…>
local M = {}

M.LEADER = "<Space>"

--- Canonical key notation for `lhs`, with <leader> expanded.
---@param lhs string
function M.normalize(lhs)
  local s = lhs:gsub("<[Ll][Ee][Aa][Dd][Ee][Rr]>", M.LEADER)
  return vim.fn.keytrans(vim.keycode(s))
end

---@param row table
---@return string[]
local function modes(row)
  return type(row.mode) == "table" and row.mode or { row.mode }
end

--- One entry per (mode, lhs) of every row.
---@param rows table[]
---@return {mode:string, lhs:string, key:string, raw:string, row:table}[]
function M.entries(rows)
  local ret = {}
  for _, row in ipairs(rows) do
    for _, mode in ipairs(modes(row)) do
      local key = M.normalize(row.lhs)
      ret[#ret + 1] = { mode = mode, lhs = row.lhs, key = key, raw = vim.keycode(key), row = row }
    end
  end
  return ret
end

--- Number of real mappings (group rows are labels, not mappings).
function M.count(rows)
  local n = 0
  for _, e in ipairs(M.entries(rows)) do
    if not e.row.group then
      n = n + 1
    end
  end
  return n
end

--- The key a mac extra should send, from its lhs: <D-x> -> codepoint of x.
local NAMED = { CR = 13, Tab = 9, Space = 32, Esc = 27, BS = 127 }
function M.codepoint(lhs)
  local k = lhs:match("^<D%-(.+)>$")
  if not k then
    return nil
  end
  if NAMED[k] then
    return NAMED[k]
  end
  if vim.fn.strchars(k) == 1 then
    return vim.fn.char2nr(k)
  end
end

---@param rows table[] keys.lua
---@param o {registry?: table<string, any>, baseline?: {mode:string, key:string, desc:string}[], rules?: table<integer, boolean>}
---@return {rule:integer, mode:string, lhs:string, what:string}[]
function M.check(rows, o)
  o = o or {}
  local on = o.rules or { [1] = true, [2] = true, [3] = true, [4] = true, [7] = true, [8] = true }
  local findings = {}
  local function add(rule, e, what)
    findings[#findings + 1] = { rule = rule, mode = e.mode, lhs = e.lhs, what = what }
  end
  local entries = M.entries(rows)

  if on[1] then
    local seen = {}
    for _, e in ipairs(entries) do
      local id = e.mode .. "\0" .. e.key
      if seen[id] then
        add(1, e, "duplicate of " .. seen[id].lhs)
      else
        seen[id] = e
      end
    end
  end

  if on[2] then
    for _, a in ipairs(entries) do
      for _, b in ipairs(entries) do
        if a ~= b and a.mode == b.mode and #a.raw < #b.raw and b.raw:sub(1, #a.raw) == a.raw and not a.row.group then
          add(2, a, "shadows " .. b.lhs .. " (waits for timeoutlen)")
        end
      end
    end
  end

  if on[3] and o.baseline then
    for _, e in ipairs(entries) do
      for _, m in ipairs(o.baseline) do
        if m.mode == e.mode and m.key == e.key and e.row.replaces ~= m.desc then
          add(3, e, ("already mapped in envi: %q"):format(m.desc))
        end
      end
    end
  end

  if on[4] then
    for _, e in ipairs(entries) do
      if not e.row.desc or e.row.desc == "" then
        add(4, e, "no desc")
      end
      if not e.row.group then
        local name = e.row.cmd and e.row.cmd:match("^[%.%'<>,%d]*(%a%w*)")
        if not name then
          add(4, e, "no command")
        elseif o.registry and not o.registry[name] then
          add(4, e, "command " .. name .. " is not in commands.lua")
        end
      end
    end
  end

  if on[7] then
    for _, e in ipairs(entries) do
      if e.row.platform == "mac-extra" then
        local a = e.row.alacritty
        local cp = M.codepoint(e.lhs)
        if not a then
          add(7, e, "mac-extra without an alacritty binding")
        elseif not cp or a.chars ~= ("\27[%d;9u"):format(cp) then
          add(7, e, ("alacritty chars %q is not ESC[%s;9u"):format(tostring(a.chars), tostring(cp)))
        end
      end
    end
  end

  if on[8] then
    for _, e in ipairs(entries) do
      if e.row.platform == "all" and e.lhs:find("<D-", 1, true) then
        add(8, e, "a core (platform all) key uses <D-…>")
      elseif e.row.platform ~= "all" and e.row.platform ~= "mac-extra" then
        add(8, e, "platform must be all or mac-extra")
      end
    end
  end

  return findings
end

--- Read tests/fixtures/envi-maps.tsv: mode \t key \t desc per line.
---@param path string
function M.read_baseline(path)
  local ret = {}
  for line in io.lines(path) do
    local mode, key, desc = line:match("^([^\t]+)\t([^\t]+)\t?(.*)$")
    if mode and not line:match("^#") then
      ret[#ret + 1] = { mode = mode, key = key, desc = desc }
    end
  end
  return ret
end

--- "rule N, mode, lhs, what" per finding.
function M.format(f)
  return ("rule %d, %s, %s, %s"):format(f.rule, f.mode, f.lhs, f.what)
end

return M
