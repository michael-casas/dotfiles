-- Keys: after keymap.apply(), every row is mapped with its desc and runs its
-- command; which-key groups registered; mac-extra rows are skipped when
-- mac_extras = false; a table that fails the checks installs nothing.
local F = dofile(vim.fn.getcwd() .. "/tests/support/fixture.lua")
vim.g.mapleader = " "
local groups = {}
package.loaded["which-key"] = {
  add = function(spec)
    vim.list_extend(groups, spec)
  end,
}
local keys = require("envi-control.keys")
local keymap = require("envi-control.keymap")
local keycheck = require("envi-control.keycheck")
require("envi-control").setup({ keys = false })

-- Slice 1's set, as the design (and, pending, keybinder) scoped it.
local want = {
  ["<leader>tt"] = "OpenTerminal",
  ["<leader>tl"] = "SplitTerminal right",
  ["<leader>tj"] = "SplitTerminal below",
  ["<leader>tp"] = "PickTerminal",
  ["<leader>tr"] = "RenameTerminal",
  ["<leader>tx"] = "KillTerminal",
}
local leader_rows = vim.tbl_filter(function(r)
  return r.platform == "all" and not r.group
end, keys)
F.eq(6, #leader_rows, "six leader maps")
for _, r in ipairs(leader_rows) do
  F.eq(want[r.lhs], r.cmd, r.lhs .. " command")
  F.eq("n", r.mode, r.lhs .. " is normal mode")
  F.ok(not r.lhs:find("<D-", 1, true), r.lhs .. " core key uses no <D-…>")
end
local extras = vim.tbl_filter(function(r)
  return r.platform == "mac-extra"
end, keys)
F.eq(
  { "<D-CR>", "<D-d>", "<D-t>", "<D-w>" },
  vim.tbl_map(function(r)
    return r.lhs
  end, extras),
  "four Cmd extras"
)

-- apply with mac extras
F.ok(keymap.apply({ mac_extras = true }), "apply succeeds")
for _, r in ipairs(keys) do
  if not r.group then
    for _, mode in ipairs(type(r.mode) == "table" and r.mode or { r.mode }) do
      local m = vim.fn.maparg(r.lhs, mode, false, true)
      F.eq(r.desc, m.desc, mode .. " " .. r.lhs .. " desc")
      F.eq("<Cmd>" .. r.cmd .. "<CR>", m.rhs, mode .. " " .. r.lhs .. " runs its command")
    end
  end
end
F.ok(
  vim.iter(groups):any(function(g)
    return g[1] == "<leader>t" and g.group ~= nil
  end),
  "which-key group <leader>t registered"
)

-- Pressing a key runs its command.
F.reset()
vim.api.nvim_feedkeys(vim.keycode(" tt"), "x", false)
F.wait_for(function()
  return #F.rpc("terminal.run") == 1
end, 3000, "<leader>tt -> terminal.run")
F.ok(vim.b.hcmux_addr ~= nil, "<leader>tt opened a viewer")
vim.cmd.stopinsert()

-- mac_extras = false skips the Cmd rows.
keymap.apply({ mac_extras = false })
F.eq("", vim.fn.maparg("<D-w>", "n"), "no <D-w> without mac extras")
F.eq("", vim.fn.maparg("<D-w>", "t"), "no t <D-w> without mac extras")
F.ok(vim.fn.maparg("<leader>tt", "n") ~= "", "leader maps stay")

-- A broken table installs nothing.
keymap.remove()
local notices = F.notices()
local ok = keymap.apply({
  rows = {
    { mode = "n", lhs = "<leader>tq", cmd = "OpenTerminal", desc = "a", platform = "all" },
    { mode = "n", lhs = "<leader>tq", cmd = "PickTerminal", desc = "b", platform = "all" },
  },
})
F.eq(false, ok, "duplicate rows refuse")
F.eq("", vim.fn.maparg("<leader>tq", "n"), "nothing installed")
F.ok(notices[1] and notices[1].msg:find("rule 1", 1, true), "the finding is reported")

-- The rules themselves.
local registry = require("envi-control.commands").registry
local function rules(rows, o)
  return vim.tbl_map(function(f)
    return f.rule
  end, keycheck.check(rows, vim.tbl_extend("force", { registry = registry }, o or {})))
end
F.eq({}, rules(keys), "keys.lua passes rules 1, 2, 4, 7, 8")
F.eq(
  { 2 },
  rules({
    { mode = "n", lhs = "<leader>z", cmd = "OpenTerminal", desc = "a", platform = "all" },
    { mode = "n", lhs = "<leader>zz", cmd = "PickTerminal", desc = "b", platform = "all" },
  }),
  "rule 2 prefix shadowing"
)
F.eq(
  {},
  rules({
    { mode = "n", lhs = "<leader>z", group = true, desc = "g", platform = "all" },
    { mode = "n", lhs = "<leader>zz", cmd = "PickTerminal", desc = "b", platform = "all" },
  }),
  "rule 2 exempts groups"
)
F.eq(
  { 3 },
  rules({ { mode = "n", lhs = "<leader>ft", cmd = "OpenTerminal", desc = "x", platform = "all" } }, {
    baseline = { { mode = "n", key = "<Space>ft", desc = "Terminal (Root Dir)" } },
  }),
  "rule 3 baseline collision"
)
F.eq(
  {},
  rules({
    {
      mode = "n",
      lhs = "<leader>ft",
      cmd = "OpenTerminal",
      desc = "x",
      platform = "all",
      replaces = "Terminal (Root Dir)",
    },
  }, { baseline = { { mode = "n", key = "<Space>ft", desc = "Terminal (Root Dir)" } } }),
  "rule 3 replaces"
)
F.eq(
  { 4, 4 },
  rules({
    { mode = "n", lhs = "<leader>zy", cmd = "NoSuchCommand", platform = "all" },
  }),
  "rule 4 no desc and unknown command"
)
F.eq(
  { 7 },
  rules({
    {
      mode = "n",
      lhs = "<D-y>",
      cmd = "OpenTab",
      desc = "x",
      platform = "mac-extra",
      alacritty = { chars = "\27[1;9u" },
    },
  }),
  "rule 7 wrong chars"
)
F.eq(
  { 8 },
  rules({ { mode = "n", lhs = "<D-y>", cmd = "OpenTab", desc = "x", platform = "all" } }),
  "rule 8 <D-> in core"
)

F.done("keys")
