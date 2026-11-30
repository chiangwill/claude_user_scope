---
name: learn-rule
description: Turn a correction into a deterministic check instead of a line of prose, and promote generic ones to the shared harden library. Use whenever the user corrects how code was written ("don't do X", "we use Y here", "that's wrong because..."), or asks to learn a rule, add a lint rule from a mistake, or grow the harden library.
---

"Whenever you correct your agent, make that a deterministic check instead of adding another line to your rules." Fix the code first, then make the mistake impossible to repeat.

## 1. Pick the strongest layer that fits

Go down this list and stop at the first that works:

1. **API or architecture change** that removes the mistake (wrapper with safe defaults, directory boundary, deleting the footgun).
2. **Existing linter rule**: enable a ruff/ESLint rule, or a ban with a message naming the replacement — ruff `flake8-tidy-imports.banned-api`, ESLint `no-restricted-imports` / `no-restricted-syntax`.
3. **Import boundary**: import-linter (Python), dependency-cruiser (TS).
4. **ast-grep rule** in the project: `rules/<id>.yml` + `rule-tests/<id>-test.yml`, wired by a root `sgconfig.yml` (`ruleDirs: [rules]`, `testConfigs: [{testDir: rule-tests}]`). The `message` must say how to fix it. Run `ast-grep test --skip-snapshot-tests` and `ast-grep scan`.
5. **Test** that pins the behavior.
6. Only if none fits (it needs judgment): one line in the project's `CLAUDE.md`.

Then fix existing violations, or leave old ones if `agent-check` only gates changed files, and confirm `~/will/dotclaude/bin/agent-check` passes.

## 2. Promote if generic

Promote to `~/will/dotclaude/harden/` when the rule would hold in any project using that language or framework. Keep it in the project if it names anything of this project.

The library is in a **public repo**. Before promoting:

- Examples and tests are **written fresh and synthetic**; never paste project code.
- Messages name no internal module, service, URL, company or product. Say "the project's HTTP wrapper", not its real name.
- Grep the new files for the project's name, package names and domains; must find nothing.
- Each ast-grep rule ships with valid and invalid cases in `harden/rule-tests/`, and `ast-grep test -c ~/will/dotclaude/harden/sgconfig.yml --skip-snapshot-tests` passes.
- Add a one-line origin note: what kind of mistake taught it, no project name.
- On a company machine, show the user the exact diff before committing.

Where it goes:
- ruff/ESLint settings: the base file or a `profiles/*.toml` whose header says when it applies.
- ast-grep rules: `harden/rules/` + `harden/rule-tests/`.

Commit to dotclaude separately from project changes. Push only when the user says so.
