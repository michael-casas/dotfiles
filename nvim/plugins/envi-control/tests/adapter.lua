-- The adapter: argv and RPC shapes, one callback per call, every error kind,
-- timeout, the circuit breaker, env never in argv, no CLI fallback with env.
local F = dofile(vim.fn.getcwd() .. "/tests/support/fixture.lua")
local hc = require("envi-control.hc")
hc.breaker_ms = 300

--- Run an async adapter call; return its (value, err) and the callback count.
local function sync(fn)
  local n, value, err = 0, nil, nil
  fn(function(v, e)
    n = n + 1
    value, err = v, e
  end)
  F.wait_for(function()
    return n > 0
  end, 5000, "adapter callback")
  vim.wait(80, function()
    return false
  end) -- a second callback would land here
  return value, err, n
end

-- ── shapes ──
local v, err, n = sync(function(cb)
  hc.call("server.status", nil, nil, cb)
end)
F.eq(nil, err, "server.status ok")
F.eq("0.1.22", v and v.version, "server.status version")
F.eq(1, n, "one callback")
F.eq({ "connect" }, F.calls()[1].argv, "rpc goes through hc connect")
F.eq("server.status", F.rpc()[1].method, "rpc method")
F.eq("ok", hc.state, "state ok after success")

F.reset()
v, err = sync(function(cb)
  hc.cli({ "get", "t9" }, nil, cb)
end)
F.eq({ "get", "--json", "t9" }, F.calls()[1].argv, "cli argv: hc <word> --json <rest>")
F.eq("t9", v and v.address, "cli decodes JSON")

local st = sync(function(cb)
  hc.status(function(s, e)
    cb(s, e)
  end)
end)
F.eq("ok", st.state, "status() ok")
F.eq(4242, st.pid, "status() pid")

-- ── env travels only in terminal.run params ──
F.reset()
local secret_val = "x-secret" .. "-value"
v, err = sync(function(cb)
  hc.run({ argv = { "psql" }, cwd = "/tmp", env = { SECRET = secret_val }, labels = { a = "b" } }, cb)
end)
F.eq(nil, err, "run ok")
F.eq("t1", v and v.address, "run returns the address")
local req = F.rpc("terminal.run")[1]
F.eq(secret_val, req and req.params.env.SECRET, "env in RPC params")
F.eq(true, req and req.params.no_notify, "no_notify")
for _, c in ipairs(F.calls()) do
  F.ok(not table.concat(c.argv, " "):find(secret_val, 1, true), "env never in argv")
