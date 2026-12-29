#!/usr/bin/env bash
# Fails when a change takes tests away: a test file deleted, fewer test cases
# in a file, a skip or focus added, or a change to what decides the checks.
# Making a red suite green by removing what it checks is the cheapest fix there
# is, for a person or an agent. This makes it a decision someone has to state.
#
# Editing or adding tests is not flagged. Usage: test-guard.sh <base> <head>
set -euo pipefail

# shellcheck source=config.sh
. "$(dirname "$0")/config.sh"

head=$2
base=$(git merge-base "$1" "$head")
found=0

report() {
  echo "$1"
  found=1
}

is_test() {
  local pattern='(_test\.(go|dart|py|rb|exs)|_spec\.rb|\.(test|spec)\.[cm]?[jt]sx?|(^|/)test_[^/]*\.py|(Test|Tests|Spec)\.(java|kt|cs|php|swift)|\.rs)$'
  local dirs='(^|/)(tests?|__tests__|spec)/.*\.(py|rb|php|java|kt|swift|cs|[cm]?[jt]sx?)$'
  [[ $1 =~ $pattern || $1 =~ $dirs ]]
}

is_gate_config() {
  local pattern='^(\.github/(workflows|scripts)/|\.(gate|agents|claude|qwen|continue)/|\.aider\.conf\.yml$)|(^|/)(AGENTS|CLAUDE|GEMINI|REVIEW)\.md$|(^|/)((GNUm|M|m)akefile(\.sh)?|\.golangci\.ya?ml|analysis_options\.yaml|eslint\.config\.[cm]?[jt]s|\.eslintrc[^/]*|(jest|vitest|playwright)\.config\.[cm]?[jt]s|tsconfig[^/]*\.json|pytest\.ini|tox\.ini|conftest\.py)$'
  [[ $1 =~ $pattern ]] || { [ -n "$GATE_PATHS" ] && [[ $1 =~ $GATE_PATHS ]]; }
}

# Counted per file, so a test moved to another file is flagged too.
case_pattern() {
  case $1 in
    *.go) printf '%s\n' '^func (Test|Fuzz|Benchmark|Example)|\.Run\(' ;;
    *.dart) printf '%s\n' '\b(test|testWidgets)\(' ;;
    *.py) printf '%s\n' '^\s*(async )?def test_' ;;
    *.rs) printf '%s\n' '#\[([a-z_]+::)?(test|rstest)\b' ;;
    *.java | *.kt) printf '%s\n' '@(Test|ParameterizedTest)\b' ;;
    *.cs) printf '%s\n' '\[(Fact|Theory|Test|TestMethod)\b' ;;
    *.rb) printf '%s\n' "^\s*(it|test|specify)\b|def test_" ;;
    *.php) printf '%s\n' 'function test|#\[Test\]|@test\b|^\s*(it|test)\(' ;;
    *.swift) printf '%s\n' 'func test|@Test\b' ;;
    *.exs) printf '%s\n' '^\s*test\b' ;;
    *) printf '%s\n' '\b(test|it)(\.each\b.*)?\(' ;;
  esac
}

count_cases() {
  git show "$1:$2" | grep -cE "$(case_pattern "$2")" || true
}

compare_cases() {
  local before after
  before=$(count_cases "$base" "$1")
  after=$(count_cases "$head" "$2")
  if [ "$after" -lt "$before" ]; then
    report "$2: $before test cases before, $after after"
  fi
}

# Most changes to a package.json only move dependencies: only scripts count.
package_scripts() {
  git cat-file -e "$1:$2" 2>/dev/null || {
    echo '{}'
    return
  }
  git show "$1:$2" | python3 -I -c '
import json, sys

def unique(pairs):
    keys = [key for key, _ in pairs]
    if len(keys) != len(set(keys)):
        sys.exit("duplicate key")
    return dict(pairs)

print(json.dumps(json.load(sys.stdin, object_pairs_hook=unique).get("scripts", {}), sort_keys=True))'
}

compare_scripts() {
  local before after
  if ! before=$(package_scripts "$base" "$1") || ! after=$(package_scripts "$head" "$2"); then
    report "$2: package.json cannot be read"
    return
  fi
  [ "$before" = "$after" ] || report "$2: package.json scripts changed"
}

check_file() {
  local status=$1 old=$2 new=$3
  if is_gate_config "$old" || is_gate_config "$new"; then
    report "$new: changes what gets checked"
  fi
  if [ "${old##*/}" = package.json ] || [ "${new##*/}" = package.json ]; then
    compare_scripts "$old" "$new"
  fi
  is_test "$old" || return 0
  case $status in
    D)
      # Rust tests live beside the code: a deleted file without tests is fine.
      if [[ $old != *.rs ]] || [ "$(count_cases "$base" "$old")" -gt 0 ]; then
        report "$old: test file deleted"
      fi
      ;;
    M* | R*) compare_cases "$old" "$new" ;;
  esac
}

check_changed_files() {
  local status old new
  while IFS= read -r -d '' status && IFS= read -r -d '' old; do
    new=$old
    case $status in R* | C*) IFS= read -r -d '' new ;; esac
    check_file "$status" "$old" "$new"
  done < <(git diff -z --name-status -M "$base" "$head")
}

check_added_skips() {
  local pattern='\.Skip(f|Now)?\(|\bskip:\s*[^f[:space:]]|\b(test|it|describe)\.(skip|only|todo|fixme)\b|\bx(it|describe|test)\(|pytest\.(mark\.)?(skip|xfail)|unittest\.skip|#\[ignore|@(Disabled|Ignore)\b|\bSkip\s*=|markTestSkipped|XCTSkip|@tag :skip'
  local file line
  while IFS= read -r -d '' file; do
    is_test "$file" || continue
    while IFS= read -r line; do
      report "$file: skip added: $line"
    done < <(GIT_LITERAL_PATHSPECS=1 git diff -U0 "$base" "$head" -- "$file" |
      grep -E '^\+' | grep -vE '^\+\+\+ ' | cut -c2- | grep -E "$pattern" || true)
  done < <(git diff -z --name-only --diff-filter=AMR "$base" "$head")
}

check_changed_files
check_added_skips

if [ "$found" -eq 1 ]; then
  echo
  echo "If this is intended, add the 'allow-test-changes' label to the pull request and say why in its description."
  exit 1
fi
echo "No test was removed or skipped."
