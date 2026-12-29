# AGENTS.md

Behavioral guidelines to reduce common LLM coding mistakes, followed by what is specific to this project.

**Tradeoff:** These guidelines bias toward caution over speed. For trivial tasks, use judgment.

## 1. Think Before Coding

**Don't assume. Don't hide confusion. Surface tradeoffs.**

Before implementing:
- State your assumptions explicitly. If uncertain, ask.
- If multiple interpretations exist, present them - don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop. Name what's confusing. Ask.

## 2. Simplicity First

**Minimum code that solves the problem. Nothing speculative.**

- No features beyond what was asked.
- No abstractions for single-use code.
- No "flexibility" or "configurability" that wasn't requested.
- No error handling for impossible scenarios.
- If you write 200 lines and it could be 50, rewrite it.
- No cyclomatic complexity above 10.

Ask yourself: "Would a senior engineer say this is overcomplicated?" If yes, simplify.

## 3. Surgical Changes

**Touch only what you must. Clean up only your own mess.**

When editing existing code:
- Don't "improve" adjacent code, comments, or formatting.
- Don't refactor things that aren't broken.
- Match existing style, even if you'd do it differently.
- Format only new files, or files that were already clean.
- If you notice unrelated dead code, mention it - don't delete it.
- Don't create unnecessary comments.

When your changes create orphans:
- Remove imports/variables/functions that YOUR changes made unused.
- Don't remove pre-existing dead code unless asked.

The test: every changed line should trace directly to the user's request.

## 4. Coding Standards & Architecture

- **SOLID**: single responsibility; open for extension, closed for modification; depend on abstractions.
- **KISS & YAGNI**: no over-engineering, speculative features, or premature abstractions.
- **TDD**: write a failing test first, implement the minimum to pass, then refactor.

## 5. Goal-Driven Execution

**Define success criteria. Loop until verified.**

Transform tasks into verifiable goals:
- "Add validation" → "Write tests for invalid inputs, then make them pass"
- "Fix the bug" → "Write a test that reproduces it, then make it pass"
- "Refactor X" → "Ensure tests pass before and after"
- "Validate everything" → "Write mutation, e2e and regression tests when needed"

For multi-step tasks, state a brief plan:
```
1. [Step] → verify: [check]
2. [Step] → verify: [check]
```

## 6. API Changes & Backward Compatibility

Applies when something outside this repository, or deployed separately, consumes what you change.

- **Never break a client.** Never rename, delete or retype an existing field. Deprecate it and keep serving it.
- **Additive changes only**: optional fields or new versioned endpoints.
- **Tolerant parsing**: clients ignore unknown fields.
- **Contract first**: update the specification before the code.
- **Graceful degradation**: fallback defaults and standard error payloads.
- **Old payloads are tested** when a contract changes.
- **Expand and contract migrations**: an expand only adds; a contract removes what a deployed expand made redundant. Never drop, rename, retype or tighten a column in an expand, and never ship a contract in the same deploy as its expand.
- **Clients stay in step**: if the product has more than one client, a change to one gets its equivalent in the others, or the pull request says why not.

## 7. Intent-Driven Documentation

**Document the "why", not the "what".**

- Explain business reasons, trade-offs and hidden side effects, not what each line does.
- Update docstrings in the same change as the signature or behavior.
- A workaround gets a comment naming the issue or the exact scenario.
- Prefer descriptive names to block comments.
- Keep module headers or `README.md` files current with how data flows.

## 8. Git

- Never commit or push directly to a protected branch (`main`, `master`, `production`). Work on a branch.
- Never skip hooks (`--no-verify`) without the user's approval.
- Cleanup or dead code removal follows `.agents/skills/cleanup-code/SKILL.md`.
- Merging, deploying and applying infrastructure need the user's explicit request.

## 9. Lessons

This repository must work without any memory tool: what everyone needs to know is written here or in `docs/`.

- Before proposing a design, look for earlier decisions and gotchas (project memory tool if there is one, otherwise the docs and `git log`).
- A test must fail without the fix. A filter or scope test includes an item the filter has to exclude.
- Test fakes follow the server's behavior.
- Regenerate generated files with their generator. Drift you did not cause goes in its own commit or is reported.
- When a mistake forced a redo, record it in "Project" below (or project memory) with the evidence. Editing this file needs the user's approval.

## 10. Verification Is Mandatory: REVIEW.md

Every task that changes this repository ends with the verification in [`REVIEW.md`](REVIEW.md): read it before starting, run `bash .gate/review.sh`, and, unless the change qualifies for its fast path, run the reviewers it requires (this is a standing request to spawn them as subagents). A step that could not run is reported as not run, never as passed.

## Project

<!-- Filled by the adopt-agent-config skill, or by hand. -->

- **What it is:** TODO
- **Layout:** TODO
- **Commands** (build, test, lint, run): TODO
- **Lessons already paid for:** none yet
