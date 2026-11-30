"""Shape and theme checks for the Alacritty config (DESIGN §6.6 steps 2 and 4).

Run by check.sh as: python3 -I alacritty/check.py <repo> [keys.json]
  * only known sections and keys (Alacritty 0.14+ config reference)
  * enum values valid (option_as_alt, decorations)
  * every binding has `key` and exactly one of chars, action, command
  * mods words are from Command|Control|Option|Super|Shift|Alt
  * action names come from an allowlist
  * colours match #rrggbb
  * theme drift: the 16 ANSI colours, background and foreground equal
    theme/theme.json's "nord" entry
  * with keys.json (the mac extras from envi-control's keys.lua): macos.toml
    has exactly those Cmd bindings with the same chars
Prints one line per problem and exits 1, or prints a summary and exits 0.
"""

import json
import os
import re
import sys
import tomllib

repo = sys.argv[1]
keys_json = sys.argv[2] if len(sys.argv) > 2 else None
base = os.path.join(repo, "alacritty")
files = {
    "alacritty.toml": os.path.join(base, "alacritty.toml"),
    "os/macos.toml": os.path.join(base, "os", "macos.toml"),
    "os/linux.toml": os.path.join(base, "os", "linux.toml"),
}
problems = []

# Sections and their keys, from https://alacritty.org/config-alacritty.html.
KNOWN = {
    "general": {"import", "working_directory", "live_config_reload", "ipc_socket"},
    "env": None,  # free-form
    "window": {
        "dimensions", "position", "padding", "dynamic_padding", "decorations", "opacity", "blur",
        "startup_mode", "title", "dynamic_title", "class", "decorations_theme_variant",
        "resize_increments", "option_as_alt", "level",
    },
    "scrolling": {"history", "multiplier"},
    "font": {"normal", "bold", "italic", "bold_italic", "size", "offset", "glyph_offset", "builtin_box_drawing"},
    "colors": {
        "primary", "cursor", "vi_mode_cursor", "search", "hints", "line_indicator", "footer_bar",
        "selection", "normal", "bright", "dim", "indexed_colors", "transparent_background_colors",
        "draw_bold_text_with_bright_colors",
    },
    "bell": {"animation", "duration", "color", "command"},
    "selection": {"semantic_escape_chars", "save_to_clipboard"},
    "cursor": {"style", "vi_mode_style", "blink_interval", "blink_timeout", "unfocused_hollow", "thickness"},
    "terminal": {"shell", "osc52"},
    "mouse": {"hide_when_typing", "bindings"},
    "hints": {"alphabet", "enabled"},
    "keyboard": {"bindings"},
    "debug": {"render_timer", "persistent_logging", "log_level", "renderer", "print_events", "highlight_damage", "prefer_egl"},
}
ENUMS = {
    ("window", "option_as_alt"): {"OnlyLeft", "OnlyRight", "Both", "None"},
    ("window", "decorations"): {"Full", "None", "Transparent", "Buttonless"},
}
MODS = {"Command", "Control", "Option", "Super", "Shift", "Alt"}
ACTIONS = {
    "ReceiveChar", "None", "Copy", "Paste", "PasteSelection", "Quit", "Hide", "Minimize",
    "IncreaseFontSize", "DecreaseFontSize", "ResetFontSize", "ToggleFullscreen", "SpawnNewInstance",
    "CreateNewWindow", "ClearHistory", "ScrollPageUp", "ScrollPageDown", "ScrollToTop", "ScrollToBottom",
}
HEX = re.compile(r"^#[0-9a-fA-F]{6}$")

docs = {}
for name, path in files.items():
    try:
        with open(path, "rb") as f:
            docs[name] = tomllib.load(f)
    except Exception as e:  # noqa: BLE001 - report any parse failure
        problems.append(f"{name}: does not parse: {e}")

def walk_colours(prefix, value):
    if isinstance(value, dict):
        for k, v in value.items():
            walk_colours(f"{prefix}.{k}", v)
    elif isinstance(value, str) and not HEX.match(value):
        problems.append(f"{prefix}: {value!r} is not #rrggbb")

