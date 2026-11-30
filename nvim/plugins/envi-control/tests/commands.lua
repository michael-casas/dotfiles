-- Commands: every registered command exists with a desc and (when it takes
-- arguments) a completion; no name clashes with envi's existing commands; a
-- completion never spawns `hc`; the slice-1 command bodies work on the stub.
local F = dofile(vim.fn.getcwd() .. "/tests/support/fixture.lua")
local commands = require("envi-control.commands")
local envi = require("envi-control")
envi.setup({ keys = false })

local existing = {}
for _, name in ipairs(vim.fn.readfile(F.root .. "/tests/fixtures/envi-cmds.txt")) do
  if name ~= "" and not name:match("^#") then
    existing[name] = true
  end
end
F.ok(vim.tbl_count(existing) > 50, "envi-cmds.txt fixture is populated")

local SLICE1 = {
  "OpenTerminal",
  "SplitTerminal",
  "PickTerminal",
  "RenameTerminal",
  "KillTerminal",
  "CheckCore",
  "PlainTerminal",
}
for _, name in ipairs(SLICE1) do
  F.ok(commands.registry[name], "registry has " .. name)
end

local user = vim.api.nvim_get_commands({})
for name, c in pairs(commands.registry) do
  F.ok(user[name], name .. " is a user command")
  F.ok(c.desc and c.desc ~= "", name .. " has a desc")
  F.ok(name:match("^%u%l+%u"), name .. " is <Verb><Noun>")
  F.ok(not existing[name], name .. " is not already an envi command")
  if c.nargs ~= "0" then
    F.ok(c.complete ~= nil, name .. " has a completion")
  end
end

-- Completions read the cache only.
require("envi-control.viewer")._cache.t3 =
  { address = "t3", state = "live", labels = { ["herdr.nvim.title"] = "tests" } }
