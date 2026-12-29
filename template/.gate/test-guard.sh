#!/usr/bin/env bash
# Fails when a change takes tests away: a test file deleted, fewer test cases
# in a file, a skip or focus added, or a change to what decides the checks.
# Making a red suite green by removing what it checks is the cheapest fix there
# is, for a person or an agent. This makes it a decision someone has to state.
#
# Editing or adding tests is not flagged. Usage: test-guard.sh <base> <head>
set -euo pipefail
# Bytes, so that invalid text cannot hide a line from grep.
export LC_ALL=C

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
  local pattern='^(\.github/(workflows|scripts|actions)/|\.(gate|agents|claude|qwen|continue)/|\.aider\.conf\.yml$)|(^|/)(AGENTS|CLAUDE|GEMINI|REVIEW)\.md$|(^|/)((GNUm|M|m)akefile(\.sh)?|\.golangci\.ya?ml|analysis_options\.yaml|eslint\.config\.[cm]?[jt]s|\.eslintrc[^/]*|(jest|vitest|vite|playwright)\.config\.([cm]?[jt]s|json)|\.gitattributes|setup\.cfg|tsconfig[^/]*\.json|pytest\.ini|tox\.ini|conftest\.py)$'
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
  git show "$1:$2" | grep -acE "$(case_pattern "$2")" || true
}

compare_cases() {
  local before after
  before=$(count_cases "$base" "$1")
  after=$(count_cases "$head" "$2")
  if [ "$after" -lt "$before" ]; then
    report "$2: $before test cases before, $after after"
  fi
}

# Most changes to these files only move dependencies: only the parts that decide
# what runs count. A missing file has none.
settings_of() {
  git cat-file -e "$1:$2" 2>/dev/null || {
    echo '{}'
    return
  }
  # A parser that cannot read the file fails, and that is reported.
  git show "$1:$2" | python3 -I -c '
import json, sys

def unique(pairs):
    keys = [key for key, _ in pairs]
    if len(keys) != len(set(keys)):
        sys.exit("duplicate key")
    return dict(pairs)

if sys.argv[1] == "pyproject.toml":
    import tomllib
    data = tomllib.loads(sys.stdin.buffer.read().decode()).get("tool", {})
    keys = ("pytest", "coverage", "ruff", "mypy", "pyright", "tox", "poe", "taskipy")
else:
    data = json.load(sys.stdin, object_pairs_hook=unique)
    keys = ("scripts", "jest", "vitest", "eslintConfig")

print(json.dumps({k: data[k] for k in keys if k in data}, sort_keys=True, default=str))' "${2##*/}"
}

compare_settings() {
  local before after
  # A rename keeps the name that says how to read it.
  if ! before=$(settings_of "$base" "$1") || ! after=$(settings_of "$head" "$2"); then
    report "$2: cannot be read"
    return
  fi
  [ "$before" = "$after" ] || report "$2: changes what gets checked"
}

has_settings() {
  local name
  for name; do
    case ${name##*/} in package.json | pyproject.toml) return 0 ;; esac
  done
  return 1
}

check_file() {
  local status=$1 old=$2 new=$3
  if is_gate_config "$old" || is_gate_config "$new"; then
    report "$new: changes what gets checked"
  fi
  if has_settings "$old" "$new"; then
    compare_settings "$old" "$new"
  fi
  is_test "$old" || return 0
  case $status in
    D)
      # Rust tests live beside the code: a deleted file without tests is fine.
      if [[ $old != *.rs ]] || [ "$(count_cases "$base" "$old")" -gt 0 ]; then
        report "$old: test file deleted"
      fi
      ;;
    M*) compare_cases "$old" "$new" ;;
    R*)
      if is_test "$new"; then
        compare_cases "$old" "$new"
      else
        report "$old: test file renamed to $new, where it no longer runs"
      fi
      ;;
    T*) report "$old: test file replaced by a symlink or submodule" ;;
    *) report "$old: unexpected change to a test file ($status)" ;;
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
    done < <(GIT_LITERAL_PATHSPECS=1 git diff --text --no-ext-diff --no-textconv -U0 "$base" "$head" -- "$file" |
      grep -aE '^\+' | grep -avE '^\+\+\+ ' | cut -c2- | grep -aE "$pattern" || true)
  done < <(git diff -z --name-only --diff-filter=AMRT "$base" "$head")
}

check_changed_files
check_added_skips

if [ "$found" -eq 1 ]; then
  echo
  echo "If this is intended, add the 'allow-test-changes' label to the pull request and say why in its description."
  exit 1
fi
echo "No test was removed or skipped."
