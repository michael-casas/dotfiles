# shellcheck shell=bash
# Sourced by scripts/dump-maps.sh and tests/e2e/run-config.sh: run THIS
# checkout's real envi config headless, safely.
#   * XDG_CONFIG_HOME/nvim -> this checkout's nvim/ (not ~/.config/nvim)
#   * state, cache and data are throwaway; only the installed plugins
#     (~/.local/share/nvim/lazy, or $ENVI_TEST_PLUGIN_DATA/nvim/lazy) are
#     linked in, so lazy.nvim finds them
#   * the stub `hc` is first on PATH, so nothing reaches herdr-core
#   * HCMUX_NO_SESSION=1: no herdr-core session attach
#   * network is denied (sandbox-exec on macOS; git protocols blocked always),
#     so lazy's update checker or an installer cannot fetch anything
# Provides: $sandbox, $repo, and real_nvim <args…>.
set -euo pipefail

lib="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
repo="$(cd "$lib/../../.." && pwd -P)"
plugin_data="${ENVI_TEST_PLUGIN_DATA:-$HOME/.local/share}"
[ -d "$plugin_data/nvim/lazy/lazy.nvim" ] || {
  echo "real-config: no installed plugins at $plugin_data/nvim/lazy (set ENVI_TEST_PLUGIN_DATA)" >&2
  exit 2
}

sandbox="$(mktemp -d "${TMPDIR:-/tmp}/envi-control-real.XXXXXX")"
sandbox="$(cd "$sandbox" && pwd -P)"
trap 'rm -rf -- "$sandbox"' EXIT
mkdir -p "$sandbox/config" "$sandbox/data/nvim" "$sandbox/state" "$sandbox/cache" "$sandbox/hc" "$sandbox/home"
ln -s "$repo/nvim" "$sandbox/config/nvim"
ln -s "$plugin_data/nvim/lazy" "$sandbox/data/nvim/lazy"

export XDG_CONFIG_HOME="$sandbox/config" XDG_DATA_HOME="$sandbox/data"
export XDG_STATE_HOME="$sandbox/state" XDG_CACHE_HOME="$sandbox/cache"
export HC_STUB_DIR="$sandbox/hc" HCMUX_NO_SESSION=1
export PATH="$lib/tests/support/bin:$PATH"
export GIT_ALLOW_PROTOCOL=file GIT_TERMINAL_PROMPT=0
unset NVIM_APPNAME NVIM NVIM_LISTEN_ADDRESS HC_TERMINAL_ID ENVI_DEV ENVI_SESSION HCMUX_SESSION ENVI_LAW
mkdir -p "$HC_STUB_DIR/replies"
[ "$(command -v hc)" = "$lib/tests/support/bin/hc" ] || {
  echo "real-config: hc is not the stub; refusing" >&2
  exit 2
}

real_nvim() {
  if command -v sandbox-exec >/dev/null 2>&1; then
    sandbox-exec -p '(version 1)(allow default)(deny network-outbound (remote ip))' nvim "$@"
  else
    nvim "$@"
  fi
}
