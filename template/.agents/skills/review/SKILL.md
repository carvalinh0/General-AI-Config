---
name: review
description: Run the dotgate code review on the current branch on demand, with optional autofix and incremental re-verification. Use when the user asks to review changes, run /review, or review and autofix before pushing.
---

# On-demand dotgate review

Run this workflow when invoked directly (instead of waiting for the end of a task).

## 1. Run automated checks and get the review plan

```bash
bash .gate/review.sh
```

- If it fails, stop and fix the failure (or ask the user if `test-guard.sh` flagged an intentional test/gate change).
- If it prints **Fast path** and no meaning-level risk overrides it (see `REVIEW.md`), read `bash .gate/review.sh --diff` once yourself, skip subagents, and report the summary.

## 2. Run the required review tracks

Follow the plan printed by `bash .gate/review.sh` (at most 2 subagents by default; separate roles only when `FULL=1`):

- **Prefer native read-only subagents** when available in this tool (`dotgate-reviewer` for General/incremental fixes, `dotgate-security-reviewer` for Security) so they run on the configured model and effort tier and cannot edit files.
- **Otherwise**, spawn subagents with the Preamble and matching role prompt(s) from `REVIEW.md` section 4, pointing them at `bash .gate/review.sh --diff` (never tell them to read `REVIEW.md`).
- If `review.sh` listed `Security-matched files`, pass that list as the Security reviewer's focus.

## 3. Triage findings and record learnings

1. Verify every finding directly in the code and deduplicate across tracks.
2. Present the findings table (severity, `file:line`, reviewer, outcome, plus totals).
3. If any finding was **dismissed as a false positive** due to a project invariant or convention not yet documented, offer to record a 1-line lesson under `AGENTS.md` → **Lessons already paid for** (with the user's approval) so future local and CI reviews do not repeat it.

## 4. Autofix (when requested or after user confirmation)

- If the user invoked `/review` with **autofix** (e.g. "review and autofix"):
  - Fix all verified **blockers** and **majors** introduced by this branch automatically (failing test first where applicable).
  - Ask once about open **minors** and pre-existing findings (**fix all, choose which, or none?**) before starting a second fix pass, unless the user explicitly asked to autofix minors too.
- Otherwise, ask once (**fix all, choose which, or none?**) so blockers, majors and chosen minors are fixed together in one pass.
- Record `reviewed_sha` before fixing (if committed), apply fixes, re-run `bash .gate/review.sh`, and verify incrementally per `REVIEW.md` section 5:
  - Small surgical fixes (≤ 50 lines, no security/data/contract change): verify `bash .gate/review.sh --diff <reviewed_sha>` yourself — no new subagent.
  - Larger or sensitive fixes: run **1** `dotgate-reviewer` (or `dotgate-security-reviewer` for security fixes) scoped to `bash .gate/review.sh --diff <reviewed_sha>`.