end
F.eq(1, #F.calls(), "run is one call: no CLI")

-- No CLI fallback: a failing terminal.run with env is just an error.
F.reset()
vim.env.HC_STUB_FAIL, vim.env.HC_STUB_FAIL_METHOD = "refused:invalid", "terminal.run"
v, err = sync(function(cb)
  hc.run({ argv = { "x" }, env = { SECRET = "y" } }, cb)
end)
F.eq("refused", err and err.kind, "refused kind")
F.eq("invalid", err and err.core_kind, "core_kind kept")
F.eq(1, #F.calls(), "no CLI fallback after a failed run")
F.eq("ok", hc.state, "a refusal means core answered")
vim.env.HC_STUB_FAIL, vim.env.HC_STUB_FAIL_METHOD = nil, nil

-- ── down + circuit breaker ──
F.reset()
vim.env.HC_STUB_FAIL = "down"
v, err, n = sync(function(cb)
  hc.call("terminal.list", {}, nil, cb)
end)
F.eq("down", err and err.kind, "down kind")
F.ok(err and err.hint and err.hint:find("hc server start", 1, true), "down hint says how to start core")
F.ok(err and err.hint and err.hint:find(":CheckCore", 1, true), "down hint names :CheckCore")
F.eq(1, n, "one callback when down")
F.eq("down", hc.state, "state down")
local spawned = #F.calls()
v, err = sync(function(cb)
  hc.call("terminal.list", {}, nil, cb)
end)
F.eq("down", err and err.kind, "breaker returns the same error")
F.eq(spawned, #F.calls(), "breaker open: nothing spawned")
vim.env.HC_STUB_FAIL = nil
vim.wait(hc.breaker_ms + 50, function()
  return false
end)
v, err = sync(function(cb)
  hc.call("terminal.list", {}, nil, cb)
end)
F.eq(nil, err, "after the breaker window a real probe runs")
F.eq(spawned + 1, #F.calls(), "probe spawned")
-- HcmuxChanged closes it at once.
vim.env.HC_STUB_FAIL = "down"
sync(function(cb)
  hc.call("terminal.list", {}, nil, cb)
end)
vim.env.HC_STUB_FAIL = nil
hc.reset()
v, err = sync(function(cb)
  hc.call("terminal.list", {}, nil, cb)
end)
F.eq(nil, err, "reset() closes the breaker")

-- cli down: hc's {"error":{message,hint}} on stderr
vim.env.HC_STUB_FAIL = "down"
v, err = sync(function(cb)
  hc.cli({ "ls" }, nil, cb)
end)
F.eq("down", err and err.kind, "cli down kind")
F.eq("core not running", err and err.message, "cli error message parsed")
vim.env.HC_STUB_FAIL = nil
hc.reset()

-- ── timeout ──
hc.timeouts.read = 300
vim.env.HC_STUB_FAIL = "timeout"
v, err, n = sync(function(cb)
  hc.call("terminal.get", { terminal = "t1" }, nil, cb)
end)
F.eq("timeout", err and err.kind, "timeout kind")
F.eq(1, n, "one callback on timeout")
vim.env.HC_STUB_FAIL = nil
hc.reset()
hc.timeouts.read = 5000

-- ── missing ──
F.reset()
local bin = hc.bin
hc.bin = "definitely-not-an-hc-binary"
v, err, n = sync(function(cb)
  hc.call("server.status", nil, nil, cb)
end)
F.eq("missing", err and err.kind, "missing kind")
F.eq(1, n, "one callback when missing")
F.eq("missing", hc.state, "state missing")
F.eq(0, #F.calls(), "nothing spawned when missing")
hc.bin = bin
hc.reset()
hc.state = "unknown"

-- ── spawn: vim.system throws ──
local system = vim.system
vim.system = function()
  error("boom")
end
v, err, n = sync(function(cb)
  hc.call("server.status", nil, nil, cb)
end)
vim.system = system
F.eq("spawn", err and err.kind, "spawn kind")
F.eq(1, n, "one callback when spawn throws")

-- ── protocol: output that is not a reply ──
local garbage = vim.fn.tempname() .. "-hc-garbage"
vim.fn.writefile({ "#!/bin/sh", "cat >/dev/null; echo not-json" }, garbage)
vim.fn.setfperm(garbage, "rwx------")
hc.bin = garbage
v, err = sync(function(cb)
  hc.call("server.status", nil, nil, cb)
end)
F.eq("protocol", err and err.kind, "protocol kind")
F.ok(err and err.message:find("not-json", 1, true), "protocol error carries the first bytes")
v, err = sync(function(cb)
  hc.cli({ "ls" }, nil, cb)
end)
F.eq("protocol", err and err.kind, "cli protocol kind")
hc.bin = bin

-- ── denied verbs ──
F.reset()
for _, case in ipairs({
  function(cb)
    hc.kill("t1", nil, cb)
  end,
  function(cb)
    hc.rm("t1", nil, cb)
  end,
  function(cb)
    hc.call("server.stop", nil, nil, cb)
  end,
  function(cb)
    hc.call("server.restart", nil, nil, cb)
  end,
  function(cb)
    hc.call("machine.rm", { terminal = "m" }, nil, cb)
  end,
  function(cb)
    hc.cli({ "kill", "t1" }, nil, cb)
  end,
  function(cb)
    hc.cli({ "rm", "t1" }, nil, cb)
  end,
  function(cb)
    hc.cli({ "update" }, nil, cb)
  end,
  function(cb)
    hc.cli({ "server", "stop" }, nil, cb)
  end,
  function(cb)
    hc.cli({ "server", "restart" }, nil, cb)
  end,
  function(cb)
    hc.cli({ "machine", "rm", "m" }, nil, cb)
  end,
}) do
  v, err, n = sync(case)
  F.eq("denied", err and err.kind, "denied without a token")
  F.eq(1, n, "one callback when denied")
end
F.eq(0, #F.calls(), "denied verbs spawn nothing")
local _, serr = hc.wait_sync("terminal.kill", { terminal = "t1" }, 1000)
F.eq("denied", serr and serr.kind, "wait_sync honours the denylist")
F.eq(0, #F.calls(), "denied wait_sync spawns nothing")

-- wait_sync
local res, werr = hc.wait_sync("server.status", nil, 3000)
F.eq(nil, werr, "wait_sync ok")
F.eq("0.1.22", res and res.version, "wait_sync result")

F.eq("x failed: boom (try y)", hc.describe("x failed", { kind = "exit", message = "boom", hint = "try y" }), "describe")

F.done("adapter")
