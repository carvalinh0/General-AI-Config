---
name: adopt-agent-config
description: Adapt the copied agent configuration (AGENTS.md, REVIEW.md, .gate/config.sh) to this repository. Use after installing or updating the template, or when the stack or layout changes.
---

# Adopt the agent configuration

1. Read the repository: manifests, lockfiles, Makefile, CI workflows, deploy/release config, README, existing agent files (`CLAUDE.md`, `.cursorrules`, `.github/copilot-instructions.md`, `.rules`, `.windsurfrules`, `.clinerules`, `WARP.md`, `*.agent-config-new`), and whether `.ai-memory.toml` or an `ai-memory` CLI/MCP tool is available. Make sure no ignore rule hides the installed files (`git check-ignore`; `.aider*` is a common one).
2. Classify the project before editing: what kind of project is it (for example: backend API/service, CLI, library/SDK, web frontend, mobile/desktop app, data pipeline, infrastructure/IaC, or a mix) and which areas actually exist (persistence, public contracts, trust boundaries, deployment/publishing).
3. Existing rules win. Merge them with the template and list every conflict for the user to decide. Delete `*.agent-config-new` files only after the user agrees with the merge. Some agents read an existing file instead of `AGENTS.md`: after merging, ask whether to leave each as a pointer to `AGENTS.md` or remove it.
4. Ask the user once about optional choices before finalizing:
   - **`ai-memory`:** if `.ai-memory.toml` is not already configured in the repository, explicitly ask whether the user wants to use `ai-memory` here (note whether `ai-memory` is already installed or available in the environment). If yes, update `AGENTS.md` section 9 to instruct agents to query and record lessons in `ai-memory` and offer to set up `.ai-memory.toml` / explain `ai-memory setup`. If no, remove generic memory-tool mentions from `AGENTS.md` so lessons live only in `AGENTS.md`, `docs/` and `git log`.
   - **Pre-push hook:** ask whether to activate `.gate/hooks` (`git config core.hooksPath .gate/hooks`). If the repository already has hooks (`.git/hooks`, husky, another `core.hooksPath`), call `.gate/hooks/pre-push` from them instead: changing the path would disable theirs.
   - **GitHub AI PR review:** ask whether to keep `.github/workflows/ai-review.yml` (and `.gate/ai-review.py`) or remove them if not wanted.
   - **Existing CI (`gate-checks.yml`):** if the repository already has a CI workflow running the same checks, ask whether to keep `.github/workflows/gate-checks.yml` or remove it to avoid duplicate runs.
   - **Existing gate scripts:** if the repository already has local review or test-guard scripts (for example in `.github/scripts/` or a `Makefile` target), ask whether to consolidate them into `.gate/config.sh` and point the `Makefile` at `.gate/review.sh` so there is only one gate.
5. Specialize `AGENTS.md` and `REVIEW.md` to this project — overwrite generic or inapplicable rules with the equivalents for this repository:
   - Fill "Project" in `AGENTS.md` and "Project notes" in `REVIEW.md` (local run, what a merge deploys or publishes, what CI does not cover).
   - Rewrite `AGENTS.md` section 6 ("Public Surface & Backward Compatibility") and `REVIEW.md` ("Seeing it work", the checklists inside the applicable `4.1`–`4.6` reviewer prompts, and section 7) to match this project's real domain (for example: CLI → flags, subcommands, exit codes, stdout/stderr, pipes, packaging; library/SDK → public exports, types, semver, runtime compatibility; frontend → routes, state, accessibility, XSS, bundle; API/service → auth/IDOR, routes, migrations, queues, cache, health checks).
   - Keep the `### 4.X <Name>` headings in `REVIEW.md` unchanged (`.gate/ai-review.py` matches them against `.gate/review.sh`). For areas that do not exist here, drop the irrelevant bullets and disable that reviewer in `.gate/config.sh`.
6. Configure `.gate/config.sh` and `.github/workflows/gate-checks.yml`:
   - In `.gate/config.sh`, write `checks()` with the commands CI and the docs already use. Do not invent commands; in an empty repository, ask for the stack first.
   - Set `LOW_RISK_PATHS`, `DANGEROUS_CALLS` (for this stack's risky APIs) and the `*_PATHS` reviewer selectors to this layout — explicitly set any non-applicable area (such as `DATA_PATHS=""` when there is no persistence, or `UI_PATHS=""` when there is no interface) to empty.
   - If keeping `.github/workflows/gate-checks.yml`, add the steps that set up the tools `checks()` needs.
7. Run `bash .gate/test.sh`, then `FULL=1 ALLOW_TEST_CHANGES=1 bash .gate/review.sh`. The override is expected here only: adoption adds the gate itself. Report what was adapted, what ran, what failed and what is still TODO. Do not weaken a check to make it pass, and do not commit unless asked.
