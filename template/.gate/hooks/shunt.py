#!/usr/bin/env python3
"""Claude Code PreToolUse shunt & gate-guard hook (inspired by Spotify's shunt).

Protects the main agent's context window and enforces gate rules before tools
execute:
- Blocks unbounded Read calls on files over DOTGATE_SHUNT_MAX_LINES (default 350)
  unless offset/limit is given, redirecting bulk reads to the `dotgate-reader`
  subagent (exempt from bulk-read limits).
- Blocks direct reads or raw `cat` dumps of generated lockfiles.
- Blocks `git commit`/`git push` with `--no-verify`, and `git commit -n`.
  Best effort: it matches the command text, so CI is what enforces the checks.

Set DOTGATE_SHUNT=0 to disable, or DOTGATE_SHUNT_MAX_LINES=<n> to tune the cutoff.
Always fails open on malformed input so it never breaks a session.
"""
import json
import os
import re
import sys

LOCKFILES = frozenset({
    "package-lock.json", "pnpm-lock.yaml", "yarn.lock", "bun.lock", "Cargo.lock",
    "poetry.lock", "uv.lock", "Gemfile.lock", "go.sum", "pubspec.lock",
    "composer.lock", "Podfile.lock", "Package.resolved",
})
LOCKFILE_RE = re.compile(
    r"(?:^|[;&|]\s*)(?:cat|bat|less|more)\s+[^\n;|&]*\b(?:"
    + "|".join(re.escape(name) for name in sorted(LOCKFILES))
    + r")\b"
)
NO_VERIFY_RE = re.compile(r"\bgit\b[^\n;|&]*\b(?:push|commit)\b[^\n;|&]*--no-verify\b")
# `-n` skips hooks on commit only (on push it is a dry run). Only flags that take
# no value may precede it, so `-mnotes` is not read as `-n`.
COMMIT_N_RE = re.compile(
    r"\bgit(?:[ \t]+-[cC][ \t]+\S+|[ \t]+--\S+)*[ \t]+commit\b[^\n;|&]*?[ \t]-[aeiopqsvz]*n"
)
# Blanked before looking for `-n`, so a commit message cannot look like a flag.
QUOTED_RE = re.compile(r"""'[^']*'|"(?:\\.|[^"\\])*\"""")


def deny(reason):
    print(json.dumps({
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": reason,
        }
    }))
    sys.exit(0)


def count_lines(path, stop_at):
    """Count lines in `path` without loading huge files into memory."""
    count = 0
    try:
        with open(path, "rb") as fh:
            for chunk in iter(lambda: fh.read(65536), b""):
                count += chunk.count(b"\n")
                if count > stop_at:
                    return count, True
        return count, False
    except OSError:
        return 0, False


def check_read(tool_input, agent_type, max_lines):
    path = str(tool_input.get("file_path") or "")
    if not path:
        return
    base = os.path.basename(path)
    offset = tool_input.get("offset")
    limit = tool_input.get("limit")

    # The cheap reader subagent is allowed to read large files and lockfiles.
    if agent_type == "dotgate-reader":
        return

    # Lockfiles rarely need direct reading; allow tiny bounded slices only.
    if base in LOCKFILES:
        if not (isinstance(limit, int) and 0 < limit <= 100):
            deny(
                f"Blocked reading generated lockfile '{base}' into context. "
                "Use Grep for a specific package or delegate to the 'dotgate-reader' subagent."
            )
        return

    # Targeted reads within the line cutoff pass directly.
    if isinstance(limit, int) and 0 < limit <= max_lines:
        return
    if isinstance(offset, int) and offset > 0 and limit is None:
        # Offset without limit can still read thousands of lines; check remaining lines.
        total, capped = count_lines(path, offset + max_lines)
        if total - (offset - 1) <= max_lines and not capped:
            return
    else:
        total, capped = count_lines(path, max_lines)
        if total <= max_lines and not capped:
            return

    size_label = f">{max_lines}" if capped else str(total)
    deny(
        f"File '{path}' has {size_label} lines (dotgate shunt limit: {max_lines}). "
        "Pass offset and limit (<= "
        f"{max_lines}) to Read only the lines you need (use Grep first), or delegate "
        "bulk reading to the 'dotgate-reader' subagent. Set DOTGATE_SHUNT=0 to disable."
    )


def check_bash(tool_input):
    command = str(tool_input.get("command") or "")
    if not command:
        return
    if NO_VERIFY_RE.search(command) or COMMIT_N_RE.search(QUOTED_RE.sub('""', command)):
        deny(
            "Blocked '--no-verify' (or 'commit -n') on git commit/push. Fix the failing check or ask the "
            "user before bypassing hooks (see AGENTS.md section 8)."
        )
    if LOCKFILE_RE.search(command) and "| grep" not in command and "| rg" not in command:
        deny(
            "Blocked raw dump of a generated lockfile into context. "
            "Use grep/rg for a specific package or run 'bash .gate/review.sh --diff'."
        )


def main():
    if os.environ.get("DOTGATE_SHUNT", "1").strip() == "0":
        return
    try:
        max_lines = max(50, int(os.environ.get("DOTGATE_SHUNT_MAX_LINES", "350")))
    except ValueError:
        max_lines = 350
    try:
        data = json.load(sys.stdin)
    except (ValueError, OSError):
        return
    if not isinstance(data, dict):
        return
    tool_name = data.get("tool_name")
    tool_input = data.get("tool_input")
    if not isinstance(tool_input, dict):
        return
    agent_type = str(data.get("agent_type") or data.get("agent_name") or "")
    if tool_name == "Read":
        check_read(tool_input, agent_type, max_lines)
    elif tool_name == "Bash":
        check_bash(tool_input)


if __name__ == "__main__":
    main()
