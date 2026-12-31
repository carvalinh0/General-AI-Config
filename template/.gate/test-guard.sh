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
  local pattern='^(\.github/(workflows|scripts|actions|instructions|skills|agents)/|\.github/copilot-instructions\.md$|\.(gate|agents|claude|qwen|continue|cursor|opencode|husky)/|\.(aider\.conf\.yml|cursorrules|windsurfrules|clinerules)$)|(^|/)\.yarn/(releases|plugins)/|(^|/)(AGENTS|CLAUDE|GEMINI|REVIEW|WARP)\.md$|(^|/)((GNUm|M|m)akefile(\.sh)?|\.golangci\.ya?ml|analysis_options\.yaml|eslint\.config\.[cm]?[jt]s|\.eslintrc[^/]*|eslint-suppressions\.json|\.eslintignore|biome\.jsonc?|\.?oxlintrc\.json|oxlint\.json|\.prettierrc(\.[a-z]+)?|prettier\.config\.[cm]?[jt]s|\.prettierignore|knip\.jsonc?|bunfig\.toml|\.?clippy\.toml|\.?rustfmt\.toml|(jest|vitest|vite|playwright)\.config\.([cm]?[jt]s|json)|\.gitattributes|setup\.cfg|tsconfig[^/]*\.json|\.?pytest\.(ini|toml)|\.?ruff\.toml|\.?mypy\.ini|\.coveragerc|pyrightconfig\.json|\.(mocharc|nycrc|c8rc)(\.[a-z]+)?|tox\.ini|conftest\.py|\.npmrc|\.yarnrc(\.yml)?|\.pnpmfile\.[cm]?js|pnpm-workspace\.ya?ml)$'
  [[ $1 =~ $pattern ]] || { [ -n "$GATE_PATHS" ] && [[ $1 =~ $GATE_PATHS ]]; }
}

# Counted per file, so a case moved to another file is flagged too.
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

# Most changes to these files only move dependencies, which do not count. A
# missing file has no settings.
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

# Everything but dependencies and metadata: an unknown tool fails closed.
def without(table, *names):
    return {k: v for k, v in table.items() if k not in names}

about = ("name", "version", "description", "authors", "license", "keywords", "homepage", "repository")
if sys.argv[1] == "pyproject.toml":
    import tomllib
    data = tomllib.loads(sys.stdin.buffer.read().decode()).get("tool", {})
    if "poetry" in data:
        data["poetry"] = without(data["poetry"], "dependencies", "dev-dependencies", "group", *about)
    if "uv" in data:
        data["uv"] = without(data["uv"], "dev-dependencies", "sources", "index")
    # Only what stripping emptied: a bare [tool.x] changes how x behaves.
    for k in ("poetry", "uv"):
        if data.get(k) == {}:
            del data[k]
elif sys.argv[1] == "Cargo.toml":
    import tomllib
    parsed = tomllib.loads(sys.stdin.buffer.read().decode())
    data = {}
    if "lints" in parsed:
        data["lints"] = parsed["lints"]
    ws = parsed.get("workspace")
    if isinstance(ws, dict) and "lints" in ws:
        data["workspace_lints"] = ws["lints"]
else:
    data = without(json.load(sys.stdin, object_pairs_hook=unique), *about,
                   "author", "contributors", "bugs", "private", "funding", "files", "publishConfig",
                   "engines", "dependencies", "devDependencies", "peerDependencies",
                   "peerDependenciesMeta", "optionalDependencies", "bundleDependencies")

print(json.dumps(data, sort_keys=True, default=str))' "${2##*/}"
}

# A rename is a removal from one path and an addition to the other, so each path
# is compared with itself.
compare_settings() {
  local before after
  case ${1##*/} in package.json | pyproject.toml | Cargo.toml) ;; *) return 0 ;; esac
  if ! before=$(settings_of "$base" "$1") || ! after=$(settings_of "$head" "$1"); then
    report "$1: cannot be read"
    return
  fi
  [ "$before" = "$after" ] || report "$1: changes what gets checked"
}

check_file() {
  local status=$1 old=$2 new=$3
  if is_gate_config "$old" || is_gate_config "$new"; then
    report "$new: changes what gets checked"
  fi
  compare_settings "$old"
  [ "$old" = "$new" ] || compare_settings "$new"
  is_test "$old" || return 0
  case $status in
    D | R*)
      # Which new names and places a runner still picks up differs per tool, so
      # every rename counts. Rust tests live beside the code: a file without
      # tests is fine.
      if [[ $old != *.rs ]] || [ "$(count_cases "$base" "$old")" -gt 0 ]; then
        case $status in
          D) report "$old: test file deleted" ;;
          *) report "$old: test file renamed to $new" ;;
        esac
      fi
      ;;
    A) ;;
    M*) compare_cases "$old" "$new" ;;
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
  local pattern='\.Skip(f|Now)?\(|\bskip:\s*[^f[:space:]]|\b(test|it|describe|suite)(\.[a-z]+)*\.(skip|only|todo|fixme|skipIf|runIf|todoIf|if)\b|\bx(it|describe|test)\(|pytest\.(mark\.)?(skip|xfail)|unittest\.skip|#\[ignore|@(Disabled|Ignore)\b|\bSkip\s*=|markTestSkipped|XCTSkip|@tag :skip'
  local file line
  while IFS= read -r -d '' file; do
    is_test "$file" || continue
    while IFS= read -r line; do
      report "$file: skip added: $line"
    done < <(GIT_LITERAL_PATHSPECS=1 git diff --text --no-ext-diff --no-textconv -U0 "$base" "$head" -- "$file" |
      awk '/^diff --git /{h=0} /^@@/{h=1;next} h && /^\+/{print substr($0,2)}' | grep -aE "$pattern" || true)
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
