#!/usr/bin/env bash
# Validate the Alacritty config (DESIGN §6.6). Runs without Alacritty:
#   1 TOML syntax (taplo, no schema download; python tomllib as well)
#   2 shape: known sections and keys, enums, bindings, mods, actions, colours
#   3 the Cmd extras in os/macos.toml equal envi-control's keys.lua
#   4 theme drift against theme/theme.json's "nord" entry
#   5 sh -n on bin/envi-alacritty
# With Alacritty installed, also:
#   6 alacritty migrate --dry-run on each file
#   7 alacritty --config-file … -vv -e true, failing on a config error line
set -u
cd "$(dirname "$0")/.." || exit 2
failed=0
step() { echo "== $*"; }
fail() {
  echo "FAIL: $*"
  failed=1
}
files=(alacritty/alacritty.toml alacritty/os/macos.toml alacritty/os/linux.toml)

step "1 TOML syntax"
if command -v taplo >/dev/null 2>&1; then
  taplo lint --no-schema --no-auto-config --colors never "${files[@]}" || fail "taplo lint"
else
  echo "taplo not installed; python tomllib only"
fi
python3 -I -c 'import sys, tomllib
for f in sys.argv[1:]:
    tomllib.load(open(f, "rb"))
print("tomllib: %d files parse" % (len(sys.argv) - 1))' "${files[@]}" || fail "tomllib"

step "2-4 shape, Cmd extras, theme"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/alacritty-check.XXXXXX")"
trap 'rm -rf -- "$tmp"' EXIT
keys_json=""
if command -v nvim >/dev/null 2>&1; then
  nvim -l /dev/stdin "$PWD/nvim/plugins/envi-control/lua" >"$tmp/keys.json" <<'LUA' || fail "reading keys.lua"
package.path = arg[1] .. "/?.lua;" .. arg[1] .. "/?/init.lua;" .. package.path
local out = {}
for _, row in ipairs(require("envi-control.keys")) do
  if row.platform == "mac-extra" and row.alacritty then
    out[#out + 1] = { key = row.alacritty.key, mods = row.alacritty.mods, chars = row.alacritty.chars }
  end
end
io.stdout:write(vim.json.encode(out))
LUA
  keys_json="$tmp/keys.json"
else
  echo "nvim not installed; Cmd extras not compared with keys.lua"
fi
python3 -I alacritty/check.py "$PWD" $keys_json || fail "shape"

step "5 scripts"
sh -n alacritty/bin/envi-alacritty && echo "sh -n: bin/envi-alacritty ok" || fail "sh -n envi-alacritty"

if command -v alacritty >/dev/null 2>&1; then
  step "6 alacritty migrate --dry-run"
  for f in "${files[@]}"; do
    alacritty migrate --dry-run --config-file "$f" >/dev/null || fail "alacritty migrate $f"
  done
  step "7 alacritty -vv -e true"
  # A config error is logged and Alacritty carries on with defaults; the
  # exact wording is unverified, so match the usual "error"/"Unused" lines.
  out="$(alacritty --config-file alacritty/alacritty.toml -vv -e true 2>&1)" || true
  if grep -Eiq 'config error|unused config key|failed to (load|parse)' <<<"$out"; then
    grep -Ei 'config error|unused config key|failed to (load|parse)' <<<"$out"
    fail "alacritty reported a config problem"
  else
    echo "alacritty: no config error reported"
  fi
else
  echo "== 6-7 skipped: alacritty is not installed"
fi

[ "$failed" -eq 0 ] && echo "alacritty/check.sh: ok" || echo "alacritty/check.sh: FAILED"
exit "$failed"
