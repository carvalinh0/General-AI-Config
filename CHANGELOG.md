# Changelog

Versions follow [semantic versioning](https://semver.org). While the version is 0.x, a minor release may require manual steps; they are listed under it.

## 0.3.1 - 2026-12-29

- AI review: a change outside every path rule is still reviewed; unknown severities count as blockers; model output is escaped; the untrusted content has a random delimiter.
- Changing the base branch of a pull request now runs the guard, the checks and the AI review again, and asks for a new `allow-test-changes` approval.

## 0.3.0 - 2026-12-29

- Optional AI review of pull requests (`ai-review.yml`) with Anthropic, OpenAI, Google, DeepSeek, Z.ai, Moonshot, Mistral, Qwen, OpenRouter, Groq, Ollama or any OpenAI-compatible server. Off until `AI_REVIEW_PROVIDER` is set.
- `review.sh --reviewers <base> <head>` names the reviewers for two commits.

## 0.2.1 - 2026-12-29

- **Fixes 0.1.0 and 0.2.0:** adding a new test file no longer fails the test guard.
- The `allow-test-changes` approval is recorded on the commit, so adding or removing another label no longer revokes it. The workflow now needs `statuses: write`, and `.gate/approval.sh`.
- More dangerous calls take a change off the fast path; more test file names count as tests there.

## 0.2.0 - 2026-12-28

- The installer asks which agents to install files for, with a checkbox list, or takes `--agents`. Updates of an earlier install keep all of them.

## 0.1.0 - 2026-12-28

First release.

- `AGENTS.md`, `REVIEW.md` and skills for adoption and code cleanup.
- Gate: test guard, review script, pre-push hook and CI workflows.
- Pointers for agents that do not read `AGENTS.md`.
- Installer that also updates, without overwriting customised files.

**If you installed from `main` before this release:** run the installer again. Without a `.gate/manifest`, every differing file arrives as `.agent-config-new`. If you never edited the `.gate/` scripts, replace them with those versions: they fix ways past the test guard and review gate.
