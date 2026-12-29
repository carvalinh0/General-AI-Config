# dotgate Code Review Benchmark

A reproducible, multilingual benchmark suite for measuring AI code review quality and token efficiency, modeled after [CodeReviewBench (Martian)](https://codereview.withmartian.com/).

## Metrics

- **Recall:** fraction of human-verified gold bugs found.
- **Precision:** fraction of emitted findings that match a distinct gold bug (duplicate comments on the same bug and bogus alerts count as false positives).
- **F1** and **F2:** harmonic mean of precision and recall; **F2** weights recall 2× higher than precision (missing a real production bug costs more than dismissing a false alarm).
- **Clean-PR false positives:** findings emitted on complex, intentionally bug-free trap PRs.
- **Token efficiency:** total input, cached, and output tokens, prompt cache hit rate, and **tokens per true bug (TP)**.

## Usage

Validate every case and test the scorer offline (\$0):

```bash
python3 benchmark/run.py --self-test
```

Run live against `.gate/ai-review.py` with any configured provider/model:

```bash
AI_REVIEW_PROVIDER=anthropic AI_REVIEW_API_KEY=... AI_REVIEW_MODEL=claude-sonnet-5-5 \
  python3 benchmark/run.py --run --mode bundled --label "dotgate (sonnet, bundled)" \
  --save-predictions /tmp/bench-sonnet.json --output /tmp/bench-sonnet.md
```

Compare `bundled` vs `split`, or compare models/tools by re-scoring saved predictions (with either the free deterministic `--judge heuristic` or semantic `--judge llm`):

```bash
python3 benchmark/run.py --predictions /tmp/bench-sonnet.json --judge heuristic
JUDGE_PROVIDER=anthropic JUDGE_API_KEY=... JUDGE_MODEL=claude-opus-5-6 \
  python3 benchmark/run.py --predictions /tmp/bench-sonnet.json --judge llm
```

## Case format

Each file in `benchmark/cases/*.json` defines a realistic multi-file repository (`base_files` → `head_files`) including callers outside the diff, plus `gold_bugs` (or `[]` for clean precision-trap cases).
