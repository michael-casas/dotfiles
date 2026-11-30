-- envi-control.law.terminal: tier 1, every PTY is an hc terminal (DESIGN §2.3).
--
--   door A  vim.fn.jobstart{term=true} and vim.fn.termopen are wrapped: the
--           program starts in herdr-core and the caller's buffer becomes its
--           viewer. Snacks, LazyVim's <C-/> and <leader>ft go through here.
--   door B  a typed :te[rminal] … is rewritten to :OpenTerminal … on Enter.
--   backstop TermOpen flags any terminal that is neither a viewer nor
--           explicitly plain; in enforce mode it is stopped (never re-run).
--
-- Doors A and B are installed in enforce mode only; warn mode keeps only the
-- backstop (and only reports). off installs nothing.
local hc = require("envi-control.hc")

local M = {}

M.orig = { jobstart = nil, termopen = nil } ---@type {jobstart?:function, termopen?:function}
M.viewer = nil ---@type envi.Viewer?
M.law = nil ---@type table?

local group = vim.api.nvim_create_augroup("envi-control.law", { clear = true })
local warned = {} ---@type table<string, boolean>

--- argv for herdr-core from a jobstart/termopen `cmd`.
---@param cmd string|string[]|nil
---@return string[]
function M.argv_of(cmd)
  if type(cmd) == "table" then
    return vim.list_slice(cmd)
  end
  if type(cmd) ~= "string" or vim.trim(cmd) == "" then
    return {} -- the machine's shell
  end
  return { vim.o.shell, vim.o.shellcmdflag, cmd }
end

local function size_for(buf)
  local win = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_get_buf(win) ~= buf then
    local w = vim.fn.bufwinid(buf)
    win = w > 0 and w or win
  end
  return {
    cols = math.max(vim.api.nvim_win_get_width(win), 1),
    rows = math.max(vim.api.nvim_win_get_height(win), 1),
  }
end

local function refuse(err)
  vim.notify(
    hc.describe("terminal not started", err) .. "; or :PlainTerminal for a terminal that is not kept",
    vim.log.levels.ERROR,
    { title = "herdr-core" }
  )
end

--- Door A: start `cmd` in herdr-core and make the current buffer its viewer.
---@return integer job id, 0 on failure (as jobstart)
local function reroute(cmd, opts)
  local buf = vim.api.nvim_get_current_buf()
  local blocked = hc.blocked()
  if blocked then
    refuse(blocked)
    return 0
  end
  local spec = {
    argv = M.argv_of(cmd),
    cwd = (opts.cwd and opts.cwd ~= "") and vim.fn.fnamemodify(opts.cwd, ":p") or vim.fn.getcwd(),
    env = opts.env,
    size = size_for(buf),
    labels = { ["herdr.nvim.via"] = "law" },
  }
  local addr, err = M.viewer.run(spec)
  if not addr then
    if type(err) ~= "table" then
      err = { kind = "exit", message = tostring(err or "terminal.run failed") }
    end
    refuse(err)
    return 0
  end
  local job = M.viewer.adopt(buf, addr, { on_exit = opts.on_exit })
  return job or 0
end

local function wrap(name)
  local orig = M.orig[name]
  return function(...)
    local cmd, opts = ...
    local is_term = name == "termopen" or (type(opts) == "table" and opts.term == true)
    if not is_term or M.law.mode ~= "enforce" then
      return orig(...)
    end
    local buf = vim.api.nvim_get_current_buf()
    if vim.b[buf].hcmux_addr then
      return orig(...) -- an hc viewer: hcmux's own, or ours being adopted
    end
    local reason = M.law.plain_reason()
    if reason then
      vim.b[buf].envi_plain = reason
      return orig(...)
    end
    local ok, job = pcall(reroute, cmd, type(opts) == "table" and opts or {})
    if not ok then
      refuse({ kind = "spawn", message = tostring(job) })
      return 0
    end
    return job
  end
end

-- ── door B: the typed :terminal ──────────────────────────────────────────

