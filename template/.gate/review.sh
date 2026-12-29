#!/usr/bin/env bash
# The local half of REVIEW.md: runs the test guard and the project's checks for
# what this branch changed, then says which reviewers are required. Stops at the
# first failure; a missing tool is a failure, never a skip.
#
# Usage: review.sh            checks what differs from the base branch
#        BASE=<ref> review.sh
#        FULL=1 review.sh     every area, whatever changed
#        ALLOW_TEST_CHANGES=1 the test guard warns instead of failing
#        review.sh --reviewers <base> <head>
#                             only names the reviewers, for ai-review.py
set -euo pipefail

root=$(git rev-parse --show-toplevel)
cd "$root"
cleanup() { :; }
# shellcheck source=config.sh
. .gate/config.sh
scratch=$(mktemp -d)
# shellcheck disable=SC2329 # invoked by the EXIT trap below.
on_exit() {
  cleanup || true
  rm -rf "$scratch"
}
trap on_exit EXIT

step() { printf '\n==> %s\n' "$*"; }
need() {
  command -v "$1" >/dev/null || {
    echo "Missing tool: $1" >&2
    exit 1
  }
}

# Every grep over paths or code is in the C locale: under UTF-8 it drops a line it
# cannot decode, and a file with such a name would go unreviewed.
# An empty regex would match everything.
matches() { [ -n "$1" ] && LC_ALL=C grep -qE "$1" "$2"; }
area() { [ "${FULL:-}" = 1 ] || matches "$1" "$scratch/changed"; }

default_base() {
  local ref
  ref=$(git symbolic-ref -q --short refs/remotes/origin/HEAD) && {
    echo "$ref"
    return
  }
  for ref in origin/main origin/master main master; do
    git rev-parse -q --verify "$ref" >/dev/null && {
      echo "$ref"
      return
    }
  done
  echo "No base branch found: set BASE=<ref>" >&2
  return 1
}

# Objects of the snapshot live only as long as this run: a file that should
# never have been in the tree does not stay behind in .git.
throwaway() {
  GIT_OBJECT_DIRECTORY="$scratch/objects" GIT_ALTERNATE_OBJECT_DIRECTORIES="$objects" "$@"
}

# A commit of the working tree, untracked files included, built in a throwaway
# index. It sets `snapshot` rather than printing it: bash ignores `set -e`
# inside $( ).
snapshot_tree() {
  local index="$scratch/index" tree
  GIT_INDEX_FILE=$index git read-tree HEAD
  mkdir "$scratch/objects"
  GIT_INDEX_FILE=$index throwaway git add -A
  tree=$(GIT_INDEX_FILE=$index throwaway git write-tree)
  # A name of its own: a CI runner has none configured.
  snapshot=$(GIT_AUTHOR_NAME=review GIT_AUTHOR_EMAIL=review@localhost \
    GIT_COMMITTER_NAME=review GIT_COMMITTER_EMAIL=review@localhost \
    throwaway git commit-tree "$tree" -p HEAD -m "review snapshot")
}

guard() {
  step "No test removed or skipped, and no change to the gate"
  throwaway bash .gate/test-guard.sh "$base" "$snapshot" && return 0
  [ "${ALLOW_TEST_CHANGES:-}" = 1 ] && return 0
  exit 1
}

full_gate() {
  echo "Not on the fast path: $1"
  [ -z "${2:-}" ] || printf '%s\n' "$2" | sed 's/^/  - /'
  return 1
}

only_low_risk() {
  local found
  found=$(LC_ALL=C grep -vE "${LOW_RISK_PATHS:-^$}" "$scratch/code" || true)
  [ -z "$found" ] || full_gate "not documentation, a test or low-risk code" "$found"
}

no_sensitive_area() {
  local found
  found=$(LC_ALL=C grep -iE "${SECURITY_PATHS:-^$}" "$scratch/code" || true)
  [ -z "$found" ] || full_gate "a sensitive area" "$found"
}

# Literal pathspecs, or [id] in a path is a pattern.
diff_of() {
  local file=$1
  shift
  GIT_LITERAL_PATHSPECS=1 throwaway git diff --no-renames "$@" "$merge_base" "$snapshot" -- "$file"
}

# Reads the whole file, before and after.
no_dangerous_calls() {
  local file found=""
  [ -n "$DANGEROUS_CALLS" ] || return 0
  while IFS= read -r file; do
    diff_of "$file" --text -U999999 >"$scratch/file.diff" || {
      full_gate "could not read the diff" "$file"
      return
    }
    if LC_ALL=C grep -qaiE "$DANGEROUS_CALLS" "$scratch/file.diff"; then found+="${found:+$'\n'}$file"; fi
  done <"$scratch/code"
  [ -z "$found" ] || full_gate "the file holds a dangerous call" "$found"
}

