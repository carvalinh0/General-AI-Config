# AI review on pull requests (optional)

`.github/workflows/ai-review.yml` runs the reviewers of `REVIEW.md` on each pull request, chosen by the same rules as `review.sh`, and comments on the changed lines.

## Setup

It is off until you set these in the repository's Actions settings:

| Setting | Kind | Value |
|---|---|---|
| `AI_REVIEW_PROVIDER` | variable | a name from the table below |
| `AI_REVIEW_API_KEY` | secret | that provider's key |
| `AI_REVIEW_MODEL` | variable | required where there is no default |
| `AI_REVIEW_BASE_URL` | variable | only for `custom`, or another region |
| `AI_REVIEW_FAIL_ON` | variable | `blocker` or `major` to fail the job; unset, it only comments |
| `AI_REVIEW_MODE` | variable | `bundled` (default, max 2 calls: General + optional Security) or `split` (one call per role) |

## Providers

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

With Ollama the default context is small: set `OLLAMA_CONTEXT_LENGTH` to 64000 or more on the server.

## Before turning it on

- The diff and the changed files are **sent to the provider**.
- **Cost & telemetry:** by default (`AI_REVIEW_MODE=bundled`), all non-security roles run in one General call and Security stays isolated as a second call when triggered (at most 2 calls per pull request). Large edited files send focused numbered excerpts (header + context windows around changed hunks) instead of thousands of untouched lines. When `AI_REVIEW_FAIL_ON` is unset, editing the pull request title or description skips calling the model completely, and follow-up pushes run an incremental review of only the new commits. Each review reports token and cache usage (`Usage: ...`) in the summary (and in JSON stdout when run locally without `PR_NUMBER`).
- **Comments:** duplicate findings on the same line across tracks are deduplicated; one already made on a line is not repeated (repeats are folded into the summary).
- **Context & limits:** the model sees the diff, changed-file context, deterministic `<callers>` references outside the diff (via `git grep` on modified symbols), and `AGENTS.md`. It does not execute code or replace a human reviewer.
- A pull request can try to talk the model into approving it. Nothing from it is executed and the model has no tools, but treat an empty review as weak evidence.
- **Forks** are not reviewed automatically: a maintainer runs the workflow with the pull request number. That run does not report on the pull request, so a required `review` check keeps it waiting for an administrator.

## Open-weight models

DeepSeek, GLM, Kimi, Llama, Mistral and Gemma work in two places:

- **In the editor or terminal:** through any agent that lets you choose the model, such as OpenCode, Cline, Aider or Continue. Kimi Code and Mistral Vibe read `AGENTS.md` themselves (not verified in practice). Nothing extra to install.
- **On pull requests:** with the providers above.

Smaller models follow long instructions less reliably: the hook and CI checks matter more with them.
