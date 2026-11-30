-- envi-control (nvim/plugins/envi-control): the control plane on herdr-core.
-- Commands (:OpenTerminal, :SplitTerminal, …), the <leader>t keys, and the
-- terminal law: every terminal runs in herdr-core. Docs: its README.md.
--
-- The lib never requires hcmux: this spec hands it hcmux's viewer functions
-- as a port. ENVI_CONTROL=0 leaves the lib out (scripts/dump-maps.sh uses it).

local function port()
  local term, core = require("hcmux.term"), require("hcmux.core")
  return {
    open = term.open,
    attach = term.attach,
    adopt = term.adopt,
    detach = term.detach,
    rename = term.rename,
    addr_of = term.addr_of,
    buf_of = term.buf_of,
    bufs = term.bufs,
    title = core.title,
    status = core.status,
    --- The law's door A: start the program before jobstart returns (blocking,
    --- as term.open does), with the same labels term.open gives a terminal.
    run = function(spec)
      local labels = vim.tbl_extend(
        "force",
        { [core.LABEL .. ".cwd"] = vim.fn.getcwd() },
        term.config.labels and term.config.labels() or {},
        spec.labels or {}
      )
      return core.run(
        spec.argv,
        { cwd = spec.cwd, name = spec.name, labels = labels, size = spec.size, env = spec.env }
      )
    end,
    terms = function()
      return core.terms
    end,
    pick = function()
      require("hcmux.picker").pick()
    end,
    ready = function()
      return core.ready
    end,
  }
end

return {
  {
    dir = vim.fn.stdpath("config") .. "/plugins/envi-control",
    name = "envi-control",
    lazy = false,
    cond = vim.env.ENVI_CONTROL ~= "0",
    dependencies = { "hcmux" },
    opts = {},
    config = function(_, opts)
      opts.viewer = port()
      require("envi-control").setup(opts)
    end,
  },

  {
    "folke/which-key.nvim",
    optional = true,
    opts = { spec = { { "<leader>t", group = "terminals (herdr-core)", icon = " " } } },
  },

  {
    "nvim-lualine/lualine.nvim",
    optional = true,
    opts = function(_, opts)
      opts.sections = opts.sections or {}
      opts.sections.lualine_x = opts.sections.lualine_x or {}
      table.insert(opts.sections.lualine_x, 1, {
        function()
          return require("envi-control").statusline()
        end,
        cond = function()
          return package.loaded["envi-control"] ~= nil
        end,
        color = "DiagnosticWarn",
      })
    end,
  },
}
