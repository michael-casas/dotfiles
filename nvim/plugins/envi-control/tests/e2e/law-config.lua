-- The law under the real envi config: <C-/>, <leader>ft, <leader>fT, typed
-- :terminal, hcmux's <C-\>c and envi-control's <leader>tt all end up as hc
-- viewers. Asserts zero plain PTY channels and zero law violations.
-- Run by tests/e2e/run-config.sh (which sets up the sandbox and stub hc).
local stub = vim.env.HC_STUB_DIR
assert(stub and stub ~= "", "HC_STUB_DIR is not set; run through run-config.sh")
assert(vim.fn.exepath("hc"):find("/tests/support/bin/hc$"), "hc is not the stub: " .. vim.fn.exepath("hc"))

local failures, checks = {}, 0
local errors, wiping = {}, false -- ERROR notices; true while the test itself wipes terminals
local function ok(cond, what)
  checks = checks + 1
  if not cond then
    failures[#failures + 1] = what
  end
end

local function runs()
  local p = stub .. "/rpc.jsonl"
  if vim.fn.filereadable(p) == 0 then
    return {}
  end
  return vim.tbl_filter(function(r)
    return r.method == "terminal.run"
  end, vim.tbl_map(vim.json.decode, vim.fn.readfile(p)))
end

local function is_viewer(argv)
  for i = 1, #argv - 1 do
    if vim.fs.basename(argv[i]) == "hc" and argv[i + 1] == "attach" then
      return true
    end
  end
end

local function plain_ptys()
  local ret = {}
  for _, c in ipairs(vim.api.nvim_list_chans()) do
    if c.pty and c.pty ~= "" and not is_viewer(c.argv or {}) then
      local plain = c.buffer and vim.api.nvim_buf_is_valid(c.buffer) and vim.b[c.buffer].envi_plain
      if not plain then
        ret[#ret + 1] = table.concat(c.argv or {}, " ")
      end
    end
  end
  return ret
end

local function settle(ms)
  vim.wait(ms or 200, function()
    return false
  end)
end

--- Back to one normal-mode window. wipe = also end every viewer buffer, so
--- the next door cannot just re-show a toggle terminal.
local function reset_windows(wipe)
  wiping = wipe == true
  vim.api.nvim_feedkeys(vim.keycode("<C-\\><C-n><Esc>"), "nx", false)
  vim.cmd("stopinsert")
  settle(50)
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(win).relative ~= "" then
      pcall(vim.api.nvim_win_close, win, true)
    end
  end
  pcall(vim.cmd, "silent! tabonly!")
  pcall(vim.cmd, "silent! only!")
  vim.cmd("enew!")
  if wipe then
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
      if vim.b[b].hcmux_addr then
        vim.b[b].hcmux_closing = true
        pcall(vim.api.nvim_buf_delete, b, { force = true })
      end
    end
  end
  -- TermClose (and Snacks' notice) arrives once the killed job's exit is read.
  vim.wait(1000, function()
    return vim.iter(vim.api.nvim_list_chans()):all(function(c)
      return not (c.pty and c.pty ~= "" and c.buffer and not vim.api.nvim_buf_is_valid(c.buffer))
    end)
  end, 20)
  settle(300)
  wiping = false
  assert(vim.fn.mode() == "n", "reset_windows: not in normal mode: " .. vim.fn.mode())
end

-- Any ERROR notice (a viewer that could not attach, a refused start) fails.
-- Notices raised while the test itself wipes buffers are not counted (Snacks
-- reports a killed toggle terminal as "exited with code -1").
local notify = vim.notify
vim.notify = function(msg, level, o)
  if level == vim.log.levels.ERROR and not wiping then
    errors[#errors + 1] = tostring(msg)
  end
  return notify(msg, level, o)
end

-- LazyVim maps its keys on VeryLazy, which a headless start never fires.
vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy", modeline = false })
settle(500)

local envi = package.loaded["envi-control"]
ok(envi ~= nil, "envi-control is loaded by the real config")
local law = require("envi-control.law")
ok(law.mode == "enforce", "law mode is enforce (got " .. tostring(law.mode) .. ")")
ok(vim.fn.maparg("<leader>tt", "n") ~= "", "<leader>tt is mapped")
ok(vim.fn.maparg("<C-/>", "n") ~= "", "LazyVim <C-/> is mapped")
ok(vim.fn.maparg("<CR>", "c", false, true).desc == "law: :terminal opens an hc terminal", "door B is installed")
law.clear()

--- Drive one door, then check a new terminal.run and no plain PTY.
local function door(name, fn)
  reset_windows(true)
  local before = #runs()
  local okf, err = pcall(fn)
  ok(okf, name .. ": ran without error: " .. tostring(err))
  vim.wait(3000, function()
    return #runs() > before
  end, 20)
  settle(300)
  ok(#runs() == before + 1, ("%s: one terminal.run (got %d)"):format(name, #runs() - before))
  local plain = plain_ptys()
  ok(#plain == 0, name .. ": no plain PTY (" .. table.concat(plain, "; ") .. ")")
  ok(#law.violations() == 0, name .. ": no law violation")
end

local function map(lhs, mode)
  local m = vim.fn.maparg(lhs, mode or "n", false, true)
  assert(m.callback or m.rhs, "no mapping for " .. lhs)
  if m.callback then
    return m.callback()
  end
  vim.api.nvim_feedkeys(vim.keycode(lhs), "mx", false)
end

door("<C-/> (typed)", function()
  vim.api.nvim_feedkeys(vim.keycode("<C-/>"), "mx", false)
end)
local via = runs()[#runs()]
ok(via and via.params.labels["herdr.nvim.via"] == "law", "<C-/>: labelled via=law")
ok(via and via.params.labels["herdr.nvim"] == "1", "<C-/>: carries hcmux's own label")
-- Toggle: hide the float, press <C-/> again: the same viewer comes back, no new run.
local shown = vim.api.nvim_get_current_buf()
ok(vim.b[shown].hcmux_addr ~= nil, "<C-/>: the float shows an hc viewer")
reset_windows(false)
local before_toggle = #runs()
vim.api.nvim_feedkeys(vim.keycode("<C-/>"), "mx", false)
settle(300)
ok(#runs() == before_toggle, "<C-/> again: no second terminal.run")
ok(vim.api.nvim_get_current_buf() == shown, "<C-/> again: the same terminal returns")
door("<leader>ft", function()
  map("<leader>ft")
end)
door("<leader>fT", function()
  map("<leader>fT")
end)
door(":terminal (typed)", function()
  vim.api.nvim_feedkeys(":terminal\r", "tx", false)
end)
door(":te echo hi (typed)", function()
  vim.api.nvim_feedkeys(":te echo hi\r", "tx", false)
end)
local last = runs()[#runs()]
ok(last and vim.deep_equal(last.params.argv, { "echo", "hi" }), ":te echo hi: argv")
door("<C-\\>c (hcmux)", function()
  map("<C-\\>c")
end)
door("<leader>tt", function()
  map("<leader>tt")
end)
door("<leader>tl", function()
  map("<leader>tl")
end)

-- The backstop still catches a scripted :terminal under the real config.
reset_windows()
vim.cmd("terminal true")
settle(300)
ok(#law.violations() == 1, "scripted :terminal is reported")
ok(#plain_ptys() == 0, "scripted :terminal is stopped")
law.clear()
ok(#errors == 0, "no ERROR notices: " .. table.concat(errors, " | "))

if #failures > 0 then
  error(("law-config: %d of %d checks failed:\n  %s"):format(#failures, checks, table.concat(failures, "\n  ")), 0)
end
io.stdout:write(("PASS law-config (%d checks)\n"):format(checks))