F.reset()
for name, c in pairs(commands.registry) do
  if type(c.complete) == "function" then
    local ok, list = pcall(c.complete, "", name .. " ", #name + 1)
    F.ok(ok and type(list) == "table", name .. " completion returns a list")
  end
end
F.eq({ "t3", "tests" }, vim.fn.getcompletion("KillTerminal ", "cmdline"), "KillTerminal completes addresses and titles")
F.eq(
  { "left", "right", "above", "below", "tab", "float" },
  vim.fn.getcompletion("SplitTerminal ", "cmdline"),
  "SplitTerminal completes where"
)
F.eq(0, #F.calls(), "completion spawned nothing")

-- argv rule (same as :Hc)
F.eq(nil, commands.argv_of(""), "no args: a shell")
F.eq({ "claude", "--resume" }, commands.argv_of("claude --resume"), "plain words run directly")
F.eq(
  { vim.o.shell, vim.o.shellcmdflag, "make | tee x" },
  commands.argv_of("make | tee x"),
  "shell syntax via the shell"
)

-- :OpenTerminal runs terminal.run and shows a viewer in this window.
F.reset()
local win = vim.api.nvim_get_current_win()
vim.cmd("OpenTerminal echo hi")
local run = F.rpc("terminal.run")[1]
F.eq({ "echo", "hi" }, run and run.params.argv, "OpenTerminal argv")
F.eq(win, vim.api.nvim_get_current_win(), "OpenTerminal: same window")
F.eq("t1", vim.b.hcmux_addr, "OpenTerminal: the buffer is a viewer")
F.eq("terminal", vim.bo.buftype, "OpenTerminal: a terminal buffer")

-- :SplitTerminal right / below / tab
local wins = #vim.api.nvim_tabpage_list_wins(0)
vim.cmd("SplitTerminal right")
F.eq(wins + 1, #vim.api.nvim_tabpage_list_wins(0), "SplitTerminal right adds a window")
F.eq({}, F.rpc("terminal.run")[2].params.argv, "SplitTerminal with no cmd: the shell")
vim.cmd("SplitTerminal below htop")
F.eq({ "htop" }, F.rpc("terminal.run")[3].params.argv, "SplitTerminal below argv")
local tabs = #vim.api.nvim_list_tabpages()
vim.cmd("SplitTerminal tab")
F.eq(tabs + 1, #vim.api.nvim_list_tabpages(), "SplitTerminal tab adds a tab")
local notices = F.notices()
vim.cmd("SplitTerminal sideways")
F.ok(notices[1] and notices[1].msg:find("left|right", 1, true), "SplitTerminal rejects an unknown where")

-- Failure: no window left behind, one notice, no plain terminal.
vim.cmd("tabonly")
vim.cmd("only")
vim.cmd("enew")
wins = #vim.api.nvim_tabpage_list_wins(0)
vim.env.HC_STUB_FAIL, vim.env.HC_STUB_FAIL_METHOD = "refused:invalid", "terminal.run"
notices = F.notices()
vim.cmd("SplitTerminal right")
vim.env.HC_STUB_FAIL, vim.env.HC_STUB_FAIL_METHOD = nil, nil
F.eq(wins, #vim.api.nvim_tabpage_list_wins(0), "failed SplitTerminal closes its window")
F.eq(1, #notices, "one notice on failure")
F.eq("herdr-core", notices[1] and notices[1].title, "notice titled herdr-core")

-- Core down: refuse, no plain terminal, hint names :PlainTerminal.
vim.env.HC_STUB_FAIL = "down"
require("envi-control.hc").wait_sync("server.status")
vim.env.HC_STUB_FAIL = nil
notices = F.notices()
F.reset()
vim.cmd("OpenTerminal")
F.eq(0, #F.calls(), "down: OpenTerminal spawns nothing (breaker)")
F.ok(notices[1] and notices[1].msg:find(":PlainTerminal", 1, true), "down: hint names :PlainTerminal")
F.ok(notices[1] and notices[1].msg:find("hc server start", 1, true), "down: hint says how to start core")
require("envi-control.hc").reset()

-- :RenameTerminal labels through the adapter.
vim.cmd("OpenTerminal")
local addr = vim.b.hcmux_addr
F.reset()
vim.cmd("RenameTerminal my build")
F.wait_for(function()
  return #F.rpc("terminal.label") == 1
end, 3000, "terminal.label")
local lab = F.rpc("terminal.label")[1].params
F.eq({ terminal = addr, labels = { ["herdr.nvim.title"] = "my build" } }, lab, "RenameTerminal params")

-- :CheckCore: one notice with version and live count.
notices = F.notices()
vim.cmd("CheckCore")
F.wait_for(function()
  return #notices > 0
end, 3000, "CheckCore notice")
F.ok(notices[1].msg:find("core ok", 1, true) and notices[1].msg:find("v0.1.22", 1, true), "CheckCore ok notice")
F.ok(notices[1].msg:find("0 live", 1, true), "CheckCore live count")
vim.env.HC_STUB_FAIL = "down"
notices = F.notices()
vim.cmd("CheckCore")
F.wait_for(function()
  return #notices > 0
end, 3000, "CheckCore down notice")
vim.env.HC_STUB_FAIL = nil
require("envi-control.hc").reset()
F.ok(notices[1].msg:find("core down", 1, true), "CheckCore reports down")
F.eq(vim.log.levels.ERROR, notices[1].level, "CheckCore down is an error")
F.eq(0, #vim.tbl_filter(function(c)
  return c.argv[1] == "server" and c.argv[2] ~= "status"
end, F.calls()), "CheckCore never starts core")

-- :PickTerminal with the built-in viewer goes through vim.ui.select.
local items
vim.ui.select = function(list, _, on_choice)
  items = list
  on_choice(nil)
end
vim.cmd("PickTerminal")
F.ok(items and vim.tbl_contains(items, addr), "PickTerminal lists live terminals")

-- :PlainTerminal: allowed, marked, named plain://, zero violations.
local law = require("envi-control.law")
law.clear()
vim.cmd("PlainTerminal true")
F.ok(vim.b.envi_plain, "PlainTerminal marks the buffer")
F.ok(vim.api.nvim_buf_get_name(0):find("^plain://"), "PlainTerminal buffer is plain://")
F.eq(0, #law.violations(), "PlainTerminal is not a violation")
F.eq("PLAIN", envi.statusline(), "statusline shows PLAIN")

-- Pane and tab commands used by the Cmd extras.
vim.cmd("tabonly")
vim.cmd("only")
vim.cmd("SplitPane right")
F.eq(2, #vim.api.nvim_tabpage_list_wins(0), "SplitPane right")
vim.cmd("ClosePane")
F.eq(1, #vim.api.nvim_tabpage_list_wins(0), "ClosePane")
notices = F.notices()
vim.cmd("ClosePane")
F.eq(1, #vim.api.nvim_tabpage_list_wins(0), "ClosePane keeps the last window")
F.ok(notices[1] and notices[1].msg:find(":detach", 1, true), "ClosePane on the last window points at :detach")
vim.cmd("OpenTab work")
F.eq(2, #vim.api.nvim_list_tabpages(), "OpenTab")
F.eq("work", vim.t.name, "OpenTab name")

F.done("commands")
