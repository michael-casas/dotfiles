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

## Tickets: GitHub Issues

Tickets for this repository live in **GitHub Issues** on this repo, not in Jira. Don't create Jira tickets for dotfiles work, and don't apply Jira lifecycle markers here.

- **Labels.** Every issue gets one label from each of these groups, plus `status:` and `finding:` where they apply:
  - `type:` feat, bug, chore, docs, test, research, epic
  - `area:` nvim, envi-control, hcmux, snippets, alacritty, herdr, agents, setup, nx
  - `priority:` p0 (now), p1, p2, p3 (someday)
  - `size:` S, M, L
  - `status:` needs-decision, blocked, ready, in-progress
  - `finding:` minor, advisory (nonblocking review findings; keep the reviewer's ID in the title)
- **Structure.** An epic (`type:epic`) groups its children as GitHub **sub-issues**, not as a task list. Each slice of a phased design has its own **milestone**. Settled rulings go in the epic body under "Decisions", not in open issues. There is no Projects board.
- **Linking work.** A PR says `Closes #N` in its body, and each commit references `#N` in its body or footer. An agent that takes on an issue links it to its T3 thread (`link_issue`) and sets `status:in-progress`.
- **New issues** use the forms in `.github/ISSUE_TEMPLATE/` (feature, bug, review finding, epic); blank issues are off.
- **The repository is public.** Issues, labels, milestones, PRs and commit messages must not contain private project or company names, customers, host names, absolute home paths, tokens or internal links. Where work depends on something private, say only that it is blocked on the monorepo consolidation.

## Repository Structure

- `setup.sh` — Symlink installer
- `bash/.bashrc` — Shell (Homebrew Bash, the canonical login shell; machine-local values go in the untracked `~/.config/bash/local.bash`, template `bash/local.bash.example`)
- `nvim/` — Editor (LazyVim)
- `herdr/config.toml` — Daily multiplexer (Bash login shells)
- `git/.gitconfig` — Git config
- `starship/starship.toml` — Prompt
- `.agent/SYSTEM.md` — Full documentation

