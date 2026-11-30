#!/usr/bin/env bash
# Run envi-control's headless suites against the stub `hc`; exit nonzero if any fails.
#   nvim/plugins/envi-control/tests/run-lua.sh               # every unit suite
#   nvim/plugins/envi-control/tests/run-lua.sh adapter keys  # named suites
# Same contract as nvim/tools/t3-thread/test/run-lua.sh: `+luafile x +qa` exits
# 0 even when x throws, so each suite runs under pcall and fails through
# :cquit; an `Error executing` left in :messages by a callback fails it too.
set -u
cd "$(dirname "$0")/.." || exit 2
sandbox="$(mktemp -d "${TMPDIR:-/tmp}/envi-control.XXXXXX")"
trap 'rm -rf -- "$sandbox"' EXIT
export XDG_CONFIG_HOME="$sandbox/config" XDG_DATA_HOME="$sandbox/data"
export XDG_STATE_HOME="$sandbox/state" XDG_CACHE_HOME="$sandbox/cache"
export NVIM_APPNAME=envi-control-test
unset HC_TERMINAL_ID ENVI_LAW HC_STUB_FAIL HC_STUB_FAIL_METHOD NVIM
if [ $# -gt 0 ]; then names=("$@"); else names=(adapter confirm commands keys law-terminal); fi
failed=0 passed=0
for n in "${names[@]}"; do
  f="tests/$n.lua"
  log="$sandbox/$n.log"
  if nvim --headless -u NONE -i NONE -n \
    -c "lua local ok, e = pcall(dofile, '$f') if not ok then io.stderr:write(tostring(e) .. '\n') vim.cmd('cquit 1') end" \
    -c "lua vim.wait(50, function() return false end) if vim.api.nvim_exec2('messages', { output = true }).output:find('Error executing', 1, true) then io.stderr:write('error in a scheduled callback\n' .. vim.api.nvim_exec2('messages', { output = true }).output .. '\n') vim.cmd('cquit 1') end" \
    -c 'qa!' >"$log" 2>&1; then
    echo "ok   $n ($(grep -o 'PASS.*' "$log" | tail -n 1))"
    passed=$((passed + 1))
  else
    echo "FAIL $n"
    sed 's/^/     /' "$log" | tail -25
    failed=1
  fi
done
echo "$passed of ${#names[@]} suites passed"
exit $failed
