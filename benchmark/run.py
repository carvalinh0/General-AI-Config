#!/usr/bin/env python3
"""Code review benchmark harness for dotgate (inspired by CodeReviewBench / Martian).

Measures Recall, Precision, F1, F2 (2x recall weight), clean-PR false-positive
rate, and token efficiency (total tokens, cache hit %, tokens per true bug)
across curated multi-file, multilingual hard review cases.

Usage:
  # Validate all cases, profiles, leaderboard, and PR export offline ($0)
  python3 benchmark/run.py --self-test

  # Run live against ai-review.py in parallel using your configured provider/model
  AI_REVIEW_PROVIDER=anthropic AI_REVIEW_API_KEY=... AI_REVIEW_MODEL=... \
    python3 benchmark/run.py --run --workers 4 --mode bundled \
    --save-predictions results/sonnet.json --output results/sonnet.md

  # Compare multiple models/tools side-by-side (Martian-style leaderboard)
  python3 benchmark/run.py --compare sonnet=results/sonnet.json opus=results/opus.json coderabbit=results/cr.json

  # Export benchmark cases as real Git repos to test interactive agents or CodeRabbit CLI
  python3 benchmark/run.py --export-prs /tmp/dotgate-bench-repos
"""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CASES_DIR = os.path.join(ROOT, "benchmark", "cases")
TEMPLATE_DIR = os.path.join(ROOT, "template")

PROFILES = {
    "strict": frozenset({"blocker"}),
    "core": frozenset({"blocker", "major"}),
    "all": frozenset({"blocker", "major", "minor"}),
}

JUDGE_SYSTEM = """You are a strict code review benchmark judge.
Given a list of human-verified GOLD BUGS and a list of PREDICTED FINDINGS for a
pull request, determine which predicted findings genuinely identify which gold bug.

Rules:
- A predicted finding matches a gold bug ONLY if it identifies the same
  underlying defect in the same file/component (do not match vague or unrelated comments).
- Each gold bug may be matched at most once: if multiple predicted findings
  describe the same gold bug, match ONLY the single best predicted finding index
  and leave the duplicates unmatched (they count as false positives).
- Predictions that do not match any gold bug remain unmatched.

Respond with ONLY one JSON object:
{"matches": [{"gold_id": "bug-1", "prediction_index": 0, "reason": "short reason"}]}"""


def sh(*args, cwd):
    res = subprocess.run(args, cwd=cwd, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"command {args} failed: {res.stderr.strip()}")
    return res.stdout.strip()


def load_cases(selected=None):
    paths = sorted(glob.glob(os.path.join(CASES_DIR, "*.json")))
    if not paths:
        raise RuntimeError(f"No benchmark cases found in {CASES_DIR}")
    cases = []
    for path in paths:
        with open(path, encoding="utf-8") as fh:
            case = json.load(fh)
        for key in ("id", "language", "difficulty", "category", "description", "base_files", "head_files", "gold_bugs"):
            if key not in case:
                raise ValueError(f"{path}: missing required key '{key}'")
        if selected and case["id"] not in selected:
            continue
        cases.append(case)
    if selected and not cases:
        raise RuntimeError(f"No cases matched filter: {', '.join(sorted(selected))}")
    return cases


def build_case_repo(case, repo_dir, checkout_pr=False):
    shutil.copytree(TEMPLATE_DIR, repo_dir, dirs_exist_ok=True)
    # Keep checks() as a no-op so review.sh focuses purely on reviewer routing.
    cfg_path = os.path.join(repo_dir, ".gate", "config.sh")
    with open(cfg_path, "a", encoding="utf-8") as fh:
        fh.write("\nchecks() { :; }\n")
    sh("git", "init", "-q", "-b", "main", cwd=repo_dir)
    sh("git", "config", "user.email", "bench@dotgate.local", cwd=repo_dir)
    sh("git", "config", "user.name", "dotgate-bench", cwd=repo_dir)

    def write_files(mapping):
        for rel, content in mapping.items():
            full = os.path.join(repo_dir, rel)
            if content is None:
                if os.path.exists(full):
                    os.remove(full)
                continue
            os.makedirs(os.path.dirname(full), exist_ok=True)
            with open(full, "w", encoding="utf-8") as fh:
                fh.write(content)

    write_files(case["base_files"])
    sh("git", "add", "-A", cwd=repo_dir)
    sh("git", "commit", "-qm", "base", cwd=repo_dir)
    base_sha = sh("git", "rev-parse", "HEAD", cwd=repo_dir)

    sh("git", "checkout", "-qb", "pr", cwd=repo_dir)
    write_files(case["head_files"])
    sh("git", "add", "-A", cwd=repo_dir)
    sh("git", "commit", "-qm", case["description"], cwd=repo_dir)
    head_sha = sh("git", "rev-parse", "HEAD", cwd=repo_dir)

    if not checkout_pr:
        sh("git", "checkout", "-q", "main", cwd=repo_dir)
    return base_sha, head_sha