# Git counts no lines in a file it takes for binary: that means the full gate.
small() {
  local file count total=0
  while IFS= read -r file; do
    count=$(diff_of "$file" --numstat | awk '{ print ($1 ~ /^[0-9]+$/) ? $1 + $2 : "" }') || count=""
    [ -n "$count" ] || {
      full_gate "git cannot count the changed lines: a binary file?" "$file"
      return
    }
    total=$((total + count))
  done <"$scratch/code"
  [ "$total" -le "$FAST_MAX_LINES" ] || full_gate "$total changed lines, the limit is $FAST_MAX_LINES"
}

# Instructions to agents are Markdown, but they are not documentation.
fast_path() {
  local docs='\.(md|mdx|txt)$|(^|/)(tests?|__tests__|spec)/.*\.(go|rs|py|rb|php|java|kt|swift|dart|cs|[cm]?[jt]sx?)$|(_test\.(go|dart|py|rb|exs)|_spec\.rb|Tests?\.(java|kt|cs|php|swift)|\.(test|spec)\.[cm]?[jt]sx?|(^|/)test_[^/]*\.py)$'
  local rules='(^|/)(AGENTS|CLAUDE|GEMINI|REVIEW|WARP)\.md$|^\.(claude|agents|gate|qwen|continue|cursor)/|^\.github/(copilot-instructions\.md|(instructions|skills|agents)/)|^\.(aider\.conf\.yml|cursorrules|windsurfrules|clinerules)$|(^|/)requirements[^/]*\.txt$'
  [ -z "${NON_CODE_PATHS:-}" ] || docs="$docs|$NON_CODE_PATHS"
  [ "${FULL:-}" != 1 ] || {
    full_gate "FULL=1"
    return
  }
  { LC_ALL=C grep -vE "$docs" "$scratch/changed"; LC_ALL=C grep -E "$rules" "$scratch/changed"; } |
    sort -u >"$scratch/code" || true
  only_low_risk && no_sensitive_area && no_dangerous_calls && small
}

reviewer() {
  if [ -n "$1" ] && LC_ALL=C grep -qiE "$1" "$scratch/changed"; then echo "  - $2"; fi
}

list_reviewers() {
  local reason
  if reason=$(fast_path); then
    step "Fast path: these paths require no reviewer"
    echo "  Unless the meaning of the change rules it out: see REVIEW.md, Fast path."
    return
  fi
  step "$reason"
  step "Reviewers REVIEW.md requires for these paths"
  reviewers_for_change
}

print_reviewers() {
  reviewer "$CODE_PATHS" "Correctness and regression"
  reviewer "$SECURITY_PATHS" "Security"
  reviewer "$DATA_PATHS" "Data, migrations and concurrency"
  reviewer "$CONTRACT_PATHS" "Contract and compatibility"
  reviewer "$DELIVERY_PATHS" "Delivery"
}

# Off the fast path, an empty list would read as nothing to review.
reviewers_for_change() {
  local named
  named=$(print_reviewers)
  printf '%s\n' "${named:-  - Correctness and regression
  - Security}"
}

# The changed paths between merge_base and snapshot.
list_changed() {
  # -z, or git quotes an unusual path and it matches no selector.
  throwaway git diff -z --name-only --no-renames "$merge_base" "$snapshot" | tr '\0' '\n' >"$scratch/changed"
}

if [ "${1:-}" = --reviewers ]; then
  merge_base=$(git merge-base "$2" "$3")
  objects=$(git rev-parse --path-format=absolute --git-path objects)
  mkdir "$scratch/objects"
  snapshot=$3
  list_changed
  if ! fast_path >/dev/null; then
    reviewers_for_change
  fi
  exit 0
fi

if git remote get-url origin >/dev/null 2>&1; then
  git fetch -q origin || echo "warning: could not fetch; the base may be stale" >&2
fi
base=${BASE:-${BASE_BRANCH:-$(default_base)}}
merge_base=$(git merge-base "$base" HEAD)
objects=$(git rev-parse --path-format=absolute --git-path objects)
snapshot_tree
list_changed

guard
checks
if area '^\.gate/'; then
  step "The gate's own cases"
  bash .gate/test.sh
fi
list_reviewers
printf '\nAutomated checks passed. They are not the whole review: see REVIEW.md.\n'
