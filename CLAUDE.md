@AGENTS.md

# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Quick Start

This is a personal dotfiles repository. After cloning to `~/.dotfiles`:

```bash
bash ~/.dotfiles/setup.sh
```

For detailed architecture, tool integration, commit conventions, and keybindings, see `.agent/SYSTEM.md`.

## Key Commands

```bash
# Install dependencies (Herdr is installed separately from https://herdr.dev)
brew install bash bash-completion@2 starship pyenv nvm fzf fd neovim

# Homebrew Bash is the canonical login shell
sudo sh -c 'echo /opt/homebrew/bin/bash >> /etc/shells'
chsh -s /opt/homebrew/bin/bash
```

## Repository Structure

- `setup.sh` — Symlink installer
- `bash/.bashrc` — Shell (Homebrew Bash, the canonical login shell; machine-local values go in the untracked `~/.config/bash/local.bash`, template `bash/local.bash.example`)
- `nvim/` — Editor (LazyVim)
- `herdr/config.toml` — Daily multiplexer (Bash login shells)
- `git/.gitconfig` — Git config
- `starship/starship.toml` — Prompt
- `.agent/SYSTEM.md` — Full documentation


## Private source and public copy

- **Bitbucket is the source of truth.** The private repo `michael-casas/dotfiles` on Bitbucket holds every commit, including the Nx monorepo roots (`apps/`, `packages/`, `tools/`, `plugins/`, `wiki/`, ...). Land work there, on trunk `main`.
- **The public GitHub copy is published only via `publish-public`.** Never push to GitHub directly. `bun run publish-public` (a dry run by default) builds the public tree from `HEAD`, runs the privacy scan on it, and creates one snapshot commit on top of GitHub `main`; `--push` publishes it as a plain fast-forward. GitHub history only grows.
- **`visibility.json` is the rule.** Paths matching its `private` globs never leave Bitbucket; everything else is public. `publicOverrides` may publish a public source blob at a private target path (scanned like any other public file). Nx `visibility:*` tags must agree, and the file wins when they don't. `bun run privacy` must pass (no new secrets, private hosts, home paths or deny-listed names in public paths).
- **Tickets go in Jira project DOT.**