def export_prs(cases, out_dir):
    os.makedirs(out_dir, exist_ok=True)
    manifest = []
    for case in cases:
        repo_dir = os.path.join(out_dir, case["id"])
        if os.path.exists(repo_dir):
            shutil.rmtree(repo_dir)
        base_sha, head_sha = build_case_repo(case, repo_dir, checkout_pr=True)
        manifest.append({
            "id": case["id"],
            "language": case["language"],
            "category": case["category"],
            "difficulty": case["difficulty"],
            "path": repo_dir,
            "base_branch": "main",
            "pr_branch": "pr",
            "base_sha": base_sha,
            "head_sha": head_sha,
        })
    manifest_path = os.path.join(out_dir, "manifest.json")
    with open(manifest_path, "w", encoding="utf-8") as fh:
        json.dump(manifest, fh, indent=2)
    return manifest_path


def run_case_live(case, mode="bundled", env_extra=None):
    with tempfile.TemporaryDirectory(prefix=f"dotgate-bench-{case['id']}-") as repo_dir:
        base_sha, head_sha = build_case_repo(case, repo_dir)
        env = dict(os.environ)
        env.pop("PR_NUMBER", None)
        env["AI_REVIEW_MODE"] = mode
        if env_extra:
            env.update(env_extra)
        started = time.monotonic()
        res = subprocess.run(
            [sys.executable, "-I", ".gate/ai-review.py", base_sha, head_sha],
            cwd=repo_dir, env=env, capture_output=True, text=True,
        )
        elapsed = round(time.monotonic() - started, 2)
        if res.returncode != 0:
            return {
                "case_id": case["id"],
                "error": (res.stderr or res.stdout).strip(),
                "findings": [],
                "usage": {},
                "elapsed_s": elapsed,
            }
        stdout = res.stdout.strip()
        if not stdout or stdout.startswith("No reviewer required"):
            return {
                "case_id": case["id"],
                "findings": [],
                "usage": {"calls": 0, "input_tokens": 0, "cached_tokens": 0, "output_tokens": 0},
                "elapsed_s": elapsed,
            }
        data = json.loads(stdout)
        return {
            "case_id": case["id"],
            "findings": data.get("findings", []),
            "usage": data.get("usage", {}),
            "elapsed_s": elapsed,
        }


def norm_path(path):
    return str(path or "").lstrip("./").replace("\\", "/")


def heuristic_match(gold_bugs, findings, line_tolerance=8):
    """Deterministic matcher: same file, line within tolerance, keyword hit.

    Each gold bug matches at most one finding; duplicate findings on the same
    gold bug remain unmatched and penalize precision (same rule as Martian).
    """
    used_preds = set()
    matched = []
    for bug in gold_bugs:
        bug_file = norm_path(bug["file"])
        lo, hi = bug["lines"]
        keywords = [kw.lower() for kw in bug.get("match_any", [])]
        best_idx = None
        best_score = -1
        for idx, pred in enumerate(findings):
            if idx in used_preds:
                continue
            if norm_path(pred.get("file")) != bug_file:
                continue
            line = pred.get("line")
            if isinstance(line, int):
                if not (lo - line_tolerance <= line <= hi + line_tolerance):
                    continue
            text = f"{pred.get('title', '')} {pred.get('scenario', '')}".lower()
            hits = sum(1 for kw in keywords if kw in text)
            if keywords and hits == 0:
                continue
            score = hits * 10 + (5 if isinstance(line, int) and lo <= line <= hi else 0)
            if score > best_score:
                best_score = score
                best_idx = idx
        if best_idx is not None:
            used_preds.add(best_idx)
            matched.append({"gold_id": bug["id"], "prediction_index": best_idx})
    return matched


