#!/usr/bin/env bash
# The law under the REAL envi config (this checkout's nvim/), stub `hc`,
# throwaway state, no network, HCMUX_NO_SESSION=1. Fails if any plain Neovim
# job terminal appears.
#   nvim/plugins/envi-control/tests/e2e/run-config.sh
# shellcheck source=nvim/plugins/envi-control/scripts/real-config.sh
. "$(dirname "$0")/../../scripts/real-config.sh"
log="$sandbox/e2e.log"
if real_nvim --headless -i NONE -n \
  -c "lua vim.wait(1000, function() return false end)" \
  -c "lua local ok, e = pcall(dofile, '$lib/tests/e2e/law-config.lua') if not ok then io.stderr:write(tostring(e) .. '\n') vim.cmd('cquit 1') end" \
  -c "lua vim.wait(50, function() return false end) local m = vim.api.nvim_exec2('messages', { output = true }).output if m:find('Error executing', 1, true) then io.stderr:write('error in a scheduled callback:\n' .. m .. '\n') vim.cmd('cquit 1') end" \
  -c 'qa!' >"$log" 2>&1; then
  echo "ok   e2e law-config ($(grep -o 'PASS.*' "$log" | tail -n 1))"
else
  echo "FAIL e2e law-config"
  sed 's/^/     /' "$log" | tail -30
  exit 1
fi
