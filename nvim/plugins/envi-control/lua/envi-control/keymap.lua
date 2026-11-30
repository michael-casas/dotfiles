-- envi-control.keymap: applies keys.lua. Every row becomes
--   vim.keymap.set(mode, lhs, "<Cmd>" .. cmd .. "<CR>", { desc = desc })
-- so a map and its command cannot drift apart. Nothing is installed unless
-- the table passes the checks that need no fixture (rules 1, 2, 4, 7, 8).
local keycheck = require("envi-control.keycheck")

local M = {}

M.applied = {} ---@type {mode:string, lhs:string}[]

---@param o? {rows?: table[], mac_extras?: boolean}
---@return boolean ok, string[]? findings
function M.apply(o)
  o = o or {}
  local rows = o.rows or require("envi-control.keys")
  local registry = require("envi-control.commands").registry
  local findings = keycheck.check(rows, { registry = registry })
  if #findings > 0 then
    local lines = vim.tbl_map(keycheck.format, findings)
    vim.notify(
      "control keys not installed:\n" .. table.concat(lines, "\n"),
      vim.log.levels.ERROR,
      { title = "envi-control" }
    )
    return false, lines
  end
  local mac = o.mac_extras
  if mac == nil then
    mac = vim.fn.has("mac") == 1
  end
  M.remove()
  local groups = {}
  for _, row in ipairs(rows) do
    if row.group then
      groups[#groups + 1] = { row.lhs, group = row.desc, mode = row.mode }
    elseif row.platform ~= "mac-extra" or mac then
      local mode_list = type(row.mode) == "table" and row.mode or { row.mode }
      for _, mode in ipairs(mode_list) do
        vim.keymap.set(mode, row.lhs, "<Cmd>" .. row.cmd .. "<CR>", { desc = row.desc, silent = true })
        M.applied[#M.applied + 1] = { mode = mode, lhs = row.lhs }
      end
    end
  end
  -- Only when which-key is already loaded: requiring it here would load it
  -- early. In envi the group is also in the which-key spec (plugins/envi-control.lua).
  local wk = package.loaded["which-key"]
  if wk and wk.add and #groups > 0 then
    wk.add(groups)
  end
  return true
end

--- Remove what apply() installed.
function M.remove()
  for _, m in ipairs(M.applied) do
    pcall(vim.keymap.del, m.mode, m.lhs)
  end
  M.applied = {}
end

return M
