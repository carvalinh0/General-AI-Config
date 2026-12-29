# Installing and updating

## Options

```bash
curl -fsSL https://raw.githubusercontent.com/carvalinh0/dotgate/main/install.sh | bash -s -- [options] [/path/to/repo]
```

- The latest release is installed. `REF=<branch or tag>` installs something else, such as `REF=main` for unreleased changes (set it on `bash`, after the pipe).
- `--agents claude,gemini` skips the agent prompt. `all` and `none` work too.
- `--subagent <agent>:<general|security|reader>:<model>[:<effort>]` sets the model and effort for native read-only subagents (`claude`, `opencode`, `cursor`). Repeatable.
- `--configure-subagents` re-prompts for subagent models and effort on an update.
- Set `CI=true` or `NONINTERACTIVE=1` to skip all interactive prompts.

## Choosing the agents

The installer asks about agents that need config or subagent files of their own. Antigravity, Codex, Copilot and others read `AGENTS.md` automatically.

```
❯ [x] claude     CLAUDE.md, permissions, skills, subagents
  [x] gemini     GEMINI.md
  [ ] qwen       .qwen/settings.json
  [ ] aider      .aider.conf.yml
  [ ] continue   .continue/rules/agents.md
  [ ] cursor     .cursor/agents/ subagents
  [ ] opencode   .opencode/agents/ subagents
```

Arrows (or `j`/`k`) move, space or the number checks a box, `a` checks all or none, Enter confirms. All start checked.

For each selected provider that supports native subagents (`claude`, `opencode`, `cursor`), the installer also lets you pick the **model** and **effort** level for `dotgate-reviewer` (General / incremental fixes), `dotgate-security-reviewer` (Security), and `dotgate-reader` (low-cost bulk reader for large files), saving your choices in `.gate/subagents` so updates preserve them without conflicts.

The choice is saved in `.gate/agents` and reused on updates. Run again with another list to change it: files of a dropped agent are removed if you have not touched them.

## Updating

Run the install command again, then review the diff.

| Your file | Template | Result |
|---|---|---|
| untouched | changed | updated in place |
| changed | unchanged | kept |
| changed | changed | kept, new version in `<file>.agent-config-new` |
| deleted | any | stays deleted |
| untouched | removed | removed |

- Ask your agent to use the adopt-agent-config skill to merge the `.agent-config-new` files.
- An update changes the gate, so the push and the pull request need the same approval as the first install.
- Commit `.gate/version` and `.gate/manifest`: they record what was delivered. A repository installed before the manifest existed gets every differing file as `.agent-config-new` on its first update.

## What gets installed

| File | Role |
|---|---|
| `AGENTS.md` | behavior rules and the "Project" section |
| `REVIEW.md` | verification gate, fast path and reviewer prompts |
| `.gate/config.sh` | your project's checks and paths |
| `.gate/review.sh` | runs the guard and checks, lists the reviewers |
| `.gate/test-guard.sh` | blocks removed or skipped tests and changes to the gate or instructions |
| `.gate/hooks/pre-push` | runs the review before a push |
| `.gate/hooks/shunt.py` | Claude Code `PreToolUse` hook: blocks unbounded large-file/lockfile reads (redirecting to `dotgate-reader`) and `--no-verify` |
| `.gate/test.sh` | the gate's own tests |
| `.gate/ai-review.py` | the optional AI review of pull requests |
| `.gate/approval.sh` | verifies human approval of `allow-test-changes` in CI |
| `.github/workflows/` | test guard, project checks, script linting and AI review in CI |
| `.agents/skills/` | skills: adoption, on-demand `/review` (with autofix) and code cleanup |
| `.claude/`, `GEMINI.md`, `.qwen/`, `.continue/`, `.aider.conf.yml`, `.cursor/`, `.opencode/` | agent pointers, permissions, skill pointers and read-only review subagents |

## Compatible agents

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

This is based on each vendor's documentation, not tested with the agents. Without skills, ask the agent to follow `.agents/skills/<name>/SKILL.md`. Another agent joins the same way: one file that points to `AGENTS.md`.

## Requirements

bash 4+, git 2.31+, curl, tar, and python3 (only for `package.json` and `pyproject.toml`; 3.11+ for the latter). The workflows are for GitHub Actions.
