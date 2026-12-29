---
name: cleanup-code
description: Rules for removing dead or duplicate code safely. Use when the task is cleanup, dead code removal or simplification.
---

# Cleanup work

- Do not change behavior. Do not touch protected directories, lockfiles or configuration unless asked.
- Before calling anything unused, search the whole repository (including configuration, reflection and dynamic references) and read every hit. Do not filter results in ways that can hide one.
- Stop and ask if a module may be used by external APIs, services or runtime configuration.
- Revert if tests or type checkers fail after a deletion.
- Report each item: target (path and lines), reason, evidence of zero references, action taken.
