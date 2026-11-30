# Alacritty: envi's window

Alacritty opens straight into envi, which is full Neovim on herdr-core. Alacritty itself has no tabs or splits here: Neovim's windows and tabs are the layout, and herdr-core keeps the programs. Needs **Alacritty 0.14.0 or later**, for `[general] import` and `terminal.shell`.

## Files

| File | What |
|---|---|
| `alacritty.toml` | Shared: font (Cascadia Code NF 14), the Nordic colours (same as `ghostty/config` and `theme/theme.json` "nord"), window, scrolling (off: Neovim and herdr-core keep it), selection and mouse. **No key bindings, no shell** |
| `os/macos.toml` | The shell, plus every macOS binding: the four Cmd extras, then unbinds (Cmd+N, Ctrl+Shift+Space, Cmd+Shift+] and Cmd+Shift+[) |
| `os/linux.toml` | The shell (`/usr/bin/bash`) and the unbinds (Ctrl+Shift+Space, F and B). No `<D-…>` extras on Linux |
| `bin/envi-alacritty` | What Alacritty runs. A failed start leaves a recovery shell, never a closed window |
| `check.sh`, `check.py` | Validation (below) |

`setup.sh` links two files:

- `~/.config/alacritty/alacritty.toml` → `alacritty.toml`;
- `~/.config/alacritty/os.toml` → `os/<this OS>.toml`.

`alacritty.toml` imports `os.toml`. All bindings live in the OS file, so how Alacritty merges imported `keyboard.bindings` arrays does not matter (that merge is unverified).

**Startup.** `terminal.shell` is `bash -lc 'exec ~/.dotfiles/alacritty/bin/envi-alacritty'`. The login shell supplies the PATH that a Dock launch lacks. The launcher checks that `envi`, `nvim` and `hc` are on PATH and runs bare `envi`, which opens the `dotfiles` session (provisional). Then:

- a clean exit (`:detach`) closes the window;
- anything else prints why and drops to a login shell.

## Keys

| Chord | Alacritty sends | Neovim sees | Runs | Replaces default |
|---|---|---|---|---|
| Cmd+Enter | `ESC[13;9u` | `<D-CR>` | `:SplitTerminal right` | none |
| Cmd+D | `ESC[100;9u` | `<D-d>` | `:SplitPane right` | none |
| Cmd+T | `ESC[116;9u` | `<D-t>` | `:OpenTab` | CreateNewTab |
| Cmd+W | `ESC[119;9u` | `<D-w>` | `:ClosePane` | **Quit** |
| Cmd+N | nothing (`None`) | | (provisional: no second window onto one session) | SpawnNewInstance |
| Ctrl+Shift+Space | `ReceiveChar` | | (Alacritty's own Vi mode would eat keys) | ToggleViMode |

`ESC [ <codepoint> ; 9 u` is CSI u for "this key with super" (modifier 9). The Neovim side is `nvim/plugins/envi-control/lua/envi-control/keys.lua`; `check.sh` fails if the two disagree.

Kept as Alacritty's defaults:

- Cmd+C and Cmd+V (copy and paste);
- Cmd+Q, Cmd+H, Cmd+M;
- Cmd+`0`/`=`/`-` (font size);
- Cmd+Ctrl+F (fullscreen).

`option_as_alt = "OnlyLeft"`: left Option is Alt for Neovim, and right Option still types symbols.

## Validation

```sh
alacritty/check.sh
```

Runs without Alacritty:

1. TOML syntax, with `taplo lint --no-schema` (no download) and Python's `tomllib`.
2. Shape:
   - only known sections and keys;
   - valid enums;
   - each binding has `key` and exactly one of `chars`, `action`, `command`;
   - `mods` words are valid;
   - actions come from an allowlist;
   - colours are `#rrggbb`;
   - no bindings in the shared file;
   - no Command chords outside macOS.
3. The Cmd extras in `os/macos.toml` equal `keys.lua`'s.
4. Theme drift against `theme/theme.json` "nord".
5. `sh -n bin/envi-alacritty`.

With Alacritty installed, it also runs:

6. `alacritty migrate --dry-run` on each file.
7. `alacritty --config-file … -vv -e true`, failing on a config error line.

**Unverified until Alacritty is installed** (it was not when this was written):

- whether Alacritty exits nonzero or logs on an invalid file, and the wording of that line;
- whether a user binding on Cmd+W really replaces the default `Quit`;
- whether Neovim's TUI turns the CSI u bytes into `<D-…>`;
- font rendering (Cascadia Code NF must be installed).

The checklist below covers these.

## Windows (notes only)

Nothing is built for Windows yet. The config lives at `%APPDATA%\alacritty\alacritty.toml`; link `os\windows.toml` there as `os.toml`. herdr-core and envi run inside WSL.

## Manual acceptance (the Founder, once, about 10 minutes)

Before you start:

```sh
brew install --cask alacritty
bash ~/.dotfiles/setup.sh
alacritty/check.sh        # now including steps 6-7
```

Slice 1 is done when steps 1–5 and 10–11 pass. Steps 6–9 and 12 cover later slices or extras: step 6 needs only Cmd+Enter, Cmd+D, Cmd+T and Cmd+W from slice 1; Cmd+1/2, Cmd+F, Cmd+K and `:CheckControlKeys` come in slice 3. Step 9 is slice 2.

1. **Start.** Open Alacritty. envi appears with the `dotfiles` session, and no shell prompt flashes first. The font is Cascadia Code NF and the background is `#242933`.
2. **Core.** `:CheckCore` → `core ok · v0.1.22 · pid … · N live · events ok`.
3. **Law, typed.** `:terminal` → a shell opens; the statusline shows an address like `t12`; `:PickTerminal` lists it.
4. **Law, LazyVim.** `<C-/>` → the float opens. From another shell, `hc ls --label herdr.nvim.via=law` lists it. Close the float and press `<C-/>` again: the same terminal returns.
5. **Cmd+W is safe.** With two panes open, press Cmd+W. **One pane closes; Alacritty does not quit.** If Alacritty quits, stop here and report: conflict C9 is wrong.
6. **Cmd extras.** Cmd+Enter (terminal right), Cmd+D (split), Cmd+T (tab). *(Slice 3: Cmd+1 / Cmd+2 (tabs), Cmd+F (zoom), Cmd+K (key sheet), then `:CheckControlKeys live` → `0 conflicts`.)*
7. **Option.** Right Option+1 types `¡`. *(Slice 3: left Option+1 switches tab, and Option+Enter in normal mode opens a terminal to the right.)* Inside a Claude pane, Option+Enter makes a newline.
8. **Copy and paste.** Yank a line in Neovim and paste it in another app with Cmd+V. Copy text in another app and paste it into a terminal pane with Cmd+V.
9. *(Slice 2)* **One-off command.** `:!echo hi` → a small pane below shows `hi`, then closes with `✓ echo hi`. `:RunCommand false` → the pane stays and shows the exit status.
10. **Kill asks.** `<leader>tx` → answer `n`: the terminal is still there. `<leader>tx` → `y`: it is gone.
11. **Detach and return.** `:detach` → the window closes. Open Alacritty again: the layout and the terminals are back.
12. **Recovery.** Temporarily rename `~/.local/bin/envi` and open Alacritty. The window must stay open, say `envi cannot start; not on PATH: envi`, and give a shell. Rename it back.
