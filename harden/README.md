# harden

A growing library of deterministic checks, applied to every project I work on, from any machine.

Idea from Lauren Tan's talk "All Code Is Slop (Except Mine)" (AI Engineer CODE 2026): put constraints in the codebase and in deterministic checks, not in prose. Every time an agent is corrected, the correction becomes a check, so the same mistake can't land twice.

## Pieces

| Piece | Where | Role |
|---|---|---|
| Rule library | `harden/python/`, `harden/rules/` | Curated linter settings per language, framework profiles, ast-grep rules |
| Runner | `bin/agent-check` | Runs each project's checks on changed files (ruff, eslint, tsc, shellcheck, ast-grep) |
| Inner loop | `hooks/agent-check-stop.sh` | Stop hook: the agent can't finish a turn while `agent-check` fails, in repos with a `.harden` file |
| Setup | `skills/harden` | Applies the library to a repo, triages noise vs real issues, opts it in |
| Growth | `skills/learn-rule` | Correction to check; promotes generic checks here |

The Stop hook and skill links are wired by `hooks/selfheal-hook-paths.sh` at session start, so a `git pull` is enough on another machine.

## Layout

```
python/ruff-base.toml        base rule set, copied into each project's pyproject.toml
python/profiles/*.toml       framework or project-shape exceptions; header says when to apply
sgconfig.yml                 ast-grep config for library rules
rules/*.yml                  ast-grep rules (any language), message says how to fix
rule-tests/*-test.yml        valid/invalid cases, required for every rule
```

Projects get a **copy** of the rules, so their CI never depends on this repo.

## What may land here

This repo is public. Only rules that hold for any project in that language or framework.

- Examples and tests are synthetic, never copied from a project.
- No project, company, internal module, service or URL names.
- Every ast-grep rule has tests: `ast-grep test -c harden/sgconfig.yml --skip-snapshot-tests`.

Project-specific rules stay in the project's own repo.
