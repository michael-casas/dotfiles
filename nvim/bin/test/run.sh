#!/usr/bin/env bash
# Sandboxed launcher, migration, Markdown editing and envi-control suites.
# envi-control's real-config e2e runs separately (it needs installed plugins):
#   nvim/plugins/envi-control/tests/e2e/run-config.sh
#   nvim/bin/test/run.sh
set -u
cd "$(dirname "$0")" || exit 2
failed=0
run_suite() {
  local suite="$1" out
  shift
  if out="$("$@" 2>&1)"; then
    echo "ok   $suite ($(tail -n 1 <<<"$out"))"
  else
    echo "FAIL $suite"
    grep -v '^PASS' <<<"$out" | sed 's/^/     /'
    failed=1
  fi
}

run_suite launcher ./launcher.sh
run_suite migrate ./migrate.sh
run_suite emmet-md ../../plugins/emmet-md/tests/run-lua.sh
run_suite envi-emmet ../../tools/emmet-md/test/run-lua.sh
run_suite envi-snippets ../../tools/snippets/test/run-lua.sh
run_suite envi-control ../../plugins/envi-control/tests/run-lua.sh
run_suite envi-control-keys nvim -l ../../plugins/envi-control/scripts/check-keys.lua
exit $failed
