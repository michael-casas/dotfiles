-- envi-control: Neovim as envi's control plane on herdr-core.
-- Commands, control keys, the terminal law and the confirm policy, over one
-- adapter (envi-control.hc). See README.md.
local M = {}

M.config = {
  viewer = nil, -- the viewer port (hcmux in envi); nil = the built-in viewer
  law = { mode = nil }, -- "enforce" | "warn" | "off"; ENVI_LAW and vim.g.envi_law win
  keys = true, -- apply keys.lua
  mac_extras = nil, -- nil = on macOS only
}

M.law = require("envi-control.law")

local group = vim.api.nvim_create_augroup("envi-control", { clear = true })

---@param opts? table
function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})
  local viewer = M.config.viewer or require("envi-control.viewer").builtin
  M.viewer = viewer
  require("envi-control.commands").setup(viewer)
  M.law.setup(viewer, M.config.law)
  if M.config.keys then
    require("envi-control.keymap").apply({ mac_extras = M.config.mac_extras })
  end
  vim.api.nvim_clear_autocmds({ group = group })
  -- A snapshot on hcmux's event stream means core is reachable again.
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "HcmuxChanged",
    callback = function()
      require("envi-control.hc").reset()
    end,
  })
  return M
end

--- Statusline flags: `core ✗` when core is not reachable, `LAW n` with law
--- violations, `PLAIN` in a plain terminal. Empty when all is well.
function M.statusline()
  local parts = {}
  local state = require("envi-control.hc").state
  if state == "missing" or state == "down" then
    parts[#parts + 1] = "core ✗"
  end
  local n = #M.law.violations()
  if n > 0 then
    parts[#parts + 1] = "LAW " .. n
  end
  if vim.b.envi_plain then
    parts[#parts + 1] = "PLAIN"
  end
  return table.concat(parts, " ")
end

return M
