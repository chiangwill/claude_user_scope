---
name: harden
description: Set up a repo so agents can only write code that passes deterministic checks — curated lint rules, type checks, the agent-check Stop hook, CI. Use when the user asks to harden a project, apply the harden library, or set up the inner loop / "turn slop into gold" workflow in a repo.
---

Goal (Lauren Tan, "All Code Is Slop (Except Mine)"): constraints live in the codebase and in deterministic checks, not in prose. Library: `~/will/dotclaude/harden/`. Runner: `~/will/dotclaude/bin/agent-check`.

## Steps

1. **Detect.** Find every project root in the repo (`pyproject.toml`, `package.json`, `*.sh`; monorepos have several). Note the tools already in use — lint config, pre-commit, CI, Makefile/Dagger. Extend those; never swap tools (uv vs pip, eslint vs biome).

2. **Apply rules, per language.**
   - Python: copy `harden/python/ruff-base.toml` into the project's `pyproject.toml` (`[tool.ruff.lint]`; vendored, so CI doesn't need this repo). Add each matching `harden/python/profiles/*.toml` — the header says when it applies.
   - Node: keep the existing ESLint config; add `no-restricted-imports` / `no-restricted-syntax` entries only for real bans. Make sure `tsc --noEmit` runs somewhere.
   - Shell: shellcheck.

3. **Measure, then triage.** Run the linter over the whole project with `--statistics`. Split hits into:
   - **Noise from the project's nature** (framework idioms, CJK strings, test conventions): ignore in the project config with a one-line *why*. If the reason is not specific to this project, it belongs in a library profile — add or extend one in `harden/python/profiles/`.
   - **Real issues**: fix them. Show the user anything that changes behavior (bugs, secrets, swallowed errors) before fixing; mechanical fixes (`raise ... from e`, logging instead of print) can go straight in.
   - If real issues are too many to fix now, leave them: `agent-check` only checks changed files, so old code doesn't block, new code is held to the bar.

4. **Verify.** Project tests pass; `agent-check --base <default branch>` passes.

5. **Opt in.** Create an empty `.harden` file at the repo root. The `agent-check-stop.sh` Stop hook then blocks finishing a turn while checks fail. Make sure CI runs the same linter with the project config.

6. **Commit** on a branch, one concern per commit (fixes separate from rule config). Library changes go to dotclaude in their own commit. Push only when the user says so.

From then on, every correction the user makes goes through the `learn-rule` skill.
