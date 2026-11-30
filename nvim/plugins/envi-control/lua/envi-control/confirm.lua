-- envi-control.confirm: the denylist (DESIGN §3.4) and one-shot tokens.
--
-- A denied verb (terminal.kill, terminal.rm, …) runs only with a token that
-- ask() issued after the person said yes. A token is bound to its verbs and
-- targets and each verb is consumed on use. The core verbs (server.stop,
-- server.restart, update, machine.rm) have no ask() path at all: nothing in
-- this lib can stop, restart or update core.

local M = {}

-- Actions ask() knows. Slice 1 carries the kill row only.
M.ACTIONS = {
  kill = {
    verbs = { "terminal.kill", "terminal.rm" },
    bang_skips = true, -- for one target; several always ask
  },
}

-- Never issued, whatever the caller asks.
M.NEVER = { ["server.stop"] = true, ["server.restart"] = true, ["update"] = true, ["machine.rm"] = true }

local issued = setmetatable({}, { __mode = "k" }) -- token -> { verbs = {verb = {target = true}} }

--- Ask the person; true = yes. Default answer is No. Tests replace this.
---@param message string
---@return boolean
function M.prompt(message)
  return vim.fn.confirm(message, "&Yes\n&No", 2) == 1
end

---@class envi.confirm.Target
---@field addr string
---@field title? string

-- Slice 1 has only the kill action, so the wording is the kill row's.
local function message(targets)
  if #targets == 1 then
    local t = targets[1]
    return ("Kill %s (%s)? [y/N]"):format(t.title or t.addr, t.addr)
  end
  local titles = vim.tbl_map(function(t)
    return ("  %s (%s)"):format(t.title or t.addr, t.addr)
  end, targets)
  return ("Kill %d terminals? [y/N]\n%s"):format(#targets, table.concat(titles, "\n"))
end

--- Ask before a destructive action. Returns a token, or nil when the person
--- said no (or the action is unknown).
---@param action string a key of M.ACTIONS
---@param targets envi.confirm.Target[]
---@param o? {bang?:boolean}
---@return table?
function M.ask(action, targets, o)
  local spec = M.ACTIONS[action]
  if not spec or #targets == 0 then
    return nil
  end
  local skip = o and o.bang and spec.bang_skips and #targets == 1
  if not skip and not M.prompt(message(targets)) then
    return nil
  end
  local token = {}
  local verbs = {}
  for _, verb in ipairs(spec.verbs) do
    if not M.NEVER[verb] then
      verbs[verb] = {}
      for _, t in ipairs(targets) do
        verbs[verb][t.addr] = true
      end
    end
  end
  issued[token] = { verbs = verbs }
  return token
end

--- Spend `verb` on `target` from `token`. True once per verb and target.
---@param token? table
---@param verb string
---@param target? string
function M.consume(token, verb, target)
  if M.NEVER[verb] or type(token) ~= "table" then
    return false
  end
  local rec = issued[token]
  local targets = rec and rec.verbs[verb]
  if not (targets and target and targets[target]) then
    return false
  end
  targets[target] = nil
  return true
end

return M
