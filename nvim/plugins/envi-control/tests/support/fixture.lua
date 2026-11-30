-- Shared setup for envi-control's suites: the stub `hc` first on PATH, a fresh
-- HC_STUB_DIR, throwaway XDG folders, and small assertion helpers.
-- Aborts unless `hc` resolves to the stub, so no suite can reach a real core.
local F = {}

local here = debug.getinfo(1, "S").source:sub(2)
F.support = vim.fs.dirname(vim.fn.fnamemodify(here, ":p"))
F.root = vim.fs.dirname(vim.fs.dirname(F.support)) -- nvim/plugins/envi-control
F.stub_bin = F.support .. "/bin"

vim.opt.rtp:prepend(F.root)
vim.env.PATH = F.stub_bin .. ":" .. vim.env.PATH
vim.env.HC_TERMINAL_ID = nil
vim.env.ENVI_LAW = nil
vim.env.HC_STUB_FAIL = nil
vim.env.HC_STUB_FAIL_METHOD = nil
F.dir = vim.fn.tempname() .. "-hc-stub"
vim.fn.mkdir(F.dir .. "/replies", "p")
vim.env.HC_STUB_DIR = F.dir
for _, k in ipairs({ "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME" }) do
  if not vim.env[k] or vim.env[k] == "" then
    vim.env[k] = vim.fn.tempname() .. "-" .. k:lower()
  end
end

local exe = vim.fn.exepath("hc")
if exe ~= F.stub_bin .. "/hc" then
  error("fixture: `hc` resolves to " .. exe .. ", not the stub; refusing to run", 0)
end

local function jsonl(name)
  local p = F.dir .. "/" .. name
  if vim.fn.filereadable(p) == 0 then
    return {}
  end
  return vim.tbl_map(function(l)
    return vim.json.decode(l)
  end, vim.fn.readfile(p))
end

--- Every stub invocation: { argv = {…} }.
function F.calls()
  return jsonl("calls.jsonl")
end

--- Every JSON-RPC request the stub received.
function F.rpc(method)
  local all = jsonl("rpc.jsonl")
  if not method then
    return all
  end
  return vim.tbl_filter(function(r)
    return r.method == method
  end, all)
end

--- Forget the logs (keeps replies).
function F.reset()
  for _, n in ipairs({ "calls.jsonl", "rpc.jsonl", "counter" }) do
    os.remove(F.dir .. "/" .. n)
  end
end

--- Canned reply for an RPC method or CLI word.
function F.reply(name, value)
  vim.fn.writefile({ vim.json.encode(value) }, F.dir .. "/replies/" .. name .. ".json")
end

function F.wait_for(fn, ms, what)
  if not vim.wait(ms or 3000, fn, 10) then
    error("timed out waiting for " .. (what or "condition"), 2)
  end
end

--- Answer the next confirm prompts: each call pops one reply (true = yes).
function F.answer(...)
  local replies = { ... }
  local asked = {}
  require("envi-control.confirm").prompt = function(msg)
    asked[#asked + 1] = msg
    return table.remove(replies, 1) == true
  end
  return asked
end

--- Capture vim.notify.
function F.notices()
  local got = {}
  vim.notify = function(msg, level, o)
    got[#got + 1] = { msg = msg, level = level, title = o and o.title }
  end
  return got
end

local failures = {}
local count = 0
function F.ok(cond, what)
  count = count + 1
  if not cond then
    failures[#failures + 1] = what or "assertion"
  end
end

function F.eq(want, got, what)
  count = count + 1
  if not vim.deep_equal(want, got) then
    failures[#failures + 1] = ("%s: want %s, got %s"):format(what or "eq", vim.inspect(want), vim.inspect(got))
  end
end

--- Finish a suite: raise with every failure, else print the count.
function F.done(name)
  if #failures > 0 then
    error(name .. ": " .. #failures .. " of " .. count .. " checks failed:\n  " .. table.concat(failures, "\n  "), 0)
  end
  io.stdout:write(("PASS %s (%d checks)\n"):format(name, count))
end

--- Every channel with a PTY: { chan, buf, argv }.
function F.pty_channels()
  local ret = {}
  for _, c in ipairs(vim.api.nvim_list_chans()) do
    if c.pty and c.pty ~= "" then
      ret[#ret + 1] = { chan = c.id, buf = c.buffer, argv = c.argv or {} }
    end
  end
  return ret
end

--- True when argv is an hc viewer: … hc attach … <addr>.
function F.is_viewer(argv)
  for i = 1, #argv - 1 do
    if vim.fs.basename(argv[i]) == "hc" and argv[i + 1] == "attach" then
      return true
    end
  end
  return false
end

return F
