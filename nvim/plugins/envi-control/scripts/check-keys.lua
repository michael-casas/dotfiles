-- The conflict check (DESIGN §5.3), with Neovim's Lua and no config:
--   nvim -l nvim/plugins/envi-control/scripts/check-keys.lua
-- Loads keys.lua as data and checks it against the command registry and the
-- baseline dump of the real envi config (tests/fixtures/envi-maps.tsv, made
-- by scripts/dump-maps.sh). Exit 0: "N mappings, 0 conflicts".
-- Exit 1: one line per finding, "rule, mode, lhs, what it collides with".
-- Slice 1 runs rules 1-4, 7 and 8; 5 and 6 (Alacritty defaults, OS-reserved
-- chords) come with the full key table in slice 3.
local root = vim.fs.dirname(vim.fs.dirname(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p")))
package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;" .. package.path

local keycheck = require("envi-control.keycheck")
local keys = require("envi-control.keys")
local registry = require("envi-control.commands").registry
local baseline = keycheck.read_baseline(root .. "/tests/fixtures/envi-maps.tsv")

local findings = keycheck.check(keys, { registry = registry, baseline = baseline })
local n = keycheck.count(keys)
if #findings == 0 then
  io.stdout:write(("%d mappings, 0 conflicts (baseline: %d envi mappings)\n"):format(n, #baseline))
  os.exit(0)
end
for _, f in ipairs(findings) do
  io.stdout:write(keycheck.format(f) .. "\n")
end
io.stdout:write(("%d mappings, %d conflicts\n"):format(n, #findings))
os.exit(1)
