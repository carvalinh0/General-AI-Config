# dotgate Code Review Benchmark

A reproducible, multilingual benchmark suite for measuring AI code review quality and token efficiency, modeled after [CodeReviewBench (Martian)](https://codereview.withmartian.com/).

## Corpus (30 hard cases across 15 languages/formats)

- **Languages & formats:** TypeScript/React, Python, Go, Rust, Java, C, C#, PHP, Ruby/Rails, Dart/Flutter, Bash, SQL, GraphQL, Protobuf, Dockerfile, GitHub Actions YAML, Terraform/Kubernetes.
- **Bug classes:** concurrency/races, cross-file caller contract breaks (`<callers>`), SSRF, prototype pollution, `javascript:` XSS, path traversal/TOCTOU, SQLi, integer overflow/heap OOB, `@Transactional` self-invocation, `async void`/socket exhaustion, PHP type juggling/unsafe unserialize, Ruby `\A`/`\z` regex bypass, Flutter async `BuildContext`, Bash `rm -rf $var`/`pipefail`, GraphQL IDOR/N+1, Protobuf wire reuse, Terraform/K8s misconfig, cross-tenant cache leaks, payment webhook idempotency and cursor tie skips.
- **Clean precision traps (4 cases, 0 gold bugs):** complex, bug-free mirrors of hard TypeScript, Python/SQL, Go and Rust patterns to catch reviewers that hallucinate false positives.

## Metrics & profiles

- **Recall:** fraction of human-verified gold bugs found.
- **Precision:** fraction of emitted findings that match a distinct gold bug (duplicate comments on the same bug and bogus alerts count as false positives).
- **F1** and **F2:** harmonic mean of precision and recall; **F2** weights recall 2× higher than precision (Martian's primary ranking metric).
- **Profiles (`--profile`):** `strict` (`blocker` only), `core` (`blocker` + `major`), `all` (default).
- **Token efficiency:** input/cached/output tokens, prompt cache hit rate, and **tokens per true bug (TP)**.

## Usage

Validate all 30 cases, severity profiles, leaderboard, and PR export offline (\$0):

```bash
python3 benchmark/run.py --self-test
```

Run live against `.gate/ai-review.py` in parallel with any provider/model:

```bash
AI_REVIEW_PROVIDER=anthropic AI_REVIEW_API_KEY=... AI_REVIEW_MODEL=claude-sonnet-5-5 \
  python3 benchmark/run.py --run --workers 4 --mode bundled --label "dotgate (sonnet)" \
  --save-predictions /tmp/sonnet.json --output /tmp/sonnet.md
```

Compare multiple models, modes (`bundled` vs `split`), or external tools (e.g. CodeRabbit / Claude Code) in a Martian-style leaderboard:

```bash
python3 benchmark/run.py --compare \
  sonnet-bundled=/tmp/sonnet.json \
  opus-bundled=/tmp/opus.json \
  coderabbit=/tmp/coderabbit.json \
  --profile core --output /tmp/leaderboard.md
```

Use `--judge llm` for semantic LLM-as-a-Judge matching instead of the free deterministic `--judge heuristic`:

```bash
JUDGE_PROVIDER=anthropic JUDGE_API_KEY=... JUDGE_MODEL=claude-opus-5-6 \
  python3 benchmark/run.py --predictions /tmp/sonnet.json --judge llm
```

Export all 30 cases as real Git repositories (each checked out on branch `pr` over `main`) to benchmark interactive coding agents or external CLIs:

```bash
python3 benchmark/run.py --export-prs /tmp/dotgate-bench-repos
```
