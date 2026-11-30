# envi-control

Full Neovim as envi's control plane, running on herdr-core (`hc`). This lib holds the commands, the control keys, the terminal law and the confirm policy, all over one adapter.

It is shaped as the future `nx-lua` lib `envi-control`: `.luarc.json`, `project.json` (inert until the repo has an `nx.json`), `stylua.toml`, and headless tests. The design is `~/.local/share/envi-design/herdr-vimify/DESIGN.md`. This is **slice 1**, the end-to-end prototype (DESIGN §8).

The Herdr desktop app is not used anywhere: nothing here calls `herdr-app do`.

## Loading

`nvim/lua/plugins/envi-control.lua` loads the lib with a lazy.nvim `dir =` spec. It also hands the lib hcmux's viewer functions as a **port** (`setup({ viewer = … })`), so the lib never `require`s hcmux. With no port (the unit tests, or a bare Neovim), a built-in minimal viewer is used instead. `ENVI_CONTROL=0` leaves the lib out.

```lua
require("envi-control").setup({
  viewer = nil,        -- the viewer port; nil = built-in
  law = { mode = nil },-- "enforce" (default) | "warn" | "off"; ENVI_LAW and vim.g.envi_law win
  keys = true,         -- apply keys.lua
  mac_extras = nil,    -- the <D-…> rows; nil = on macOS only
})
```

## Commands

