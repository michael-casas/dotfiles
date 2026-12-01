---
name: ticketing
description: Transform user intent into structured Jira tickets. Epics are technical Feature Charters; Tasks are Directives; Subtasks are evidence-based fulfilment requirements; Bugs use the canonical Directive description with reproduction and regression proof. Use to draft, refine, split, create, or update tickets, not to execute their implementation.
metadata:
  version: "1.1.1"
---

# Ticketing — Claude Code

Read applicable CLAUDE.md, AGENTS.md and README.md. Use Jira connectors and task/todo tools actually exposed in Claude Code; do not require Codex or Pi APIs.

Read [the authoring contract](references/authoring.md), then classify and draft from evidence. Prepare the Epic batch first; deeply inspect each Epic before writing its Tasks. Each Subtask names one parent-Directive obligation and closing evidence. Use [the Epic template](templates/EPIC.md) for features and [the Directive template](templates/DIRECTIVE.md) for child Tasks and Bugs. Bug Directives use Class: fix and include repro, actual/expected behavior, impact, Severity and regression obligations. Review or critique findings on in-flight work are filed as Bug tickets via the Jira write seat, linked to their parent tickets, before fixes start.

For DOT, read the Agent Wiki DOT Ticket Model. Enforce the DOT ticket model through documentation in the Wiki. The REP owns the DOT gates that Jira cannot enforce. The Ticketmaster or authorized automation rechecks the applicable gate before writing. The Ticketmaster works only on DOT Jira tickets and issues.

Distinguish a publishable ticket draft from an issued executable Directive. Missing execution bindings are explicit dispatch prerequisites, never fabricated values. Publish only within the user's Jira write authority, read back the result, and report actual issue links. Otherwise return complete drafts and unresolved decisions.

Hand approved inputs to the sibling [Han Solo skill](../han-solo/SKILL.md) for execution planning and delivery. This authoring skill does not launch agents or grant implementation, merge, deployment or production authority.

## Source alignment

`~/.dotfiles/skills` is canonical. `skill-catalog.py` links each skill from it into the harness skill directories (`~/.claude/skills` and `~/.agents/skills`); the links it once made in `~/.codex/skills` and `~/.pi/agent/skills` are legacy. Edit the canonical copy, never a harness link. Intentional harness-specific lines (for example Claude Code versus Codex tool names) stay. Keep references/authoring.md identical across installed copies. EPIC.md mirrors Han Solo's canonical Epic template. DIRECTIVE.md mirrors ~/.dotfiles/skills/batdd/templates/DIRECTIVE.md. Update distributed templates together; resolve drift before issuing work. This installation is self-contained and does not require Pi.