def llm_judge_match(case_id, gold_bugs, findings):
    """Semantic LLM-as-a-Judge matching (optional, requires JUDGE_* env vars)."""
    if not gold_bugs or not findings:
        return []
    provider = os.environ.get("JUDGE_PROVIDER") or os.environ.get("AI_REVIEW_PROVIDER", "openai")
    api_key = os.environ.get("JUDGE_API_KEY") or os.environ.get("AI_REVIEW_API_KEY", "")
    model = os.environ.get("JUDGE_MODEL") or os.environ.get("AI_REVIEW_MODEL", "")
    base_url = (os.environ.get("JUDGE_BASE_URL") or os.environ.get("AI_REVIEW_BASE_URL") or "").rstrip("/")
    if not api_key or not model:
        raise RuntimeError("LLM judge requires JUDGE_API_KEY and JUDGE_MODEL (or AI_REVIEW_* fallback)")
    if not base_url:
        base_url = "https://api.anthropic.com/v1" if provider == "anthropic" else "https://api.openai.com/v1"

    user_msg = json.dumps({
        "case": case_id,
        "gold_bugs": [
            {"id": b["id"], "file": b["file"], "lines": b["lines"], "severity": b["severity"], "summary": b["summary"]}
            for b in gold_bugs
        ],
        "predictions": [
            {"index": i, "file": f.get("file"), "line": f.get("line"), "severity": f.get("severity"),
             "title": f.get("title"), "scenario": f.get("scenario")}
            for i, f in enumerate(findings)
        ],
    }, indent=2)

    if provider == "anthropic":
        url = f"{base_url}/messages"
        payload = {"model": model, "max_tokens": 2048, "system": JUDGE_SYSTEM,
                   "messages": [{"role": "user", "content": user_msg}]}
        headers = {"content-type": "application/json", "x-api-key": api_key, "anthropic-version": "2026-10-21"}
    else:
        url = f"{base_url}/chat/completions"
        payload = {"model": model, "messages": [{"role": "system", "content": JUDGE_SYSTEM},
                                                {"role": "user", "content": user_msg}]}
        headers = {"content-type": "application/json", "authorization": f"Bearer {api_key}"}

    req = urllib.request.Request(url, data=json.dumps(payload).encode(), headers=headers)
    with urllib.request.urlopen(req, timeout=180) as resp:
        raw = json.load(resp)
    if provider == "anthropic":
        text = "".join(b.get("text", "") for b in raw.get("content", []) if b.get("type") == "text")
    else:
        text = raw["choices"][0]["message"]["content"]
    text = re.sub(r"<think>.*?</think>", "", text, flags=re.S)
    decoder = json.JSONDecoder()
    for m in reversed(list(re.finditer(r"\{", text))):
        try:
            parsed, _ = decoder.raw_decode(text[m.start():])
        except ValueError:
            continue
        if isinstance(parsed, dict) and isinstance(parsed.get("matches"), list):
            valid_golds = {b["id"] for b in gold_bugs}
            seen_gold, seen_pred, clean = set(), set(), []
            for item in parsed["matches"]:
                gid = item.get("gold_id")
                pidx = item.get("prediction_index")
                if gid in valid_golds and isinstance(pidx, int) and 0 <= pidx < len(findings):
                    if gid not in seen_gold and pidx not in seen_pred:
                        seen_gold.add(gid)
                        seen_pred.add(pidx)
                        clean.append({"gold_id": gid, "prediction_index": pidx})
            return clean
    raise RuntimeError(f"Judge response contained no matches object: {text[:300]}")


def f_beta(precision, recall, beta=1.0):
    if precision == 0.0 and recall == 0.0:
        return 0.0
    b2 = beta * beta
    return (1.0 + b2) * precision * recall / (b2 * precision + recall)