bindings_by_file = {}
for name, doc in docs.items():
    for section, value in doc.items():
        if section not in KNOWN:
            problems.append(f"{name}: unknown section [{section}]")
            continue
        allowed = KNOWN[section]
        if allowed is not None and isinstance(value, dict):
            for k in value:
                if k not in allowed:
                    problems.append(f"{name}: unknown key {section}.{k}")
        for (sec, key), values in ENUMS.items():
            if sec == section and isinstance(value, dict) and key in value and value[key] not in values:
                problems.append(f"{name}: {sec}.{key} = {value[key]!r} is not one of {sorted(values)}")
    if "colors" in doc:
        walk_colours(f"{name}: colors", doc["colors"])
    if "shell" in doc.get("terminal", {}):
        shell = doc["terminal"]["shell"]
        if not (isinstance(shell, dict) and isinstance(shell.get("program"), str) and isinstance(shell.get("args", []), list)):
            problems.append(f"{name}: terminal.shell must be {{ program, args }}")
    binds = doc.get("keyboard", {}).get("bindings", [])
    bindings_by_file[name] = binds
    for i, b in enumerate(binds):
        where = f"{name}: keyboard.bindings[{i}]"
        if "key" not in b:
            problems.append(f"{where}: no key")
        outs = [k for k in ("chars", "action", "command") if k in b]
        if len(outs) != 1:
            problems.append(f"{where}: needs exactly one of chars, action, command (has {outs})")
        unknown = set(b) - {"key", "mods", "mode", "chars", "action", "command"}
        if unknown:
            problems.append(f"{where}: unknown fields {sorted(unknown)}")
        for word in (b.get("mods") or "").split("|"):
            if word and word not in MODS:
                problems.append(f"{where}: mods word {word!r} is not one of {sorted(MODS)}")
        if "action" in b and b["action"] not in ACTIONS:
            problems.append(f"{where}: action {b['action']!r} is not allowlisted")

if "alacritty.toml" in docs and docs["alacritty.toml"].get("keyboard"):
    problems.append("alacritty.toml: key bindings belong in os/<os>.toml only (import merge is unverified)")
for name in ("os/macos.toml", "os/linux.toml"):
    if name in docs and "shell" not in docs[name].get("terminal", {}):
        problems.append(f"{name}: no terminal.shell")
for name, binds in bindings_by_file.items():
    if name != "os/macos.toml":
        for b in binds:
            if "Command" in (b.get("mods") or "").split("|"):
                problems.append(f"{name}: a Command binding outside macOS")

# Theme drift against theme/theme.json.
try:
    with open(os.path.join(repo, "theme", "theme.json")) as f:
        nord = json.load(f)["themes"]["nord"]
    pal, ansi = nord["palette"], [c.lower() for c in nord["ansi"]]
    ui = nord["tokens"]["ui"]
    shared = docs.get("alacritty.toml", {}).get("colors", {})
    order = ["black", "red", "green", "yellow", "blue", "magenta", "cyan", "white"]
    got = [shared.get("normal", {}).get(c, "").lower() for c in order] + [
        shared.get("bright", {}).get(c, "").lower() for c in order
    ]
    for i, (want, have) in enumerate(zip(ansi, got)):
        if want != have:
            problems.append(f"theme drift: ANSI {i} is {have!r}, theme.json nord has {want!r}")
    for field, token in (("background", "bg"), ("foreground", "fg")):
        want = pal[ui[token]].lower()
        have = shared.get("primary", {}).get(field, "").lower()
        if want != have:
            problems.append(f"theme drift: colors.primary.{field} is {have!r}, theme.json nord ui.{token} is {want!r}")
except (OSError, KeyError, ValueError) as e:
    problems.append(f"theme drift: cannot read theme/theme.json nord: {e}")

# Cmd extras: macos.toml must carry exactly keys.lua's mac extras.
if keys_json:
    with open(keys_json) as f:
        extras = json.load(f)
    want = {(e["key"], e["mods"]): e["chars"] for e in extras}
    have = {(b["key"], b.get("mods", "")): b["chars"] for b in bindings_by_file.get("os/macos.toml", []) if "chars" in b}
    for k, chars in want.items():
        if have.get(k) != chars:
            problems.append(f"os/macos.toml: {k[1]}+{k[0]} should send {chars!r} (keys.lua), has {have.get(k)!r}")
    for k in have:
        if k not in want:
            problems.append(f"os/macos.toml: {k[1]}+{k[0]} sends chars but is not a mac extra in keys.lua")

if problems:
    for p in problems:
        print(p)
    sys.exit(1)
n = sum(len(b) for b in bindings_by_file.values())
print(f"shape ok: {len(docs)} files, {n} bindings; theme matches theme.json nord" + ("; Cmd extras match keys.lua" if keys_json else ""))
