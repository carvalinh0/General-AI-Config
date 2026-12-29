# Installing and updating

## Options

```bash
curl -fsSL https://raw.githubusercontent.com/carvalinh0/General-AI-Config/main/install.sh | bash -s -- [options] [/path/to/repo]
```

- The latest release is installed. `REF=<branch or tag>` installs something else, such as `REF=main` for unreleased changes (set it on `bash`, after the pipe).
- `--agents claude,gemini` skips the question. `all` and `none` work too.

## Choosing the agents

The installer asks only about agents that need files of their own. Antigravity, Codex, Copilot, Cursor and others read `AGENTS.md`, so there is nothing to choose for them.

```
> [x] claude
  [x] gemini
  [ ] qwen
  [ ] aider
  [ ] continue
```

Arrows (or `j`/`k`) move, space or the number checks a box, `a` checks all or none, Enter confirms. All start checked.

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
| `.gate/test.sh` | the gate's own tests |
| `.gate/ai-review.py` | the optional AI review of pull requests |
| `.github/workflows/` | test guard, project checks, script linting and AI review in CI |
| `.agents/skills/` | skills: adoption and code cleanup |
| `.claude/`, `GEMINI.md`, `.qwen/`, `.continue/`, `.aider.conf.yml` | pointers to the general files; `.claude/` also holds permissions |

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