def evaluate(cases, pred_map, judge="heuristic", profile="all", line_tolerance=8):
    allowed_sev = PROFILES[profile]
    rows = []
    totals = {
        "tp": 0, "fp": 0, "fn": 0, "gold": 0, "preds": 0,
        "clean_cases": 0, "clean_fp": 0, "errors": 0,
        "calls": 0, "input_tokens": 0, "cached_tokens": 0, "output_tokens": 0,
    }
    by_lang = {}
    by_cat = {}

    for case in cases:
        entry = pred_map.get(case["id"], {"findings": [], "usage": {}})
        raw_findings = entry.get("findings", [])
        findings = [
            f for f in raw_findings
            if str(f.get("severity", "major")).strip().lower() in allowed_sev
        ]
        usage = entry.get("usage", {})
        if entry.get("error"):
            totals["errors"] += 1
        gold = [b for b in case["gold_bugs"] if b["severity"] in allowed_sev]
        matches = (
            llm_judge_match(case["id"], gold, findings)
            if judge == "llm"
            else heuristic_match(gold, findings, line_tolerance)
        )
        tp = len(matches)
        fp = max(0, len(findings) - tp)
        fn = max(0, len(gold) - tp)
        is_clean = len(case["gold_bugs"]) == 0

        totals["tp"] += tp
        totals["fp"] += fp
        totals["fn"] += fn
        totals["gold"] += len(gold)
        totals["preds"] += len(findings)
        if is_clean:
            totals["clean_cases"] += 1
            totals["clean_fp"] += fp
        for k in ("calls", "input_tokens", "cached_tokens", "output_tokens"):
            totals[k] += int(usage.get(k) or 0)

        for bucket_map, key in ((by_lang, case["language"]), (by_cat, case["category"])):
            b = bucket_map.setdefault(key, {"tp": 0, "fp": 0, "fn": 0, "gold": 0, "cases": 0})
            b["tp"] += tp
            b["fp"] += fp
            b["fn"] += fn
            b["gold"] += len(gold)
            b["cases"] += 1

        rows.append({
            "id": case["id"],
            "language": case["language"],
            "category": case["category"],
            "difficulty": case["difficulty"],
            "gold": len(gold),
            "preds": len(findings),
            "tp": tp,
            "fp": fp,
            "fn": fn,
            "tokens": int(usage.get("input_tokens") or 0) + int(usage.get("output_tokens") or 0),
            "error": entry.get("error", ""),
        })

    precision = totals["tp"] / (totals["tp"] + totals["fp"]) if (totals["tp"] + totals["fp"]) else 1.0
    recall = totals["tp"] / totals["gold"] if totals["gold"] else 1.0
    f1 = f_beta(precision, recall, 1.0)
    f2 = f_beta(precision, recall, 2.0)
    total_tokens = totals["input_tokens"] + totals["output_tokens"]
    cache_rate = (totals["cached_tokens"] / totals["input_tokens"]) if totals["input_tokens"] else 0.0
    tokens_per_tp = (total_tokens / totals["tp"]) if totals["tp"] else 0.0

    summary = {
        **totals,
        "profile": profile,
        "cases": len(cases),
        "precision": round(precision, 4),
        "recall": round(recall, 4),
        "f1": round(f1, 4),
        "f2": round(f2, 4),
        "total_tokens": total_tokens,
        "cache_hit_rate": round(cache_rate, 4),
        "tokens_per_tp": round(tokens_per_tp, 1),
    }
    return {"summary": summary, "by_language": by_lang, "by_category": by_cat, "cases": rows}


