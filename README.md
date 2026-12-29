# General-AI-Config

A generic AI agent configuration for any repository, new or existing.

## Install

From the root of your repository:

```bash
curl -fsSL https://raw.githubusercontent.com/carvalinh0/General-AI-Config/main/install.sh | bash
```

It installs the latest release. Or pass the path: `... | bash -s -- /path/to/repo`. `REF=<branch or tag>` installs something else, such as `REF=main` for unreleased changes (set it on `bash`, after the pipe).

### Choosing the agents

The installer asks which agents you use that need files of their own: `claude`, `gemini`, `qwen`, `aider`, `continue`. Antigravity, Codex, Copilot, Cursor and the others read `AGENTS.md`, so there is nothing to choose for them.

```
> [x] claude
  [x] gemini
  [ ] qwen
  [ ] aider
  [ ] continue
```

Arrows (or `j`/`k`) move, space or the number checks a box, `a` checks all or none, Enter confirms. All start checked. To skip the question:

```bash
curl -fsSL https://raw.githubusercontent.com/carvalinh0/General-AI-Config/main/install.sh | bash -s -- --agents claude,gemini
```

`all` and `none` work too. The choice is saved in `.gate/agents` and reused on updates. Run again with another list to change it: files of a dropped agent are removed if you have not touched them.

A file of yours is never overwritten: if it already exists and differs, the template's version goes beside it, as `<file>.agent-config-new`.

Then open your agent in the repository and ask it to **use the adopt-agent-config skill**. It fills in the project's commands and paths, merges existing files, and asks before activating the hook:

```bash
git config core.hooksPath .gate/hooks   # once per clone
```

On the first push or pull request that adds the gate, the guard flags the new files themselves. That is expected: review them and run `ALLOW_TEST_CHANGES=1 git push`.

## Update

Run the install command again, then review the diff. `.gate/version` and `.gate/manifest` record what was delivered (commit them). [CHANGELOG.md](CHANGELOG.md) says what each release changes and what it asks of you:

| Your file | Template | Result |
|---|---|---|
| untouched | changed | updated in place |
| changed | unchanged | kept |
| changed | changed | kept, new version in `<file>.agent-config-new` |
| deleted | any | stays deleted |
| untouched | removed | removed |

Ask your agent to use the adopt-agent-config skill to merge the `.agent-config-new` files. An update changes the gate, so the push and the pull request need the same approval as the first one.

A repository installed before the manifest existed gets every differing file as `.agent-config-new` on its first update.

## What gets installed

| File | Role |
|---|---|
| `AGENTS.md` | behavior rules and the "Project" section |
| `REVIEW.md` | verification gate, fast path and reviewer prompts |
| `.gate/config.sh` | the project's checks and paths |
| `.gate/review.sh` | runs the guard and checks, lists the reviewers |
| `.gate/test-guard.sh` | blocks removed or skipped tests and changes to the gate or instructions |
| `.gate/hooks/pre-push` | runs the review before a push |
| `.gate/test.sh` | the gate's own tests |
| `.agents/skills/` | skills: adoption and code cleanup |
| `.claude/`, `GEMINI.md`, `.qwen/`, `.continue/`, `.aider.conf.yml` | pointers to the general files; `.claude/` also holds permissions |
| `.gate/ai-review.py` | the optional AI review of pull requests |
| `.github/workflows/` | test guard, project checks, script linting and AI review in CI |

## Compatibility

| Agent | Instructions | Skills |
|---|---|---|
| Antigravity, Codex, OpenCode | `AGENTS.md` | `.agents/skills/` |
| GitHub Copilot, Devin Desktop (Windsurf), Kiro, Zed, Amp, Roo Code, Warp, Factory Droid | `AGENTS.md` | `.agents/skills/` |
| Claude Code | `.claude/CLAUDE.md` imports `AGENTS.md` | pointers in `.claude/skills/` |
| Cline | `AGENTS.md` | pointers in `.claude/skills/` |
| Gemini CLI | `GEMINI.md` imports `AGENTS.md` | `.agents/skills/` |
| Qwen Code | `.qwen/settings.json` loads `AGENTS.md` | `.agents/skills/` |
| Aider | `.aider.conf.yml` loads `AGENTS.md` | none |
| Junie | `AGENTS.md` | none |
| Continue | `.continue/rules/agents.md` points to `AGENTS.md` (not verified) | none |
| Cursor | `AGENTS.md` (not verified) | not verified |

Without skills, ask the agent to follow `.agents/skills/<name>/SKILL.md`.

Based on each vendor's documentation, not tested with the agents. Another agent joins the same way: one file that points to `AGENTS.md`.

The permissions in `.claude/settings.json` apply to Claude Code only. What applies to every agent is the `pre-push` hook (skippable with `--no-verify`) and CI. On GitHub, CI blocks a merge only if the checks are required on the branch.

## What the guard does not do

The test guard compares file names and text. It catches the careless shortcut of an agent (deleting a test, adding a skip, loosening a config), not someone set on getting around it, and its lists of files and patterns are not complete. It counts test cases, not what they assert: a test emptied of its assertions passes, and only the correctness reviewer can notice. Human review of the pull request is still the real barrier.

