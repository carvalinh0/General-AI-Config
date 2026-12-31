# The gate

## The test guard

It fails when a change removes or skips a test, or edits the gate, the agent instructions or the settings that decide what gets checked.

When that is intended:

- **Before a push:** `ALLOW_TEST_CHANGES=1 git push`.
- **On a pull request:** add the label `allow-test-changes`. It counts only for the run it starts. After a push, an edit of the pull request or another label, remove it and add it again.

The workflow takes effect only once it is on the base branch.

## What it does not do

The guard compares file names and text. It catches the careless shortcut of an agent (deleting a test, adding a skip, loosening a config), not someone set on getting around it, and its lists of files and patterns are not complete.

It counts test cases, not what they assert: a test emptied of its assertions passes, and only the correctness reviewer can notice.

**Human review of the pull request is still the real barrier.**

## Required checks on GitHub

CI blocks a merge only if the checks are required on the branch. Require `guard` and `checks` (and `review`, if you use the AI review to block).

- These names are used only for pull requests into the default branch. If yours go into another branch, set the repository variable `GATE_BRANCH` to it.
- Required checks do not hold back someone with write access: a workflow on their branch can report a check under any name. Keep a required human review for that.
- An agent that uses your own token counts as you, and can add the label. Give it a token that cannot edit pull requests.

## Outside CI

- The `pre-push` hook applies to every agent, and can be skipped with `--no-verify`.
- In Claude Code, `.claude/settings.json` adds a `PreToolUse` shunt hook (`.gate/hooks/shunt.py`) that blocks `--no-verify` on `git commit`/`git push` and `git commit -n`, blocks raw lockfile reads/dumps, and blocks unbounded `Read` calls above `DOTGATE_SHUNT_MAX_LINES` (default `350`, redirecting to `offset`/`limit` or the `dotgate-reader` subagent). Set `DOTGATE_SHUNT=0` to disable it (for example if you already use another context-guard plugin).
- The shunt hook is best effort: it matches the command text, so other forms (an abbreviated option, `-c core.hooksPath=...`, a script) get through. The required checks on GitHub are what enforce the gate.
- The permissions and hooks in `.claude/settings.json` apply to Claude Code only.
