# Changelog

Versions follow [semantic versioning](https://semver.org). While the version is 0.x, a minor release may require manual steps; they are listed under it.

## Unreleased

- `test-guard.sh`: a change to `.npmrc`, `.yarnrc`, `.yarnrc.yml`, `.pnpmfile.cjs`/`.mjs`, `pnpm-workspace.yaml` or `.yarn/releases/` and `.yarn/plugins/` now counts as a change to the checks (`script-shell` in `.npmrc` can make every npm script pass without running). `skipIf`/`runIf`/`todoIf`/`if`, `suite.skip` and chained forms such as `describe.concurrent.skip` count as added skips.
- `shunt.py`: also blocks `git commit -n`.
- `test.sh`: passes shellcheck 0.9, so the `gate` job no longer fails on runners that ship it.

## 0.9.1 - 2026-12-29

- `ai-review.py` & `REVIEW.md`: replaced `"Assume there is a bug"` with balanced guidance explicitly allowing `{"findings": []}` on clean code (preventing reasoning loops and false positives), instructed models to emit one finding object per distinct defect, and expanded cross-track deduplication to ±12 lines with ≥3 shared meaningful tokens.
- Expanded the Martian-style code review benchmark (`benchmark/`) from 16 to 30 hard multi-file cases across 17 languages/formats (48 gold bugs, 29 blockers, 4 clean precision traps), adding `--profile` (`strict`/`core`/`all`), `--compare` leaderboard with per-language F2 matrix, `--export-prs`, `--workers`, and `--judge` (`heuristic`/`llm`).

## 0.9.0 - 2026-12-29

- Native read-only subagents (`dotgate-reviewer`, `dotgate-security-reviewer`, `dotgate-reader`) for Claude Code (`.claude/agents/` with `model`, `effort` and `disallowedTools`), OpenCode (`.opencode/agents/` with `model#effort` and read-only `permissions`) and Cursor (`.cursor/agents/` with `model`). `install.sh` now supports `cursor` and `opencode`, lets you choose model and effort per provider (persisted in `.gate/subagents` and overridable via `--subagent` / `--configure-subagents`), and skips prompts when `CI=true` or `NONINTERACTIVE=1`.
- Claude Code `PreToolUse` shunt & gate-guard hook (`.gate/hooks/shunt.py` wired in `.claude/settings.json`, inspired by Spotify's `shunt`): blocks unbounded `Read` calls over 350 lines (redirecting to `offset`/`limit` or the cheap `dotgate-reader` subagent, which is exempt), blocks lockfile reads/dumps, and blocks `git commit`/`git push --no-verify` (`DOTGATE_SHUNT=0` disables; `DOTGATE_SHUNT_MAX_LINES` tunes the cutoff).
- Dedicated on-demand `/review` skill (`.agents/skills/review/SKILL.md` + `.claude/skills/review/SKILL.md`) with guided autofix, incremental re-verification and false-positive learnings recorded in `AGENTS.md`.
- `ai-review.py`: deterministic `<callers>` lookup outside the diff via `git grep` on modified symbols, plus normalized token/cache `usage` reporting in PR summaries and local JSON stdout.
- Added a Martian-style multilingual code review benchmark suite (`benchmark/run.py` + 16 hard multi-file cases across TypeScript, Python, Go, Rust, SQL, YAML/Actions, Dockerfile, React/UI and clean false-positive traps) measuring Recall, Precision, F1, F2 and tokens per true bug.
- Token-efficient local reviews (`REVIEW.md`, `review.sh`): default to at most 2 subagents — 1 **General** subagent combining all required non-security checklists + 1 isolated **Security** subagent only when triggered (`FULL=1` still runs each role separately). Added `bash .gate/review.sh --diff` (excluding lockfiles/assets, including untracked files, supporting incremental `<rev>` diffs and path filters), dropped reading `REVIEW.md` inside reviewers, added a self-verification check before reporting findings, and made post-fix verification incremental.
- Token-efficient CI reviews (`ai-review.py`): default `AI_REVIEW_MODE=bundled` (max 2 calls: General + optional Security; set `AI_REVIEW_MODE=split` for one call per role), focused numbered excerpts (header + hunk context) for large edited files, self-verification rubric, cross-track deduplication on the same `file:line`, zero model calls on unchanged commit+base (e.g. PR title/body edits), and incremental `prev..head` reviews on follow-up commits when `AI_REVIEW_FAIL_ON` is unset.
- `review.sh` & `config.sh`: lockfiles/assets no longer count toward `REVIEW_SPLIT_LINES`; narrowed noisy `config` in `DELIVERY_PATHS` and removed `locales` from `CONTRACT_PATHS`.
- `docs/tools.md`: added optional per-machine recommended skills (`grill-me`, `ponytail`, `impeccable`).
- `REVIEW.md`: every finding, minors included, is reported in a table as fixed, dismissed or open, and the user is asked whether to fix the open ones (all, some or none). Findings from review bots go through the same steps.
- New reviewer **UI, accessibility and async state** (4.6), chosen by `UI_PATHS`.
- Reviewers that cannot read the diff answer `NOT REVIEWED` and count as not run. `review.sh` asks for one reviewer per area above `REVIEW_SPLIT_LINES` (1500), and fixes are reviewed too.

Updating: add `UI_PATHS` and, if 1500 does not suit you, `REVIEW_SPLIT_LINES` to your `.gate/config.sh`, and section 4.6 to your `REVIEW.md`. Without `UI_PATHS` the new reviewer is never asked for.

## 0.8.0 - 2026-12-29

- Disable AI commit and pull request attribution by default: Claude Code (`attribution: { commit: "", pr: "" }`), Qwen Code (`general.gitCoAuthor`), Aider (`attribute-*: false`) and `AGENTS.md` section 8 for every other agent (unless the repository explicitly requires it).
- Redesigned installer output: header, sorted file list with status icons and colors (respecting `NO_COLOR` and non-TTY), cleaner agent picker with hints and cursor handling, and a summary with next steps.

## 0.7.0 - 2026-12-29

- `ai-review.py`: omit generated lockfiles (`package-lock.json`, `pnpm-lock.yaml`, `uv.lock`, `Cargo.lock`, `go.sum`, etc.) from diffs and file contents (listing them in the summary), pack smaller changed files first so one huge file cannot crowd out the rest of a pull request, and count the real numbered block size against `MAX_INPUT_CHARS`.
- `review.sh`: apply the default reviewer fallback (`Correctness and regression`, `Security`) in local runs too (not only `--reviewers`), and keep `.github/copilot-instructions.md`, `.github/{instructions,skills,agents}/`, `.cursor/`, `.cursorrules`, `.windsurfrules`, `.clinerules` and `WARP.md` off the fast path.
- `test-guard.sh`: protect Copilot/Cursor/Windsurf/Cline/Warp instructions, `eslint-suppressions.json`, `.eslintignore`, `.prettierignore`, `knip.json`, `clippy.toml`, `rustfmt.toml`, `oxlint` configs, and `[lints]` / `[workspace.lints]` in `Cargo.toml`.
- `config.sh`: include shader and additional source extensions (`wgsl`, `glsl`, `hlsl`, `metal`, `zig`, `ex`, `exs`, `lua`, `scala`) in `CODE_PATHS`.

## 0.6.0 - 2026-12-29

- `review.sh`: optional `cleanup()` hook runs on exit (even on failure) before removing `$scratch`, and `NON_CODE_PATHS` exempts non-code files such as locales from `FAST_MAX_LINES`.
- `config.sh`: narrow `share` in `SECURITY_PATHS` so `shared/` directories no longer trigger a false positive.
- `test.sh`: isolate the gate's own cases from a project's customized `CODE_PATHS`, `SECURITY_PATHS` and `DANGEROUS_CALLS`.
- `test-guard.sh`: protect `.husky/`, `bunfig.toml`, `biome.json`, `.prettierrc*` and `prettier.config.*` by default.
- `adopt-agent-config`: ask whether to keep or remove `gate-checks.yml` when CI already runs the same checks, and offer to consolidate legacy gate scripts.

## 0.5.0 - 2026-12-29

- Templates (`AGENTS.md`, `REVIEW.md`, `.gate/config.sh`) are project-agnostic instead of API-centric.
- `adopt-agent-config` classifies the repository, specializes the rules and reviewer checklists to the project's domain, and asks explicitly about `ai-memory`, the `pre-push` hook and `ai-review.yml`.

## 0.4.1 - 2026-12-29

- The project is now called dotgate. GitHub redirects the old address, so earlier installs keep updating; the file names in your repository do not change.

## 0.4.0 - 2026-12-29

- AI review reads the commits of the event that started it, not whatever the pull request holds by then.
- Cheaper and faster: the diff comes before the reviewer's role, so prompt caches serve it again, and the reviewers after the first run together. A busy provider is retried.
- A new run no longer repeats a comment on the same line, and posts nothing when a reviewed commit has nothing new.
- `agent-gate` checks that `ai-review.py` compiles.
- The README is a short introduction; the details are in `docs/`.

## 0.3.4 - 2026-12-29

- `gate-checks` failed on every run on GitHub, where the runner has no git identity for the snapshot commit.
- The workflows use `actions/checkout@v7`: `v4` runs on a deprecated Node.js.

## 0.3.3 - 2026-12-29

- A manual AI review is named `review (manual)`: started on any branch, for any pull request, it could put a passing `review` on that branch's commit.

## 0.3.2 - 2026-12-29

Manual step: if your required checks guard a branch other than the default one, set the repository variable `GATE_BRANCH` to it.

- A path that is not UTF-8 no longer drops out of the reviewer selection.
- A second pull request from the same commit no longer replaces a failed `guard`, `checks` or `review`: those names are used only for pull requests into the default branch. Drafts are now reviewed.
- The `allow-test-changes` approval is no longer stored in a commit status, which any workflow could write. It counts only for the run started by a person adding the label: add it again after a push, an edit or another label.
- AI review: inline comments on paths with accents or spaces; a misspelled `AI_REVIEW_FAIL_ON` fails; `AGENTS.md` comes from the base branch as it is today.
- A title or description edit no longer skips the AI review job, which would have shown a failed review as passed.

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