## AI review on pull requests (optional)

`.github/workflows/ai-review.yml` runs the reviewers of `REVIEW.md` on each pull request, chosen by the same rules as `review.sh`, and comments on the changed lines. It is off until you set it up, in the repository's Actions settings:

| Setting | Kind | Value |
|---|---|---|
| `AI_REVIEW_PROVIDER` | variable | a name from the table below |
| `AI_REVIEW_API_KEY` | secret | that provider's key |
| `AI_REVIEW_MODEL` | variable | required where there is no default |
| `AI_REVIEW_BASE_URL` | variable | only for `custom`, or another region |
| `AI_REVIEW_FAIL_ON` | variable | `blocker` or `major` to fail the job; unset, it only comments |

| Provider | Default model |
|---|---|
| `anthropic` | `claude-opus-5-6` |
| `openai` | `gpt-6.3-astra` |
| `google` | `gemini-4-carbon` |
| `deepseek` | `deepseek-v4-pro` |
| `zai` (GLM) | `glm-5.4` |
| `moonshot` (Kimi) | `kimi-k3.1-pro` |
| `mistral` | `mistral-large-4-0` |
| `qwen` | `qwen4-max` |
| `openrouter`, `groq` (Llama, Gemma and others) | none |
| `ollama` (self-hosted runner), `custom` (any OpenAI-compatible server) | none |

Model names change; set `AI_REVIEW_MODEL` when a default is retired. The requests were tested against a fake server, not against the providers.

Know before turning it on:

- The diff and the changed files are **sent to the provider**, and every push, and every edit of the pull request's title or description, costs tokens on your key.
- The model sees only the diff, the changed files and `AGENTS.md`, not the callers. It does not replace a human reviewer.
- A pull request can try to talk the model into approving it. Nothing from it is executed and the model has no tools, but treat an empty review as weak evidence.
- Pull requests from forks are not reviewed automatically: a maintainer runs the workflow with the pull request number. That run does not report on the pull request's commit, so a required `review` check keeps a fork pull request waiting for an administrator.
- Required checks do not hold back someone with write access: a workflow on their branch can report a check under any name. Keep a required human review for that.
- The checks are named `guard`, `checks` and `review` only for pull requests into the default branch, so require those names there. If your pull requests go into another branch, set the repository variable `GATE_BRANCH` to it.
- With Ollama, the default context is small; set `OLLAMA_CONTEXT_LENGTH` to 64000 or more on the server.

## Open-weight models

DeepSeek, GLM, Kimi, Llama, Mistral and Gemma work in two places:

- **In the editor or terminal:** through any agent above that lets you choose the model, such as OpenCode, Cline, Aider or Continue. Kimi Code and Mistral Vibe read `AGENTS.md` themselves (not verified in practice). Nothing extra to install.
- **On pull requests:** through `ai-review.yml`, with the providers above.

Smaller models follow long instructions less reliably: the hook and CI checks matter more with them.

## Recommended tools (optional)

Both are by [Fabio Akita](https://github.com/akitaonrails). The template neither installs nor requires them: without them, decisions and lessons live in `AGENTS.md`, `docs/` and `git log`. They are installed per machine, not per repository.

### [ai-memory](https://github.com/akitaonrails/ai-memory): memory across sessions and agents

Linux, macOS and WSL2 (native Windows is experimental). MIT license.

```bash
curl -fsSL https://github.com/akitaonrails/ai-memory/releases/latest/download/install.sh | sh
ai-memory setup    # shows the plan and asks first
```

- A `.ai-memory.toml` at the root is optional. If you create one, commit it; the template ships none because the names are per project.
- The memory is local: a lesson the team needs goes in `AGENTS.md`.

### [ai-jail](https://github.com/akitaonrails/ai-jail): sandbox for the agent

Linux and macOS; on Windows, inside WSL2. GPL-3.0 license. Linux needs `bubblewrap`.

```bash
sudo apt install bubblewrap        # Debian/Ubuntu
cargo install --locked ai-jail     # or the .deb from the release
ai-jail claude                     # the first run reviews the access
```

- The network is off by default. Open it with `--network`, or only some hosts with `--allow-host`.
- Per-project policy lives in `~/.config/ai-jail/`, outside the repository: there is nothing to commit.
- It is not a barrier against hostile code. By default the agent can read and write `~/.claude`, and `--github` and `--docker` grant broad access.
- Inside the jail, `review.sh` may have no network or Docker. The check then fails: run it outside or open the access, without weakening the check.
- To reach ai-memory from a jail with a filtered network there is `--forward-port <server port>` (combination not tested).

## Requirements

bash 4+, git 2.31+, curl, tar, and python3 (only for `package.json` and `pyproject.toml`; 3.11+ for the latter). The workflows are for GitHub Actions; the test guard one takes effect only once it is on the base branch.

Until `checks()` is configured, `review.sh` fails on purpose.