| Command | Does |
|---|---|
| `:OpenTerminal [cmd…]` | A new herdr-core terminal in this window. With no cmd, a shell |
| `:SplitTerminal {left\|right\|above\|below\|tab\|float} [cmd…]` | The same, in a new split next to this window, a tab, or a float |
| `:PickTerminal` | A picker over every live terminal (hcmux's, with preview) |
| `:RenameTerminal [title]` | Renames this terminal. The name is stored as a label, so every Neovim sees it |
| `:KillTerminal[!] [t]` | Ends the program and removes its record. **Asks first**; `!` skips the question. `t` is an address (`t7`) or a title; the default is this buffer |
| `:CheckCore` | One notice: `core ok · v0.1.22 · pid N · N live · events ok`, or why core is unreachable |
| `:PlainTerminal [cmd…]` | **The escape hatch**: a real Neovim job terminal, named `plain://…`. It is not kept, and the statusline shows `PLAIN` |
| `:SplitPane [dir]` | Splits this window (default `right`). Needed by Cmd+D |
| `:OpenTab [name]` | A new tab page. Needed by Cmd+T |
| `:ClosePane` | Closes this window; a terminal in it keeps running. Refuses on the last window (`:detach` leaves envi). Needed by Cmd+W |

Commands with arguments complete from hcmux's event cache, so pressing Tab never spawns `hc`. Shell commands complete as `shellcmd`.

`:OpenTerminal` and `:SplitTerminal` split arguments the way `:Hc` does: plain words run directly (so herdr-core sees `claude` as the program), and a line with shell syntax runs through `$SHELL -c`.

## Keys

`keys.lua` is the single key table, as plain data. `keymap.lua` turns each row into `vim.keymap.set(mode, lhs, "<Cmd>" .. cmd .. "<CR>", { desc })`, so a map and its command cannot drift apart. Nothing is installed if the table fails the conflict rules.

| Mode | Keys | Runs | Platform |
|---|---|---|---|
| n | `<leader>t` | which-key group "terminals (herdr-core)" | all |
| n | `<leader>tt` | `:OpenTerminal` | all |
| n | `<leader>tl` | `:SplitTerminal right` | all |
| n | `<leader>tj` | `:SplitTerminal below` | all |
| n | `<leader>tp` | `:PickTerminal` | all |
| n | `<leader>tr` | `:RenameTerminal` | all |
| n | `<leader>tx` | `:KillTerminal` (asks) | all |
| n, t | `<D-CR>` (Cmd+Enter) | `:SplitTerminal right` | mac-extra |
| n, t | `<D-d>` (Cmd+D) | `:SplitPane right` | mac-extra |
| n, t | `<D-t>` (Cmd+T) | `:OpenTab` | mac-extra |
| n, t | `<D-w>` (Cmd+W) | `:ClosePane` | mac-extra |

- **Core keys** use only `<leader>`, Ctrl and Alt, so they work on macOS, Linux and Windows.
- **The `<D-…>` keys** are optional macOS extras. They work only because Alacritty is told to send them as CSI u (`ESC [ <codepoint> ; 9 u`), in `alacritty/os/macos.toml`.
- hcmux's `<C-\>` prefix and `<leader>m` group are unchanged; `<leader>m` is kept (provisional, below).

**The conflict check:**

```sh
nvim -l nvim/plugins/envi-control/scripts/check-keys.lua    # "14 mappings, 0 conflicts"
```

It runs rules 1–4, 7 and 8 of DESIGN §5.3:

1. duplicate lhs;
2. prefix shadowing;
3. collision with the real envi config's maps (`tests/fixtures/envi-maps.tsv`);
4. a missing desc or an unknown command;
7. a Cmd extra whose Alacritty bytes are wrong;
8. a `<D-…>` key in the core set.

Refresh the baseline with `scripts/dump-maps.sh`; it dumps this checkout's real config with the lib left out.

## The terminal law

> Inside envi, every terminal runs in herdr-core and is shown through an `hc` pane.

Slice 1 covers terminals (tier 1). Slice 2 widens the law to one-off commands (`:!cmd`, `:RunCommand`) and to the plumbing allowlist.

| Door | What it catches | How |
|---|---|---|
| **A** | `vim.fn.jobstart(cmd, { term = true })` and `vim.fn.termopen(cmd)`. That covers Snacks terminals, so LazyVim's `<C-/>`, `<leader>ft` and `<leader>fT`, and any plugin terminal | Both functions are wrapped. The program starts in herdr-core (`terminal.run`, labelled `herdr.nvim.via=law` plus the session labels), and **the caller's own buffer becomes its viewer**. The caller gets the viewer's job id; its `on_exit` still fires. Non-terminal jobs pass straight through |
| **B** | A typed `:te`, `:ter`, … `:terminal [cmd]` | A command-line `<CR>` map rewrites the line to `:OpenTerminal [cmd]`. It returns `<C-]><CR>` otherwise, so abbreviations such as `:qd` → `:Detach` still expand |
| **Backstop** | Anything that slips through: scripted `vim.cmd("terminal …")`, Vimscript `termopen()` | A `TermOpen` autocmd. A terminal that is neither an hc viewer (`b:hcmux_addr`) nor plain (`b:envi_plain`) is recorded as a violation and, in `enforce`, **stopped**: never re-run, because it has already started. Its window then says why |

**Modes.** `ENVI_LAW`, then `vim.g.envi_law`, then `setup`'s `law.mode` decide the mode.

| Mode | Doors A and B | Backstop |
|---|---|---|
| `enforce` (default) | installed | stops and reports |
| `warn` | not installed | reports only |
| `off` | removed | removed |

With no `hc` on PATH, `enforce` drops to `warn` and says so once, so envi stays usable before herdr-core is installed.

**The statusline** (lualine, `require("envi-control").statusline()`) shows:

- `core ✗` when core is unreachable;
- `LAW n` after violations;
- `PLAIN` in a plain terminal.

**The escape hatch:**

- `:PlainTerminal [cmd]`;
- `require("envi-control").law.plain(reason, fn)` for a plugin that truly needs a Neovim-owned PTY. The reason is required;
- `ENVI_LAW=off`, for broken-core emergencies.

**Agents** are tier 1 programs. The plain-terminal fallback in `plugins/opencode.lua` is gone: without `hc`, an agent does not start, and hcmux says why.

**When core is down,** terminal commands and door A refuse at once. The notice ends with "run :CheckCore; start it from a shell with: hc server start; or :PlainTerminal …". There is no silent fallback to a plain terminal, and envi never starts core itself. Windows, tabs and editing keep working.

## The adapter (`hc.lua`) and confirmations (`confirm.lua`)

- **One module spawns `hc`.** Calls are async through `vim.system`, with exactly one callback, delivered through `vim.schedule`. `wait_sync` is the only blocking call.
- **Errors are structured:** `missing`, `spawn`, `timeout`, `exit`, `refused` (keeps hc's `data.kind` as `core_kind`), `protocol`, `down` and `denied`.
- **Circuit breaker.** After `down`, `missing` or `timeout`, every call fails at once for 3 s without spawning. hcmux's `User HcmuxChanged` closes the breaker.
- **Environment values travel only in `terminal.run`'s `env` parameter.** `hc run` has no `--env`, so there is no CLI fallback.
- **Denied verbs** need a one-shot token from `confirm.ask()`: `terminal.kill`, `terminal.rm`, `server.stop`, `server.restart`, `machine.rm` and `update`. A token is bound to its verbs and targets and spent on use. `server.stop`, `server.restart`, `update` and `machine.rm` have **no** token path at all, so nothing in this lib can stop, restart or update core.

## Tests

| Suite | Run | Future Nx target |
|---|---|---|
| unit: `adapter`, `confirm`, `commands`, `keys`, `law-terminal` | `nvim/plugins/envi-control/tests/run-lua.sh [suite…]` | `envi-control:test` |
| the law under the **real** envi config | `nvim/plugins/envi-control/tests/e2e/run-config.sh` | `envi-control:e2e` (explicit) |
| conflict check | `nvim -l nvim/plugins/envi-control/scripts/check-keys.lua` | `envi-control:check-keys` (explicit; a dependency of `lint`) |
| format | `stylua --check lua plugin tests scripts` | `envi-control:format` |
| lint, types | (selene and LuaLS are not installed yet) | `envi-control:lint`, `envi-control:typecheck` |

`nvim/bin/test/run.sh` runs the unit suites and the conflict check with the other envi suites.

**The stub.** Every suite uses `tests/support/bin/hc`, a stub that logs each call to `$HC_STUB_DIR/calls.jsonl` and answers from `replies/` or defaults; `tests/support/hc_stub.py` is its body. `tests/support/fixture.lua` **aborts unless `hc` resolves to the stub**.

**The e2e run** links this checkout's `nvim/` as the config and links in the installed plugins only. State, cache and data are throwaway, `HCMUX_NO_SESSION=1` is set, and network is denied (`sandbox-exec` on macOS; git protocols blocked).

It fails if any PTY channel is not an `hc attach` viewer, on any law violation, and on any ERROR notice. It drives `<C-/>` (typed, plus the toggle coming back), `<leader>ft`, `<leader>fT`, typed `:terminal` and `:te echo hi`, `<C-\>c`, `<leader>tt`, `<leader>tl`, and a scripted `:terminal`, which must be stopped.

## Provisional defaults

The Founder has not answered these questions from DESIGN §9 yet, so they follow the designer's defaults:

- **Q3, core down:** envi reports it and does not offer to start core.
- **Q4, `<leader>m`:** the older mux group is kept, alongside `<leader>t`.
- **Q5, Cmd+N:** does nothing (`action = "None"`), so there is never a second window on one session.
- **Q6, Alacritty's session:** Alacritty opens the `dotfiles` session, the same as bare `envi`.

## Deviations from DESIGN.md

1. **No keybinder review yet.** `KEYBINDER-REVIEW.md` did not exist when this was built, so the slice 1 keys are exactly DESIGN §5.1's.
2. **10 commands, not 7.** The four slice 1 Cmd extras bind `:SplitPane`, `:OpenTab` and `:ClosePane`, which DESIGN schedules for slice 3. Minimal versions of those three are included.
3. **A third and fourth hcmux change.**
   - `core.run` takes `env`. It goes in the RPC only, and when `env` is set there is no CLI fallback.
   - `term.adopt` chains the caller's `on_exit` and keeps the buffer's listed state.
   - The two designed changes are also in: the viewer marker is set before `jobstart`, and `adopt` is exported.
4. **The port is supplied by `plugins/envi-control.lua`**, as in DESIGN §1.2's layout, not by `plugins/hcmux.lua` (§1.1). It adds `pick` and `ready`, which `:PickTerminal` and `:CheckCore` use.
5. **`warn` mode installs only the backstop.** Doors A and B need a working core, and `warn` exists for when there is none.
6. **The stub `hc` is a POSIX `sh` wrapper over a Python body**, not pure `sh`, for reliable JSON.
7. **The Alacritty shape check is `alacritty/check.py`, not `check.lua`.** Neovim's Lua has no TOML parser; Python's `tomllib` does. `check.sh` also compares the Cmd extras in `os/macos.toml` with `keys.lua` (by hand, no generator yet).
8. **`check-keys.lua` runs rule 7 too.** It is cheap, and Cmd extras exist from slice 1.
9. **Adapter details.**
   - `hc.run` is RPC only.
   - Timeouts open the breaker, like `down`.
   - The built-in viewer (tests only) uses `wait_sync` for door A, because `jobstart` must return a job id. In envi, door A uses hcmux's `core.run`, which blocks as DESIGN says.
10. **Door B drops `++opts`** (`:terminal ++curwin x` → `:OpenTerminal x`).
11. **The backstop swaps the stopped buffer for a note buffer.** A terminal buffer's text cannot be replaced.
12. **The `setup.sh` block uses `if`** rather than `[[ … ]] && ln`, for `set -e` safety.
13. **Deferred:**
    - law case 8 (keyed re-attach), slice 2;
    - the nx-console e2e case, slice 2;
    - `selene.toml`, slice 5; selene is not installed.

## Layout

```
.luarc.json  project.json  stylua.toml  README.md
plugin/envi-control.lua           load guard only
lua/envi-control/
  init.lua                        setup(), statusline()
  hc.lua                          THE adapter
  confirm.lua                     denylist and tokens
  commands.lua                    the command registry
  keys.lua  keymap.lua  keycheck.lua
  viewer.lua                      the port contract and the built-in viewer
  law/init.lua  law/terminal.lua  mode, violations, doors A/B, backstop
scripts/check-keys.lua  dump-maps.sh  dump-maps.lua  real-config.sh
tests/run-lua.sh  adapter.lua  confirm.lua  commands.lua  keys.lua  law-terminal.lua
tests/support/{fixture.lua, hc_stub.py, bin/hc}  tests/fixtures/{envi-maps.tsv, envi-cmds.txt}
tests/e2e/{run-config.sh, law-config.lua}
```
