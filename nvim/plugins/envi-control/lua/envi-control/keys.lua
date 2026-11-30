-- envi-control.keys: the control key table, as plain data (DESIGN §5.1).
-- No vim.keymap calls here: keymap.lua applies it, scripts/check-keys.lua
-- checks it. Slice 1 carries the rows below; later slices add the rest.
--
-- Row: { mode, lhs, cmd, desc, platform, group?, replaces?, alacritty? }
--   mode      "n", "t", "x" or a list of them
--   cmd       Ex command run as <Cmd>{cmd}<CR>; its first word is a registry name
--   platform  "all" (macOS, Linux, Windows) or "mac-extra" (needs the alacritty binding)
--   group     true: a which-key group label, no command
--   alacritty for mac-extra: the binding that makes Alacritty send <D-…> as CSI u
--             (ESC [ <codepoint> ; 9 u, modifier 9 = super)

local ESC = "\27"

local function csi_u(codepoint)
  return ESC .. "[" .. codepoint .. ";9u"
end

return {
  -- ── <leader>t: terminals ──
  { mode = "n", lhs = "<leader>t", group = true, desc = "terminals (herdr-core)", platform = "all" },
  { mode = "n", lhs = "<leader>tt", cmd = "OpenTerminal", desc = "Terminal here", platform = "all" },
  { mode = "n", lhs = "<leader>tl", cmd = "SplitTerminal right", desc = "Terminal right", platform = "all" },
  { mode = "n", lhs = "<leader>tj", cmd = "SplitTerminal below", desc = "Terminal below", platform = "all" },
  { mode = "n", lhs = "<leader>tp", cmd = "PickTerminal", desc = "Pick a terminal", platform = "all" },
  { mode = "n", lhs = "<leader>tr", cmd = "RenameTerminal", desc = "Rename terminal", platform = "all" },
  { mode = "n", lhs = "<leader>tx", cmd = "KillTerminal", desc = "Kill terminal (asks)", platform = "all" },

  -- ── optional macOS extras (Alacritty sends CSI u for these) ──
  {
    mode = { "n", "t" },
    lhs = "<D-CR>",
    cmd = "SplitTerminal right",
    desc = "Terminal right",
    platform = "mac-extra",
    alacritty = { key = "Enter", mods = "Command", chars = csi_u(13) },
  },
  {
    mode = { "n", "t" },
    lhs = "<D-d>",
    cmd = "SplitPane right",
    desc = "Split pane right",
    platform = "mac-extra",
    alacritty = { key = "D", mods = "Command", chars = csi_u(100) },
  },
  {
    mode = { "n", "t" },
    lhs = "<D-t>",
    cmd = "OpenTab",
    desc = "New tab",
    platform = "mac-extra",
    alacritty = { key = "T", mods = "Command", chars = csi_u(116), was = "CreateNewTab" },
  },
  {
    mode = { "n", "t" },
    lhs = "<D-w>",
    cmd = "ClosePane",
    desc = "Close pane",
    platform = "mac-extra",
    alacritty = { key = "W", mods = "Command", chars = csi_u(119), was = "Quit" },
  },
}
