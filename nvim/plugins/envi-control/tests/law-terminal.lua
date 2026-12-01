-- The law, tier 1 (DESIGN §2.7 cases 1-7): every channel with a PTY is an hc
-- viewer (`hc attach … <addr>`) or explicitly plain. Case 8 (keyed re-attach)
-- belongs to slice 2.
local F = dofile(vim.fn.getcwd() .. "/tests/support/fixture.lua")
local envi = require("envi-control")
local law = require("envi-control.law")
local lt = require("envi-control.law.terminal")
envi.setup({ keys = false })
F.eq("enforce", law.mode, "default mode is enforce")

local function fresh()
  vim.cmd("enew!")
  return vim.api.nvim_get_current_buf()
end

--- Every PTY is a viewer or plain; returns the offenders.
local function plain_ptys()
  return vim.tbl_filter(function(c)
    local buf = c.buf
    local plain = buf and buf > 0 and vim.api.nvim_buf_is_valid(buf) and vim.b[buf].envi_plain
    return not F.is_viewer(c.argv) and not plain
  end, F.pty_channels())
end

-- Case 1: jobstart{term=true}
F.reset()
local buf = fresh()
local job = vim.fn.jobstart({ "true" }, { term = true })
F.ok(job > 0, "case 1: jobstart returns a job id")
local run = F.rpc("terminal.run")
F.eq(1, #run, "case 1: one terminal.run")
F.eq({ "true" }, run[1] and run[1].params.argv, "case 1: argv")
F.eq("law", run[1] and run[1].params.labels["herdr.nvim.via"], "case 1: labelled via=law")
F.eq("t1", vim.b[buf].hcmux_addr, "case 1: the caller's buffer is the viewer")
F.ok(F.is_viewer(vim.api.nvim_get_chan_info(vim.bo[buf].channel).argv), "case 1: its job is hc attach")
F.eq({}, plain_ptys(), "case 1: no plain PTY")

-- Case 2: termopen with a string
F.reset()
fresh()
vim.fn.termopen("echo hi")
run = F.rpc("terminal.run")
F.eq({ vim.o.shell, vim.o.shellcmdflag, "echo hi" }, run[1] and run[1].params.argv, "case 2: string -> shell argv")
F.eq({}, plain_ptys(), "case 2: no plain PTY")

-- Size and cwd come from the caller.
F.ok(run[1].params.size and run[1].params.size.cols > 0, "size is the window's")
F.eq(vim.fn.getcwd(), run[1].params.cwd, "cwd defaults to getcwd()")

-- on_exit still fires (Snacks and friends rely on it).
fresh()
local exited
job = vim.fn.jobstart({ "sleep", "100" }, {
  term = true,
  on_exit = function(_, code)
    exited = code
  end,
})
vim.fn.jobstop(job)
F.wait_for(function()
  return exited ~= nil
end, 3000, "on_exit")
F.ok(exited ~= nil, "on_exit fires when the view ends")

-- Non-terminal jobs pass straight through.
F.reset()
local out = {}
job = vim.fn.jobstart({ "echo", "plain-job" }, {
  stdout_buffered = true,
  on_stdout = function(_, d)
    out = d
  end,
})
vim.fn.jobwait({ job }, 3000)
F.eq("plain-job", out[1], "non-terminal jobstart is untouched")
F.eq(0, #F.rpc("terminal.run"), "non-terminal jobstart makes no terminal.run")

-- Case 3: the typed :terminal
local detached = false
vim.api.nvim_create_user_command("Detach", function()
  detached = true
end, {})
vim.cmd([[cnoreabbrev <expr> qd (getcmdtype() ==# ':' && getcmdline() ==# 'qd') ? 'Detach' : 'qd']])
local opened = {}
local orig = require("envi-control.commands").registry.OpenTerminal.fn
require("envi-control.commands").registry.OpenTerminal.fn = function(a)
  opened[#opened + 1] = a.args
  orig(a)
end
for _, word in ipairs({ "te", "ter", "term", "termin", "terminal" }) do
  for _, rest in ipairs({ "", " echo x" }) do
    fresh()
    local before = #opened
    vim.api.nvim_feedkeys(":" .. word .. rest .. "\r", "tx", false)
    F.eq(before + 1, #opened, "case 3: :" .. word .. rest .. " ran :OpenTerminal")
    F.eq(vim.trim(rest), opened[#opened], "case 3: :" .. word .. rest .. " arguments")
  end
end
F.eq("OpenTerminal x", lt.rewrite("terminal ++curwin x"), "++opts are dropped")
F.eq(nil, lt.rewrite("tabnew"), ":tabnew is not :terminal")
F.eq(nil, lt.rewrite("t."), ":t. is not :terminal")
F.eq({}, plain_ptys(), "case 3: no plain PTY")
local tabs = #vim.api.nvim_list_tabpages()
local before = #opened
vim.api.nvim_feedkeys(":tabnew\r", "tx", false)
F.eq(tabs + 1, #vim.api.nvim_list_tabpages(), "case 3: :tabnew untouched")
vim.cmd("tabclose")
fresh()
vim.api.nvim_buf_set_lines(0, 0, -1, false, { "line" })
vim.api.nvim_feedkeys(":t.\r", "tx", false)
F.eq({ "line", "line" }, vim.api.nvim_buf_get_lines(0, 0, -1, false), "case 3: :t. untouched")
F.eq(before, #opened, "case 3: neither ran :OpenTerminal")
vim.api.nvim_feedkeys(":qd\r", "tx", false)
F.ok(detached, "case 3: :qd still expands to :Detach")
F.eq("law: :terminal opens an hc terminal", vim.fn.maparg("<CR>", "c", false, true).desc, "cmap desc")

-- Case 4: scripted :terminal is reported, and stopped in enforce.
law.clear()
fresh()
local notices = F.notices()
vim.cmd("terminal sleep 30")
local tbuf = vim.api.nvim_get_current_buf()
local chan = vim.bo[tbuf].channel
F.eq(1, #law.violations(), "case 4: one violation")
F.ok(table.concat(law.violations()[1].argv, " "):find("sleep 30", 1, true), "case 4: violation has the real argv")
F.ok(law.violations()[1].traceback ~= nil, "case 4: and a traceback")
F.ok(notices[1] and notices[1].msg:find("stopped", 1, true), "case 4: one notice")
F.wait_for(function()
  return vim.fn.jobwait({ chan }, 0)[1] ~= -1
end, 200, "case 4: the job is gone within 200 ms")
F.wait_for(function()
  return not vim.api.nvim_buf_is_valid(tbuf)
end, 500, "case 4: the plain buffer is replaced")
F.ok(vim.api.nvim_buf_get_lines(0, 0, -1, false)[2]:find("herdr-core", 1, true), "case 4: the window says why")
F.eq("LAW 1", envi.statusline(), "case 4: statusline flag")
F.eq({}, plain_ptys(), "case 4: no plain PTY left")

-- Case 5: env travels only in the RPC params.
F.reset()
law.clear()
fresh()
local secret_val = "s3cr3t" .. "-value"
vim.fn.jobstart({ "psql" }, { term = true, env = { SECRET = secret_val } })
run = F.rpc("terminal.run")[1]
F.eq(secret_val, run and run.params.env.SECRET, "case 5: env in terminal.run params")
F.ok(not vim.tbl_contains(run.params.argv, secret_val), "case 5: not in argv")
F.ok(not vim.inspect(run.params.labels):find("s3cr3t", 1, true), "case 5: not in labels")
for _, c in ipairs(F.calls()) do
  F.ok(not table.concat(c.argv, " "):find("s3cr3t", 1, true), "case 5: not on any command line")
end
F.ok(not vim.inspect(law.violations()):find("s3cr3t", 1, true), "case 5: not in the law log")

-- Case 6: terminal.run fails -> 0, one notice, no plain terminal.
vim.env.HC_STUB_FAIL, vim.env.HC_STUB_FAIL_METHOD = "refused:invalid", "terminal.run"
buf = fresh()
notices = F.notices()
job = vim.fn.jobstart({ "true" }, { term = true })
vim.env.HC_STUB_FAIL, vim.env.HC_STUB_FAIL_METHOD = nil, nil
F.eq(0, job, "case 6: jobstart returns 0")
F.eq(1, #notices, "case 6: one notice")
F.ok(notices[1] and notices[1].msg:find(":PlainTerminal", 1, true), "case 6: notice names the escape hatch")
F.eq("", vim.bo[buf].buftype, "case 6: the buffer is not a terminal")
F.eq({}, plain_ptys(), "case 6: no plain PTY")
-- Core down: refused at once, no plain terminal.
vim.env.HC_STUB_FAIL = "down"
require("envi-control.hc").wait_sync("server.status")
vim.env.HC_STUB_FAIL = nil
F.reset()
fresh()
F.notices()
F.eq(0, vim.fn.termopen("true"), "down: termopen returns 0")
F.eq(0, #F.calls(), "down: nothing spawned")
require("envi-control.hc").reset()

-- Case 7: :PlainTerminal and law.plain are allowed and marked.
law.clear()
vim.cmd("PlainTerminal true")
F.ok(vim.b.envi_plain, "case 7: :PlainTerminal marked")
fresh()
law.plain("test needs a Neovim PTY", function()
  vim.fn.jobstart({ "sleep", "5" }, { term = true })
end)
F.eq("test needs a Neovim PTY", vim.b.envi_plain, "case 7: law.plain marks with its reason")
F.eq(0, #law.violations(), "case 7: zero violations")
F.eq({}, plain_ptys(), "case 7: every PTY is a viewer or plain")
F.ok(not pcall(law.plain, "", function() end), "law.plain needs a reason")

-- warn: report only, nothing stopped, nothing rerouted.
vim.env.ENVI_LAW = "warn"
envi.setup({ keys = false })
F.eq("warn", law.mode, "ENVI_LAW=warn")
law.clear()
F.reset()
fresh()
F.notices()
vim.cmd("terminal sleep 30")
chan = vim.bo.channel
vim.wait(150, function()
  return false
end)
F.eq(1, #law.violations(), "warn: reported")
F.eq(-1, vim.fn.jobwait({ chan }, 0)[1], "warn: not stopped")
F.eq(0, #F.rpc("terminal.run"), "warn: no reroute")
vim.fn.jobstop(chan)

-- off: nothing installed.
vim.env.ENVI_LAW = "off"
envi.setup({ keys = false })
F.eq("off", law.mode, "ENVI_LAW=off")
law.clear()
fresh()
vim.cmd("terminal true")
F.eq(0, #law.violations(), "off: no backstop")
F.eq("", vim.fn.maparg("<CR>", "c"), "off: no command-line mapping")
F.eq(nil, lt.orig.jobstart, "off: jobstart not wrapped")

-- No hc at all: enforce drops to warn and says so.
vim.env.ENVI_LAW = nil
local path = vim.env.PATH
vim.env.PATH = "/usr/bin:/bin"
notices = F.notices()
envi.setup({ keys = false })
vim.wait(50, function()
  return false
end)
vim.env.PATH = path
F.eq("warn", law.mode, "no hc: warn")
F.ok(notices[1] and notices[1].msg:find("warn mode", 1, true), "no hc: said once")

F.done("law-terminal")