def render_markdown(report, label="dotgate"):
    s = report["summary"]
    lines = [
        f"# Code Review Benchmark Report — {label} (profile: `{s['profile']}`)",
        "",
        "## Overall (CodeReviewBench / Martian metrics)",
        "",
        "| Metric | Value |",
        "|---|---|",
        f"| Cases | {s['cases']} ({s['gold']} gold bugs, {s['clean_cases']} clean trap cases) |",
        f"| TP / FP / FN | {s['tp']} / {s['fp']} / {s['fn']} |",
        f"| **Recall** | **{s['recall'] * 100:.1f}%** |",
        f"| **Precision** | **{s['precision'] * 100:.1f}%** |",
        f"| **F1** | **{s['f1'] * 100:.1f}%** |",
        f"| **F2 (2x recall weight)** | **{s['f2'] * 100:.1f}%** |",
        f"| Clean-PR false positives | {s['clean_fp']} across {s['clean_cases']} clean cases |",
        f"| Tokens (in / cached / out) | {s['input_tokens']:,} / {s['cached_tokens']:,} ({s['cache_hit_rate'] * 100:.1f}%) / {s['output_tokens']:,} |",
        f"| Tokens per true bug (TP) | {s['tokens_per_tp']:,.0f} |" if s["tp"] else "| Tokens per true bug (TP) | n/a |",
        "",
        "## By language",
        "",
        "| Language | Cases | Gold | TP | FP | Recall | Precision | F2 |",
        "|---|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for lang, b in sorted(report["by_language"].items()):
        p = b["tp"] / (b["tp"] + b["fp"]) if (b["tp"] + b["fp"]) else 1.0
        r = b["tp"] / b["gold"] if b["gold"] else 1.0
        lines.append(f"| {lang} | {b['cases']} | {b['gold']} | {b['tp']} | {b['fp']} | {r*100:.0f}% | {p*100:.0f}% | {f_beta(p, r, 2.0)*100:.0f}% |")

    lines += [
        "",
        "## By category",
        "",
        "| Category | Cases | Gold | TP | FP | Recall | Precision | F2 |",
        "|---|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for cat, b in sorted(report["by_category"].items()):
        p = b["tp"] / (b["tp"] + b["fp"]) if (b["tp"] + b["fp"]) else 1.0
        r = b["tp"] / b["gold"] if b["gold"] else 1.0
        lines.append(f"| {cat} | {b['cases']} | {b['gold']} | {b['tp']} | {b['fp']} | {r*100:.0f}% | {p*100:.0f}% | {f_beta(p, r, 2.0)*100:.0f}% |")

    lines += [
        "",
        "## Per case",
        "",
        "| Case | Lang | Category | Gold | Pred | TP | FP | FN | Tokens |",
        "|---|---|---|---:|---:|---:|---:|---:|---:|",
    ]
    for row in report["cases"]:
        err_one = row["error"].replace("\n", " ").replace("|", "/")
        status = f"ERR: {err_one[:60]}" if row["error"] else str(row["tokens"])
        lines.append(
            f"| `{row['id']}` | {row['language']} | {row['category']} | {row['gold']} | {row['preds']} | {row['tp']} | {row['fp']} | {row['fn']} | {status} |"
        )
    return "\n".join(lines) + "\n"


def render_leaderboard(entries, profile="all"):
    """Side-by-side Martian-style leaderboard sorted by F2 desc, Tokens/TP asc."""
    ranked = sorted(
        entries,
        key=lambda item: (-item[1]["summary"]["f2"], -item[1]["summary"]["f1"], item[1]["summary"]["tokens_per_tp"] or 1e18),
    )
    lines = [
        f"# Code Review Leaderboard (profile: `{profile}`)",
        "",
        "| Rank | Model / Tool | Recall | Precision | F1 | **F2** | Clean FP | Tokens | Cache % | Tokens / TP |",
        "|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for rank, (label, rep) in enumerate(ranked, 1):
        s = rep["summary"]
        tpt = f"{s['tokens_per_tp']:,.0f}" if s["tp"] else "n/a"
        lines.append(
            f"| {rank} | **{label}** | {s['recall']*100:.1f}% | {s['precision']*100:.1f}% | "
            f"{s['f1']*100:.1f}% | **{s['f2']*100:.1f}%** | {s['clean_fp']}/{s['clean_cases']} | "
            f"{s['total_tokens']:,} | {s['cache_hit_rate']*100:.0f}% | {tpt} |"
        )

    langs = sorted({lang for _, rep in ranked for lang in rep["by_language"]})
    lines += ["", "## F2 by language", "", "| Language | " + " | ".join(lbl for lbl, _ in ranked) + " |"]
    lines.append("|---|" + "---:|" * len(ranked))
    for lang in langs:
        cells = []
        for _, rep in ranked:
            b = rep["by_language"].get(lang)
            if not b:
                cells.append("—")
                continue
            p = b["tp"] / (b["tp"] + b["fp"]) if (b["tp"] + b["fp"]) else 1.0
            r = b["tp"] / b["gold"] if b["gold"] else 1.0
            cells.append(f"{f_beta(p, r, 2.0)*100:.0f}%")
        lines.append(f"| {lang} | " + " | ".join(cells) + " |")
    return "\n".join(lines) + "\n"


def self_test():
    """Verify every case builds a valid Git PR, routes reviewers, and scores accurately."""
    cases = load_cases()
    print(f"Validating {len(cases)} benchmark cases...")
    perfect = {}
    noisy = {}
    empty = {}
    seen_ids = set()
    for case in cases:
        if case["id"] in seen_ids:
            raise AssertionError(f"Duplicate case id: {case['id']}")
        seen_ids.add(case["id"])
        with tempfile.TemporaryDirectory(prefix="dotgate-selftest-") as repo_dir:
            base_sha, head_sha = build_case_repo(case, repo_dir)
            diff = sh("git", "diff", "--stat", base_sha, head_sha, cwd=repo_dir)
            if not diff:
                raise AssertionError(f"{case['id']}: produced an empty diff")
            rev = subprocess.run(
                ["bash", ".gate/review.sh", "--reviewers", base_sha, head_sha],
                cwd=repo_dir, capture_output=True, text=True,
            )
            if rev.returncode != 0 or not rev.stdout.strip():
                raise AssertionError(f"{case['id']}: review.sh --reviewers returned empty/error: {rev.stderr}")
            for bug in case["gold_bugs"]:
                if bug["severity"] not in PROFILES["all"]:
                    raise AssertionError(f"{case['id']}/{bug['id']}: invalid severity {bug['severity']}")
                content = sh("git", "show", f"{head_sha}:{bug['file']}", cwd=repo_dir)
                nlines = len(content.splitlines())
                lo, hi = bug["lines"]
                if not (1 <= lo <= hi <= nlines):
                    raise AssertionError(f"{case['id']}/{bug['id']}: line range {bug['lines']} outside 1..{nlines}")
                if not bug.get("match_any"):
                    raise AssertionError(f"{case['id']}/{bug['id']}: missing match_any keywords")

        perfect[case["id"]] = {
            "findings": [
                {
                    "severity": b["severity"],
                    "file": b["file"],
                    "line": b["lines"][0],
                    "title": b["summary"],
                    "scenario": " ".join(b["match_any"][:2]),
                }
                for b in case["gold_bugs"]
            ],
            "usage": {"calls": 1, "input_tokens": 1000, "cached_tokens": 500, "output_tokens": 200},
        }
        noisy[case["id"]] = {
            "findings": perfect[case["id"]]["findings"] + [
                {"severity": "blocker", "file": "nonexistent.txt", "line": 1, "title": "bogus", "scenario": "noise"}
            ],
            "usage": {"calls": 2, "input_tokens": 2000, "cached_tokens": 0, "output_tokens": 400},
        }
        empty[case["id"]] = {"findings": [], "usage": {"calls": 1, "input_tokens": 500, "cached_tokens": 0, "output_tokens": 50}}

    for prof in ("all", "core", "strict"):
        r_perf = evaluate(cases, perfect, profile=prof)
        assert r_perf["summary"]["recall"] == 1.0, (prof, r_perf["summary"])
        assert r_perf["summary"]["precision"] == 1.0, (prof, r_perf["summary"])
        assert r_perf["summary"]["f2"] == 1.0, (prof, r_perf["summary"])
        assert r_perf["summary"]["clean_fp"] == 0, (prof, r_perf["summary"])

    r_all = evaluate(cases, perfect, profile="all")
    r_strict = evaluate(cases, perfect, profile="strict")
    assert 0 < r_strict["summary"]["gold"] < r_all["summary"]["gold"], "strict profile should filter non-blockers"

    r_noisy = evaluate(cases, noisy)
    assert r_noisy["summary"]["recall"] == 1.0
    assert r_noisy["summary"]["precision"] < 1.0
    assert r_noisy["summary"]["clean_fp"] == r_noisy["summary"]["clean_cases"]

    r_empty = evaluate(cases, empty)
    assert r_empty["summary"]["recall"] == 0.0

    lb = render_leaderboard([("noisy", r_noisy), ("perfect", r_all), ("empty", r_empty)])
    assert "| 1 | **perfect**" in lb and "| 3 | **empty**" in lb

    with tempfile.TemporaryDirectory(prefix="dotgate-export-") as exp_dir:
        mpath = export_prs(cases[:2], exp_dir)
        with open(mpath, encoding="utf-8") as fh:
            manifest = json.load(fh)
        assert len(manifest) == 2 and os.path.isdir(manifest[0]["path"])

    langs = sorted({c["language"] for c in cases})
    print(f"ok   all {len(cases)} cases valid across {len(langs)} languages ({', '.join(langs)}); "
          f"{r_all['summary']['gold']} gold bugs ({r_strict['summary']['gold']} blockers), "
          f"{r_all['summary']['clean_cases']} clean traps; scorer, profiles, leaderboard & export verified.")
    return 0


def parse_compare_arg(spec):
    if "=" in spec:
        label, path = spec.split("=", 1)
        return label, path
    return os.path.splitext(os.path.basename(spec))[0], spec


def main():
    parser = argparse.ArgumentParser(description="dotgate Code Review Benchmark (Martian-style)")
    parser.add_argument("--self-test", action="store_true", help="Validate all cases and scorer offline ($0)")
    parser.add_argument("--run", action="store_true", help="Run ai-review.py live across benchmark cases")
    parser.add_argument("--predictions", help="Path to saved predictions JSON to score")
    parser.add_argument("--compare", nargs="+", help="Compare multiple prediction files ([label=]path.json ...)")
    parser.add_argument("--export-prs", help="Export cases as real Git repos to this directory")
    parser.add_argument("--save-predictions", help="Write raw predictions JSON to this path")
    parser.add_argument("--output", help="Write Markdown report/leaderboard to this path")
    parser.add_argument("--json-report", help="Write full JSON report to this path")
    parser.add_argument("--cases", help="Comma-separated case IDs to run")
    parser.add_argument("--mode", default="bundled", choices=("bundled", "split"), help="ai-review.py mode")
    parser.add_argument("--profile", default="all", choices=("strict", "core", "all"), help="Severity profile")
    parser.add_argument("--judge", default="heuristic", choices=("heuristic", "llm"), help="Matching method")
    parser.add_argument("--workers", type=int, default=4, help="Parallel workers for --run (default: 4)")
    parser.add_argument("--label", default="dotgate", help="Label shown in the report title")
    args = parser.parse_args()

    if args.self_test:
        return self_test()

    selected = set(args.cases.split(",")) if args.cases else None
    cases = load_cases(selected)

    if args.export_prs:
        mpath = export_prs(cases, args.export_prs)
        print(f"Exported {len(cases)} benchmark repos to {args.export_prs} (manifest: {mpath})")
        return 0

    if args.compare:
        entries = []
        for spec in args.compare:
            label, path = parse_compare_arg(spec)
            with open(path, encoding="utf-8") as fh:
                pred_map = json.load(fh)
            entries.append((label, evaluate(cases, pred_map, judge=args.judge, profile=args.profile)))
        md = render_leaderboard(entries, profile=args.profile)
        if args.output:
            os.makedirs(os.path.dirname(os.path.abspath(args.output)), exist_ok=True)
            with open(args.output, "w", encoding="utf-8") as fh:
                fh.write(md)
        if args.json_report:
            os.makedirs(os.path.dirname(os.path.abspath(args.json_report)), exist_ok=True)
            with open(args.json_report, "w", encoding="utf-8") as fh:
                json.dump({label: rep for label, rep in entries}, fh, indent=2)
        print(md)
        return 0

    if args.run:
        pred_map = {}
        workers = max(1, args.workers)
        with ThreadPoolExecutor(max_workers=workers) as pool:
            futs = {pool.submit(run_case_live, case, args.mode): case for case in cases}
            done = 0
            for fut in as_completed(futs):
                case = futs[fut]
                done += 1
                pred_map[case["id"]] = fut.result()
                err = pred_map[case["id"]].get("error")
                status = f"ERR: {err[:60]}" if err else f"{len(pred_map[case['id']]['findings'])} findings"
                print(f"[{done}/{len(cases)}] {case['id']} ({case['language']}): {status}", file=sys.stderr, flush=True)
        if args.save_predictions:
            os.makedirs(os.path.dirname(os.path.abspath(args.save_predictions)), exist_ok=True)
            with open(args.save_predictions, "w", encoding="utf-8") as fh:
                json.dump(pred_map, fh, indent=2)
    elif args.predictions:
        with open(args.predictions, encoding="utf-8") as fh:
            pred_map = json.load(fh)
    else:
        parser.error("Specify one of --self-test, --run, --predictions, --compare, or --export-prs")

    report = evaluate(cases, pred_map, judge=args.judge, profile=args.profile)
    md = render_markdown(report, label=args.label)
    if args.output:
        os.makedirs(os.path.dirname(os.path.abspath(args.output)), exist_ok=True)
        with open(args.output, "w", encoding="utf-8") as fh:
            fh.write(md)
    if args.json_report:
        os.makedirs(os.path.dirname(os.path.abspath(args.json_report)), exist_ok=True)
        with open(args.json_report, "w", encoding="utf-8") as fh:
            json.dump(report, fh, indent=2)
    print(md)
    return 0


if __name__ == "__main__":
    sys.exit(main())
