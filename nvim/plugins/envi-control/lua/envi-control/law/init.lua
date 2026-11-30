-- envi-control.law: every terminal runs in herdr-core (DESIGN §2).
--
-- Mode: "enforce" (default), "warn", or "off". ENVI_LAW in the environment,
-- then vim.g.envi_law, then setup's opts.law.mode decide it. With no `hc` on
-- PATH, enforce drops to warn (said once) so envi stays usable before
-- herdr-core is installed.
local M = {}

M.mode = "enforce" ---@type "enforce"|"warn"|"off"
M._violations = {} ---@type table[]
M._plain = {} ---@type string[] reasons of the active law.plain() calls

local MODES = { enforce = true, warn = true, off = true }

--- Resolve the mode from the environment, the global, then `want`.
---@param want? string
function M.resolve(want)
  for _, v in ipairs({ vim.env.ENVI_LAW, vim.g.envi_law, want }) do
    if type(v) == "string" and MODES[v] then
      return v
    end
  end
  return "enforce"
end

--- Record a violation: { argv, name, traceback, time }. Never logs env.
function M.record(v)
  v.time = v.time or os.time()
  table.insert(M._violations, v)
  vim.schedule(function()
    pcall(vim.cmd.redrawstatus)
  end)
  return v
end

function M.violations()
  return M._violations
end

function M.clear()
  M._violations = {}
end

--- Run fn with plain Neovim terminals allowed. reason is required.
---@param reason string
---@param fn fun(): any
function M.plain(reason, fn)
  assert(type(reason) == "string" and reason ~= "", "law.plain: a reason is required")
  table.insert(M._plain, reason)
  local ok, res = pcall(fn)
  table.remove(M._plain)
  if not ok then
    error(res, 0)
  end
  return res
end

--- The reason of the innermost active law.plain(), if any.
function M.plain_reason()
  return M._plain[#M._plain]
end

---@param viewer envi.Viewer
---@param opts? {mode?:string}
function M.setup(viewer, opts)
  opts = opts or {}
  local mode = M.resolve(opts.mode)
  if mode == "enforce" and vim.fn.executable(require("envi-control.hc").bin) ~= 1 then
    mode = "warn"
    vim.schedule(function()
      vim.notify(
        "the terminal law is in warn mode: `hc` (herdr-core) is not on PATH",
        vim.log.levels.WARN,
        { title = "envi-control" }
      )
    end)
  end
  M.mode = mode
  require("envi-control.law.terminal").install(viewer, M)
end

return M
