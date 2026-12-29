# dotgate

Ready-made instructions and safety checks for AI coding agents. Copy it into any repository, new or existing.

## What you get

- **One set of rules for every agent.** `AGENTS.md` holds them; Claude Code, Gemini, Aider and the others just point to it.
- **A gate before the push.** Runs your project's checks and blocks removed or skipped tests.
- **The same gate on GitHub.** Pull requests run it again, so it does not depend on the agent behaving.
- **AI review of pull requests** (optional), with the model provider you choose.

## Quick start

**1. Install**, from the root of your repository:

```bash
curl -fsSL https://raw.githubusercontent.com/carvalinh0/dotgate/main/install.sh | bash
```

It asks which agents you use. It never overwrites a file of yours.

**2. Adapt it.** Open your agent in the repository and ask:

> use the adopt-agent-config skill

It fills in your project's commands and paths. Until then, the review fails on purpose.

**3. Turn on the hook**, once per clone:

```bash
git config core.hooksPath .gate/hooks
```

The first push is flagged because it adds the gate itself. Review the files, then run `ALLOW_TEST_CHANGES=1 git push`.

## How it works

| When | What runs | Stops |
|---|---|---|
| Before a push | your checks and the test guard | the push |
| Before a push | the agent follows `REVIEW.md` and calls the reviewers your change needs | nothing by itself |
| On a pull request | the test guard and your checks | the merge, if required on the branch |
| On a pull request, if set up | [AI review](docs/ai-review.md) | only if you ask it to |

## Learn more

| Page | What is in it |
|---|---|
| [Installing and updating](docs/install.md) | choosing agents, updates, the files installed, compatible agents, requirements |
| [The gate](docs/gate.md) | the test guard, required checks and what they do not protect |
| [AI review](docs/ai-review.md) | setup, providers, costs, open-weight models |
| [Recommended tools](docs/tools.md) | memory, sandbox and optional skills for agents |
| [Benchmark](benchmark/README.md) | multilingual code review benchmark (Recall, Precision, F1, F2 and token cost) |
| [Changelog](CHANGELOG.md) | what each release changes and asks of you |
