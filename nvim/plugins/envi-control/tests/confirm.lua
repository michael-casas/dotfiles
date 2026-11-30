-- Confirm: "No" spawns no denied verb; ! skips only where allowed; a denied
-- verb without a token returns `denied` and spawns nothing; tokens are one
-- shot and bound to verb and target; no path to stop, restart or update core.
local F = dofile(vim.fn.getcwd() .. "/tests/support/fixture.lua")
local confirm = require("envi-control.confirm")
local hc = require("envi-control.hc")
local envi = require("envi-control")
envi.setup({ keys = false })

local function count(word)
  local n = 0
  for _, r in ipairs(F.rpc()) do
    if r.method == word then
      n = n + 1
    end
  end
  return n
end

-- Prime the built-in viewer's cache with one live terminal.
require("envi-control.viewer")._cache.t5 =
  { address = "t5", state = "live", labels = { ["herdr.nvim.title"] = "build" } }

-- "No": nothing denied runs.
local asked = F.answer(false)
vim.cmd("KillTerminal t5")
vim.wait(300, function()
  return false
end)
F.eq(1, #asked, "asked once")
F.eq("Kill build (t5)? [y/N]", asked[1], "kill prompt wording")
F.eq(0, count("terminal.kill"), "No: no terminal.kill")
F.eq(0, count("terminal.rm"), "No: no terminal.rm")

-- "Yes": kill then rm, once each.
asked = F.answer(true)
vim.cmd("KillTerminal t5")
F.wait_for(function()
  return count("terminal.rm") == 1 and require("envi-control.viewer")._cache.t5 == nil
end, 3000, "kill and rm")
F.eq(1, count("terminal.kill"), "Yes: one terminal.kill")
F.eq("t5", F.rpc("terminal.kill")[1].params.terminal, "kill target")
F.eq(nil, require("envi-control.viewer")._cache.t5, "record forgotten after rm")

-- ! skips the question for one target.
F.reset()
asked = F.answer()
vim.cmd("KillTerminal! t6")
F.wait_for(function()
  return count("terminal.rm") == 1
end, 3000, "bang kill")
F.eq(0, #asked, "! skips the question")

-- Several targets always ask, ! or not.
asked = F.answer(false)
local tok = confirm.ask("kill", { { addr = "t1", title = "a" }, { addr = "t2", title = "b" } }, { bang = true })
F.eq(nil, tok, "several: ! does not skip, No refuses")
F.ok(asked[1] and asked[1]:find("Kill 2 terminals?", 1, true), "several: count in the question")
F.ok(asked[1] and asked[1]:find("a (t1)", 1, true), "several: titles listed")

-- Tokens: bound to verb and target, one shot.
F.answer(true)
tok = confirm.ask("kill", { { addr = "t1" } })
F.ok(tok ~= nil, "token issued on yes")
F.eq(false, confirm.consume(tok, "terminal.kill", "t2"), "token is bound to its target")
F.eq(false, confirm.consume(tok, "server.stop", "t1"), "token never covers server.stop")
F.eq(true, confirm.consume(tok, "terminal.kill", "t1"), "token spends once")
F.eq(false, confirm.consume(tok, "terminal.kill", "t1"), "and only once")
F.eq(false, confirm.consume({}, "terminal.rm", "t1"), "a forged token is refused")

-- Denied without a token: kind denied, nothing spawned.
F.reset()
local done, err = false, nil
hc.kill("t1", nil, function(_, e)
  done, err = true, e
end)
F.wait_for(function()
  return done
end)
F.eq("denied", err and err.kind, "kill without token is denied")
F.eq(0, #F.calls(), "denied: no spawn")

-- No path to stop, restart or update core.
F.eq(nil, confirm.ACTIONS.stop, "no stop action")
F.eq(nil, confirm.ACTIONS.restart, "no restart action")
F.eq(nil, confirm.ACTIONS.update, "no update action")
F.eq(nil, confirm.ask("server.stop", { { addr = "core" } }), "ask refuses unknown actions")
for _, a in pairs(confirm.ACTIONS) do
  for _, verb in ipairs(a.verbs) do
    F.ok(not confirm.NEVER[verb], "no action issues " .. verb)
  end
end
for _, verb in ipairs({ "server.stop", "server.restart", "update", "machine.rm" }) do
  done = false
  hc.call(verb, nil, { token = tok }, function(_, e)
    done, err = true, e
  end)
  F.wait_for(function()
    return done
  end)
  F.eq("denied", err and err.kind, verb .. " is always denied")
end
F.eq(0, #F.calls(), "core verbs spawn nothing")

F.done("confirm")
