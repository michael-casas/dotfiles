-- Write every global mapping (mode, normalised key, desc) and every user
-- command name of the running config. Used by dump-maps.sh. The key is
-- normalised the way keycheck.normalize does it: keytrans of the raw lhs.
return function(maps_path, cmds_path)
  local lines = {}
  for _, mode in ipairs({ "n", "x", "s", "o", "i", "c", "t" }) do
    for _, m in ipairs(vim.api.nvim_get_keymap(mode)) do
      local key = vim.fn.keytrans(m.lhsraw or vim.keycode(m.lhs))
      if not key:match("^<Plug>") then
        local desc = (m.desc or m.rhs or ""):gsub("[\t\n]", " ")
        lines[#lines + 1] = ("%s\t%s\t%s"):format(mode, key, desc)
      end
    end
  end
  vim.fn.writefile(lines, maps_path)
  vim.fn.writefile(vim.tbl_keys(vim.api.nvim_get_commands({})), cmds_path)
end
