-- envi-control.hc: THE adapter over `hc` (herdr-core). Nothing else in this
-- lib spawns `hc`.
--
-- Rules (DESIGN §1.4):
--   * async only: every callback is delivered once, through vim.schedule.
--     wait_sync is the one blocking call, for callers that must answer at once
--     (VimLeavePre, and the law's door A, which must return a job id).
--   * errors are structured (envi.hc.Err), never notified here.
--   * environment values travel only in terminal.run's `env` parameter.
--   * denied verbs need a one-shot token from envi-control.confirm. The core
--     verbs (stop, restart, update) have no token path at all.
--   * this adapter never starts, stops, restarts or updates core.

---@class envi.hc.Err
---@field kind "missing"|"spawn"|"timeout"|"exit"|"refused"|"protocol"|"down"|"denied"
---@field message string
---@field hint? string
---@field core_kind? string

---@alias envi.hc.Cb fun(value: any, err: envi.hc.Err|nil)

local M = {}

M.bin = "hc"
M.timeouts = { read = 5000, run = 30000, kill = 15000 }
M.breaker_ms = 3000
---@type "ok"|"missing"|"down"|"unknown"
M.state = "unknown"

local DOWN_HINT = "run :CheckCore; start it from a shell with: hc server start"
local JSON_OPTS = { luanil = { object = true, array = true } }

-- Verbs that run only with a token from confirm.ask. RPC methods, and the CLI
-- words they correspond to.
M.DENIED = {
  ["terminal.kill"] = true,
  ["terminal.rm"] = true,
  ["server.stop"] = true,
  ["server.restart"] = true,
  ["machine.rm"] = true,
  ["update"] = true,
}

--- The denied verb a CLI argv names, if any.
---@param args string[]
---@return string?
function M.cli_verb(args)
  local a, b = args[1], args[2]
  if a == "kill" then
    return "terminal.kill"
  elseif a == "rm" then
    return "terminal.rm"
  elseif a == "update" then
    return "update"
  elseif a == "server" and (b == "stop" or b == "restart") then
    return "server." .. b
  elseif a == "machine" and b == "rm" then
    return "machine.rm"
  end
end

-- ── circuit breaker ──────────────────────────────────────────────────────

local open_until = 0 ---@type number
local open_err ---@type envi.hc.Err?

local function now()
  return vim.uv.now()
end

local function trip(err)
  open_until = now() + M.breaker_ms
  open_err = err
end

--- Close the breaker (an event snapshot arrived, so core is reachable).
function M.reset()
  open_until, open_err = 0, nil
  if M.state ~= "missing" then
    M.state = "unknown"
  end
end

--- The error every call returns right now without spawning, if any.
---@return envi.hc.Err?
function M.blocked()
  if vim.fn.executable(M.bin) ~= 1 then
    M.state = "missing"
    return { kind = "missing", message = "`hc` (herdr-core) is not on PATH", hint = DOWN_HINT }
  end
  if open_err and now() < open_until then
    return open_err
  end
end

local function settle(err)
  if not err then
    M.state = "ok"
  elseif err.kind == "missing" then
    M.state = "missing"
    trip(err)
  elseif err.kind == "down" or err.kind == "timeout" then
    M.state = "down"
    trip(err)
  end
end

-- ── result parsing ───────────────────────────────────────────────────────

local function head(s)
  return vim.trim(s or ""):sub(1, 200)
end

local function decode(s)
  local ok, v = pcall(vim.json.decode, s, JSON_OPTS)
  if ok then
    return v
  end
end

-- `hc --json` failures print {"error":{"message","hint"}}.
local function exit_err(res, transport)
  local text = vim.trim((res.stderr and res.stderr ~= "" and res.stderr) or res.stdout or "")
  local j = decode(text)
  local e = type(j) == "table" and type(j.error) == "table" and j.error or nil
  local message = e and e.message or (text ~= "" and head(text) or ("hc exited " .. tostring(res.code)))
  local down = transport
    or message:lower():find("not running", 1, true)
    or message:lower():find("connect", 1, true)
    or message:lower():find("socket", 1, true)
  ---@type envi.hc.Err
  local err = { kind = down and "down" or "exit", message = message, hint = e and e.hint or nil }
  if e and type(e.data) == "table" then
    err.core_kind = e.data.kind
  end
  if err.kind == "down" then
    err.hint = err.hint and (err.hint .. "; " .. DOWN_HINT) or DOWN_HINT
  end
  return err
end

local function timeout_err(what)
  return { kind = "timeout", message = what .. " timed out", hint = DOWN_HINT }
end

--- Parse `hc connect` output for request id 1.
local function rpc_result(res, method)
  if res.signal == 15 or res.signal == 9 or res.code == 124 then
    return nil, timeout_err(method)
  end
  if res.code ~= 0 then
    return nil, exit_err(res, true)
  end
  for line in vim.gsplit(res.stdout or "", "\n", { trimempty = true }) do
    local msg = decode(line)
    if type(msg) == "table" and msg.id == 1 then
      if msg.error then
        local e = msg.error
        local data = type(e.data) == "table" and e.data or {}
        return nil,
          {
            kind = "refused",
            message = tostring(e.message or "refused"),
            hint = data.hint,
            core_kind = data.kind,
          }
      end
      return msg.result
    end
  end
  return nil,
    { kind = "protocol", message = "no reply from hc connect: " .. head(res.stderr ~= "" and res.stderr or res.stdout) }
end

local function cli_result(res, args)
  if res.signal == 15 or res.signal == 9 or res.code == 124 then
    return nil, timeout_err("hc " .. args[1])
  end
  if res.code ~= 0 then
    return nil, exit_err(res, false)
  end
  local out = vim.trim(res.stdout or "")
  if out == "" then
    return true
  end
  local v = decode(out)
  if v == nil then
    return nil, { kind = "protocol", message = "bad JSON from hc " .. args[1] .. ": " .. head(out) }
  end
  return v
end

-- ── spawning ─────────────────────────────────────────────────────────────

local function request(method, params)
  return vim.json.encode({
    jsonrpc = "2.0",
    id = 1,
    method = method,
    params = (params and next(params)) and params or vim.empty_dict(),
  }) .. "\n"
end

local function deliver(cb, value, err)
  vim.schedule(function()
    if cb then
      cb(value, err)
    end
  end)
end

local function check_token(verb, target, opts)
  if not verb or not M.DENIED[verb] then
    return nil
  end
  local confirm = require("envi-control.confirm")
  if confirm.consume(opts and opts.token, verb, target) then
    return nil
  end
  return {
    kind = "denied",
    message = verb .. " needs a confirmation",
    hint = "use a confirming command, such as :KillTerminal",
  }
end

--- Spawn `cmd`; parse(res) -> value, err. Exactly one cb.
local function spawn(cmd, sopts, parse, cb)
  local blocked = M.blocked()
  if blocked then
    return deliver(cb, nil, blocked)
  end
  local ok, err = pcall(vim.system, cmd, sopts, function(res)
    local value, e = parse(res)
    vim.schedule(function()
      settle(e)
      if cb then
        cb(value, e)
      end
    end)
  end)
  if not ok then
    local e = { kind = "spawn", message = tostring(err) }
    deliver(cb, nil, e)
  end
end

--- One JSON-RPC request through `hc connect`.
---@param method string
---@param params? table
---@param opts? {timeout?:integer, token?:table}
---@param cb? envi.hc.Cb
function M.call(method, params, opts, cb)
  opts = opts or {}
  local denied = check_token(method, params and params.terminal, opts)
  if denied then
    return deliver(cb, nil, denied)
  end
  spawn({ M.bin, "connect" }, {
    text = true,
    stdin = request(method, params),
    timeout = opts.timeout or M.timeouts.read,
  }, function(res)
    return rpc_result(res, method)
  end, cb)
end

--- `hc <args[1]> --json <rest>`.
---@param args string[]
---@param opts? {timeout?:integer, token?:table}
---@param cb? envi.hc.Cb
function M.cli(args, opts, cb)
  opts = opts or {}
  local verb = M.cli_verb(args)
  local denied = check_token(verb, args[2], opts)
  if denied then
    return deliver(cb, nil, denied)
  end
  local cmd = { M.bin, args[1], "--json" }
  vim.list_extend(cmd, args, 2)
  spawn(cmd, { text = true, timeout = opts.timeout or M.timeouts.read }, function(res)
    return cli_result(res, args)
  end, cb)
end

--- Blocking RPC. Returns value, err. Use only where an answer is needed before
--- returning (VimLeavePre; the law's door A).
---@param method string
---@param params? table
---@param ms? integer
---@param opts? {token?:table}
---@return any, envi.hc.Err?
function M.wait_sync(method, params, ms, opts)
  local denied = check_token(method, params and params.terminal, opts)
  if denied then
    return nil, denied
  end
  local blocked = M.blocked()
  if blocked then
    return nil, blocked
  end
  local ok, res = pcall(function()
    return vim
      .system({ M.bin, "connect" }, { text = true, stdin = request(method, params) })
      :wait(ms or M.timeouts.read)
  end)
  local value, err
  if not ok then
    err = { kind = "spawn", message = tostring(res) }
  else
    value, err = rpc_result(res, method)
  end
  settle(err)
  return value, err
end

-- ── verbs ────────────────────────────────────────────────────────────────

--- server.status -> { state = "ok"|"missing"|"down", version, pid, live }
---@param cb fun(status: {state:string, version?:string, pid?:integer, live?:integer}, err: envi.hc.Err|nil)
function M.status(cb)
  M.call("server.status", nil, { timeout = M.timeouts.read }, function(res, err)
    if err then
      local state = err.kind == "missing" and "missing" or "down"
      return cb({ state = state }, err)
    end
    res = type(res) == "table" and res or {}
    cb({ state = "ok", version = res.version, pid = res.pid, live = res.live }, nil)
  end)
end

--- terminal.run params from a spec. `env` stays a parameter, never argv.
---@param spec {argv?:string[], cwd?:string, env?:table<string,string>, name?:string, labels?:table<string,string>, size?:{cols:integer, rows:integer}, display?:table, rm?:boolean}
function M.run_params(spec)
  return {
    argv = spec.argv or {},
    cwd = spec.cwd,
    env = (spec.env and next(spec.env)) and spec.env or nil,
    name = spec.name,
    labels = spec.labels,
    size = spec.size,
    display = spec.display,
    rm = spec.rm,
    no_notify = true,
  }
end

--- Start a program in a new core terminal. RPC only: `hc run` has no --env,
--- so there is no CLI fallback.
---@param cb envi.hc.Cb value = RunResult ({ address = "t7", … })
function M.run(spec, cb)
  M.call("terminal.run", M.run_params(spec), { timeout = M.timeouts.run }, cb)
end

function M.list(filter, cb)
  M.call("terminal.list", filter or {}, nil, cb)
end

function M.get(t, cb)
  M.call("terminal.get", { terminal = t }, nil, cb)
end

function M.read(t, lines, cb)
  M.call("terminal.read", { terminal = t, lines = lines }, nil, cb)
end

function M.label(t, kv, cb)
  M.call("terminal.label", { terminal = t, labels = kv }, nil, cb)
end

function M.send(t, text, cb)
  M.call("terminal.send", { terminal = t, text = text }, nil, cb)
end

function M.interrupt(t, cb)
  M.call("terminal.interrupt", { terminal = t }, nil, cb)
end

--- Denied: needs confirm.ask's token.
function M.kill(t, token, cb)
  M.call("terminal.kill", { terminal = t }, { token = token, timeout = M.timeouts.kill }, cb)
end

--- Denied: needs confirm.ask's token.
function M.rm(t, token, cb)
  M.call("terminal.rm", { terminal = t }, { token = token, timeout = M.timeouts.kill }, cb)
end

--- "<what failed>: <message> (<hint>)", for the command layer's one notice.
---@param what string
---@param err envi.hc.Err
function M.describe(what, err)
  local s = ("%s: %s"):format(what, err.message)
  if err.hint and err.hint ~= "" then
    s = s .. " (" .. err.hint .. ")"
  end
  return s
end

M.DOWN_HINT = DOWN_HINT

return M
