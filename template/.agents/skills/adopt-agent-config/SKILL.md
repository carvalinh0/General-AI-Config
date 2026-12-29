---
name: adopt-agent-config
description: Adapt the copied agent configuration (AGENTS.md, REVIEW.md, .gate/config.sh) to this repository. Use after installing or updating the template, or when the stack or layout changes.
---

# Adopt the agent configuration

1. Read the repository: manifests, lockfiles, Makefile, CI workflows, deploy config, README, existing agent files (`CLAUDE.md`, `.cursorrules`, `.github/copilot-instructions.md`, `.rules`, `.windsurfrules`, `.clinerules`, `WARP.md`, `*.agent-config-new`). Some agents read one of these instead of `AGENTS.md`: after merging, leave each as a pointer to `AGENTS.md` or remove it, after asking. Make sure no ignore rule hides the installed files (`git check-ignore`; `.aider*` is a common one).
2. Existing rules win. Merge them with the template and list every conflict for the user to decide. Delete the `*.agent-config-new` files only after the user agrees with the merge.
3. In `.gate/config.sh`, write `checks()` with the commands CI and the docs already use, then set the path regexes to this layout and `DANGEROUS_CALLS` to the risky APIs of this stack (shell, deserialization, raw queries, raw HTML). Do not invent commands. In an empty repository, ask for the stack first.
4. Fill "Project" in `AGENTS.md` and "Project notes" in `REVIEW.md` (local run, what a merge deploys, what CI does not cover). Drop sections that cannot apply, after asking.
5. In `.github/workflows/gate-checks.yml`, add the steps that set up the tools `checks()` needs.
6. Ask before activating the pre-push hook (`git config core.hooksPath .gate/hooks`). If the repository already has hooks (`.git/hooks`, husky, another `core.hooksPath`), call `.gate/hooks/pre-push` from them instead: changing the path would disable theirs.
7. Run `bash .gate/test.sh`, then `FULL=1 ALLOW_TEST_CHANGES=1 bash .gate/review.sh`. The override is expected here only: adoption adds the gate itself. Report what ran, what failed and what is still TODO. Do not weaken a check to make it pass, and do not commit unless asked.