--- What Enter types for command line `line` (":" type). nil = leave it alone.
---@param line string
---@return string?
function M.rewrite(line)
  local word, rest = line:match("^%s*(%a+)%s*(.*)$")
  if word and #word >= 2 and ("terminal"):sub(1, #word) == word then
    rest = rest:gsub("^%+%+%S+%s*", "") -- ++curwin, ++close, …: our terminal is never plain
    return "OpenTerminal" .. (rest ~= "" and (" " .. rest) or "")
  end
end

local function cmap_cr()
  if vim.fn.getcmdtype() == ":" then
    local new = M.rewrite(vim.fn.getcmdline())
    if new then
      return "<C-u>" .. new:gsub("<", "<lt>") .. "<CR>"
    end
  end
  return "<C-]><CR>" -- <C-]> still expands abbreviations (:detach, :qd, :reload)
end

-- ── backstop: TermOpen ───────────────────────────────────────────────────

local function stop(buf, chan, why)
  pcall(vim.fn.jobstop, chan)
  vim.schedule(function()
    if not vim.api.nvim_buf_is_valid(buf) then
      return
    end
    local note = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(note, 0, -1, false, why)
    vim.bo[note].modifiable = false
    vim.bo[note].bufhidden = "wipe"
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
      pcall(vim.api.nvim_win_set_buf, win, note)
    end
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
  end)
end

local function on_termopen(ev)
  local buf = ev.buf
  if vim.b[buf].hcmux_addr or vim.b[buf].envi_plain then
    return
  end
  local reason = M.law.plain_reason()
  if reason then
    vim.b[buf].envi_plain = reason
    return
  end
  local chan = vim.bo[buf].channel
  local info = chan and chan > 0 and vim.api.nvim_get_chan_info(chan) or {}
  local argv = info.argv or {}
  local v = M.law.record({
    argv = argv,
    name = vim.api.nvim_buf_get_name(buf),
    traceback = debug.traceback("", 2),
  })
  local key = table.concat(argv, " ")
  local mode = M.law.mode
  if not warned[key] then
    warned[key] = true
    vim.notify(
      ("plain terminal %s: %s"):format(mode == "enforce" and "stopped" or "found", key ~= "" and key or "?"),
      vim.log.levels.WARN,
      { title = "envi law" }
    )
  end
  if mode == "enforce" then
    stop(buf, chan, {
      "",
      "  This terminal was stopped: inside envi every terminal runs in herdr-core.",
      "  It was started as a plain Neovim terminal: " .. (key ~= "" and key or "?"),
      "",
      "  Use :OpenTerminal or :SplitTerminal instead; they keep the program running",
      "  in herdr-core. :PlainTerminal opens a terminal that is not kept, on purpose.",
    })
  end
  return v
end

-- ── install ──────────────────────────────────────────────────────────────

---@param viewer envi.Viewer
---@param law table envi-control.law
function M.install(viewer, law)
  M.uninstall()
  M.viewer, M.law = viewer, law
  if law.mode == "off" then
    return
  end
  vim.api.nvim_create_autocmd("TermOpen", { group = group, callback = on_termopen, desc = "law: terminal backstop" })
  if law.mode ~= "enforce" then
    return
  end
  M.orig.jobstart, M.orig.termopen = vim.fn.jobstart, vim.fn.termopen
  vim.fn.jobstart = wrap("jobstart")
  vim.fn.termopen = wrap("termopen")
  vim.keymap.set("c", "<CR>", cmap_cr, { expr = true, desc = "law: :terminal opens an hc terminal" })
end

function M.uninstall()
  vim.api.nvim_clear_autocmds({ group = group })
  if M.orig.jobstart then
    vim.fn.jobstart, vim.fn.termopen = M.orig.jobstart, M.orig.termopen
    M.orig.jobstart, M.orig.termopen = nil, nil
    pcall(vim.keymap.del, "c", "<CR>")
  end
end

--- The original jobstart, for the escape hatch.
function M.raw_jobstart(...)
  return (M.orig.jobstart or vim.fn.jobstart)(...)
end

return M
