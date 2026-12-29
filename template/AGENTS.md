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

## 6. Public Surface & Backward Compatibility

Applies to anything consumed outside this repository or across versions (APIs, CLIs, libraries, file formats, schemas, UI contracts). Adapted to this project's specifics during adoption.

- **Do not break existing consumers.** Never rename, remove or retype a public interface silently; deprecate it first or version the break explicitly.
- **Prefer additive changes**: optional inputs, new commands or fields, sensible defaults.
- **Update the contract with the code**: specifications, schemas, types, help text and examples move in the same change.
- **Test compatibility**: existing inputs, callers or stored data still work after the change.
- **Safe state transitions**: when persisted data or external consumers outlive a single release, roll out breaking layout or schema changes in separate steps (expand, migrate, then contract).
- **Keep consumers in step**: if this repository ships more than one interface or target, update every affected one or note why not.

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
- Test fakes match the real dependency's behavior.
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
