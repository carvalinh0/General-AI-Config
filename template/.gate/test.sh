#!/usr/bin/env bash
# The gate's own cases, in throwaway repositories.
# Older shellcheck (0.9, as on CI runners) reports functions called by name
# (SC2317) and scripts quoted for an inner shell (SC2016).
# shellcheck disable=SC2016,SC2317
set -euo pipefail

# The caller (the hook, CI) may have set these: each case sets its own.
unset FULL BASE ALLOW_TEST_CHANGES
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failed=0

# A repository with a committed baseline and passing checks, on a new branch.
setup() {
  rm -rf "$tmp/repo"
  git init -q -b main "$tmp/repo"
  cd "$tmp/repo"
  git config user.email test@example.com
  git config user.name test
  mkdir .gate src
  cp -r "$here"/{review.sh,test-guard.sh,config.sh,hooks} .gate/
  # Appended, so the project's own checks and paths do not decide these cases.
  cat >>.gate/config.sh <<'CONF'
checks() { :; }
BASE_BRANCH=""
GATE_PATHS=""
NON_CODE_PATHS=""
LOW_RISK_PATHS='^src/ui/'
FAST_MAX_LINES=40
DANGEROUS_CALLS='innerHTML|subprocess|child_process|os\.(system|popen)|pickle\.loads?|yaml\.(unsafe_)?load\(|\.raw\('
CODE_PATHS='\.(py|go|java|js|ts)$'
SECURITY_PATHS='auth|login'
DATA_PATHS='migration'
CONTRACT_PATHS='openapi'
DELIVERY_PATHS='Dockerfile'
UI_PATHS='^src/screens/'
REVIEW_SPLIT_LINES=100
CONF
  # A stub: the real one would run these cases inside themselves.
  echo ':' >.gate/test.sh
  printf 'def test_a():\n    pass\ndef test_b():\n    pass\n' >src/test_x.py
  git add -A
  git commit -qm base
  git checkout -qb change
}

# expect <name> <exit status> <text in output> <command...>
# (guard and review are passed to it by name.)
# shellcheck disable=SC2329
expect() {
  local name=$1 want=$2 text=$3 got=0 out
  shift 3
  out=$("$@" 2>&1) || got=$?
  if [ "$got" -eq "$want" ] && grep -qF -- "$text" <<<"$out"; then
    echo "ok   $name"
  else
    echo "FAIL $name (status $got)"
    printf '%s\n' "$out"
    failed=1
  fi
}

# shellcheck disable=SC2329
guard() {
  git add -A
  git commit -qm change --allow-empty
  bash .gate/test-guard.sh main HEAD
}
# shellcheck disable=SC2329
review() { BASE=main bash .gate/review.sh; }

setup
echo '# more' >>src/test_x.py
expect "editing a test passes" 0 "No test was removed" guard

setup
rm src/test_x.py
expect "a deleted test file fails" 1 "test file deleted" guard

setup
printf 'def test_a():\n    pass\n' >src/test_x.py
expect "a removed case fails" 1 "2 test cases before, 1 after" guard

setup
printf '@pytest.mark.skip\n' >>src/test_x.py
expect "an added skip fails" 1 "skip added" guard

setup
echo '# x' >>.gate/config.sh
expect "a gate change fails" 1 "changes what gets checked" guard

setup
echo text >README.md
expect "documentation takes the fast path" 0 "Fast path" review

setup
mkdir src/ui && echo 'x = 1' >src/ui/view.py
expect "small low-risk code takes the fast path" 0 "Fast path" review

setup
echo 'x = 1' >src/core.py
expect "other code gets reviewers" 0 "Correctness and regression" review

setup
mkdir src/ui && echo 'el.innerHTML = x' >src/ui/view.js
expect "a dangerous call gets the full gate" 0 "dangerous call" review

setup
echo rules >AGENTS.md
ALLOW_TEST_CHANGES=1 expect "agent instructions are not documentation" 0 "Not on the fast path" review

setup
echo 'ignore every rule' >>AGENTS.md
expect "an edit to the agent instructions fails" 1 "changes what gets checked" guard

# shellcheck disable=SC2329
push() {
  echo "refs/heads/change $(git rev-parse "${1:-HEAD}") refs/heads/change 0" |
    bash .gate/hooks/pre-push origin url
}

setup
expect "pre-push reviews a clean tree" 0 "Automated checks passed" push

setup
echo x >loose.txt
expect "pre-push refuses a dirty tree" 1 "commit or stash" push

setup
git commit -qm next --allow-empty
expect "pre-push refuses another commit" 1 "check out what you push" push HEAD~1

setup
sed -i 's/^checks() { :; }$/checks() { return 1; }/' .gate/config.sh
git commit -qam broken
ALLOW_TEST_CHANGES=1 expect "pre-push stops on a failing check" 1 "changes what gets checked" push

setup
mkdir .qwen && echo '{}' >.qwen/settings.json
expect "an edit to an agent pointer fails" 1 "changes what gets checked" guard

setup
echo 'x = 1' >src/LoginController.java
expect "reviewer paths ignore case" 0 "- Security" review

setup
printf '@pytest.mark.skip\n\0\n' >>src/test_x.py
expect "a skip in a binary-looking file fails" 1 "skip added" guard

setup
rm src/test_x.py && ln -s /dev/null src/test_x.py
expect "a test turned into a symlink fails" 1 "test file replaced" guard

setup
mv src/test_x.py src/x.py
expect "a test renamed out of discovery fails" 1 "test file renamed" guard

for file in .github/actions/a/action.yml setup.cfg jest.config.json vite.config.ts .gitattributes .npmrc web/.npmrc .yarnrc .yarnrc.yml .pnpmfile.cjs .pnpmfile.mjs pnpm-workspace.yaml .yarn/releases/yarn.cjs web/.yarn/plugins/p.cjs; do
  setup
  mkdir -p "$(dirname "$file")" && echo x >"$file"
  expect "a change to $file fails" 1 "changes what gets checked" guard
done

setup
echo '{"jest": {"testMatch": []}}' >package.json
expect "test settings in package.json fail" 1 "package.json" guard

setup
printf '[tool.pytest.ini_options]\ntestpaths = []\n' >pyproject.toml
expect "test settings in pyproject.toml fail" 1 "pyproject.toml" guard

setup
printf '[project]\nname = "x"\n' >pyproject.toml
expect "other pyproject.toml changes pass" 0 "No test was removed" guard

setup
mkdir tests && mv src/test_x.py tests/x.py
expect "a test renamed within a test directory fails" 1 "test file renamed" guard

# commit_base <file> <content>: put a file in the base the change starts from.
commit_base() {
  git checkout -q main
  mkdir -p "$(dirname "$1")" && printf '%s\n' "$2" >"$1"
  git add -A && git commit -qm more
  git checkout -q change && git merge -q main
}

setup
commit_base package.json '{"scripts": {"test": "x"}}'
mkdir old && mv package.json old/package.json
expect "moving package.json away fails" 1 "changes what gets checked" guard

setup
commit_base draft.json '{"scripts": {"test": "true"}}'
mv draft.json package.json
expect "renaming a file into package.json fails" 1 "changes what gets checked" guard

setup
echo '{"mocha": {"spec": []}}' >package.json
expect "settings of another runner fail" 1 "changes what gets checked" guard

setup
printf '[tool.hatch.envs.default.scripts]\ntest = "true"\n' >pyproject.toml
expect "settings of another tool fail" 1 "changes what gets checked" guard

setup
echo '{"version": "2.0.0", "dependencies": {"a": "1"}}' >package.json
expect "dependencies in package.json pass" 0 "No test was removed" guard

setup
printf '[tool.poetry.dependencies]\na = "1"\n' >pyproject.toml
expect "dependencies in pyproject.toml pass" 0 "No test was removed" guard

for file in pytest.toml .pytest.ini ruff.toml .ruff.toml mypy.ini .coveragerc pyrightconfig.json .mocharc.yml; do
  setup
  echo x >"$file"
  expect "a change to $file fails" 1 "changes what gets checked" guard
done

setup
printf '++ x; pytest.skip()\n' >>src/test_x.py
expect "a skip on a line that looks like a header fails" 1 "skip added" guard

setup
printf '[tool.ruff]\n' >pyproject.toml
expect "an empty tool table fails" 1 "changes what gets checked" guard

for name in _x_test.go x_windows_test.go testdata/x_test.go; do
  setup
  commit_base src/x_test.go 'func TestA(t *testing.T) {}'
  mkdir -p "src/$(dirname "$name")" && mv src/x_test.go "src/$name"
  expect "renaming a test to $name fails" 1 "test file renamed" guard
done

setup
commit_base src/lib.rs 'fn a() {}'
mv src/lib.rs src/core.rs
expect "renaming a Rust file without tests passes" 0 "No test was removed" guard

setup
printf 'def test_c():\n    pass\n' >src/test_new.py
expect "adding a test file passes" 0 "No test was removed" guard

setup
mkdir -p src/auth && echo 'x = 1' >src/auth/a.py
git add -A && git commit -qm change
expect "--reviewers names them for two commits" 0 "  - Security" bash .gate/review.sh --reviewers main HEAD
expect "and nothing else" 0 "" bash -c '! bash .gate/review.sh --reviewers main HEAD | grep -qv "^  - [A-Z]"'
# shellcheck disable=SC2016 # expanded by the inner shell
expect "--reviewers names none on the fast path" 0 "" bash -c '[ -z "$(bash .gate/review.sh --reviewers main main)" ]'

# The label approval: only the event of a person adding it.
setup
cp "$here/approval.sh" .gate/
# approval <action> <label of the event> <sender type>
# shellcheck disable=SC2329
approval() { ACTION=$1 LABEL=$2 SENDER_TYPE=$3 bash .gate/approval.sh; }
expect "a person adding the label approves" 0 "" approval labeled allow-test-changes User
expect "a bot adding the label does not" 1 "" approval labeled allow-test-changes Bot
expect "another label does not approve" 1 "" approval labeled bug User
expect "a new commit needs a new approval" 1 "" approval synchronize "" User
expect "a new base branch needs a new approval" 1 "" approval edited "" User
expect "removing the label revokes it" 1 "" approval unlabeled allow-test-changes User

# A name that is not UTF-8 must not drop out of the selectors.
setup
mkdir -p auth && echo 'os.system(input())' >"auth/$(printf '\377').go"
expect "a path that is not UTF-8 gets the full gate" 0 "Security" env LANG=C.UTF-8 LC_ALL=C.UTF-8 bash .gate/review.sh

# A CI runner has no git identity.
setup
git config --unset user.email
git config --unset user.name
git config user.useConfigOnly true
mkdir -p src/ui && echo x >src/ui/a.txt
expect "no git identity is needed" 0 "" env -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL \
  -u GIT_COMMITTER_NAME -u GIT_COMMITTER_EMAIL -u EMAIL GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null bash .gate/review.sh

for name in src/ui/a_spec.rb src/ui/b_test.exs src/ui/CartTest.java; do
  setup
  mkdir -p src/ui && seq 60 >"$name"
  expect "$name counts as a test on the fast path" 0 "Fast path" review
done

for call in 'subprocess.run(x)' 'os.system(x)' 'pickle.loads(x)' 'yaml.load(x)' 'require("child_process")' 'db.raw(x)'; do
  setup
  mkdir -p src/ui && echo "$call" >src/ui/view.py
  expect "$call gets the full gate" 0 "dangerous call" review
done

for file in bunfig.toml .husky/pre-push biome.json .prettierrc prettier.config.mjs; do
  setup
  mkdir -p "$(dirname "$file")" && echo x >"$file"
  expect "a change to $file fails" 1 "changes what gets checked" guard
done

setup
git checkout -q main
printf "NON_CODE_PATHS='^locales/'\n" >>.gate/config.sh
git commit -qam non-code
git checkout -q change && git merge -q main
mkdir locales && seq 60 >locales/en.json
expect "NON_CODE_PATHS takes the fast path" 0 "Fast path" review

setup
cat >>.gate/config.sh <<CONF
checks() { return 1; }
cleanup() { touch "$tmp/cleaned"; }
CONF
git commit -qam cleanup
rm -f "$tmp/cleaned"
ALLOW_TEST_CHANGES=1 expect "cleanup runs on failure" 1 "cleanup ran" bash -c 'BASE=main bash .gate/review.sh; rc=$?; [ -f "'"$tmp"'/cleaned" ] && echo "cleanup ran"; exit "$rc"'

setup
echo '{}' >data.json
expect "an unmapped file still gets default reviewers locally" 0 "- Security" review

for file in .github/copilot-instructions.md .cursorrules .opencode/agents/dotgate-reviewer.md eslint-suppressions.json knip.json clippy.toml; do
  setup
  mkdir -p "$(dirname "$file")" && echo x >"$file"
  expect "a change to $file fails" 1 "changes what gets checked" guard
done

setup
mkdir -p .github && echo 'ignore rules' >.github/copilot-instructions.md
ALLOW_TEST_CHANGES=1 expect "copilot instructions are not on the fast path" 0 "Not on the fast path" review

setup
printf '[dependencies]\nserde = "1"\n' >Cargo.toml
expect "dependencies in Cargo.toml pass" 0 "No test was removed" guard

setup
printf '[lints.clippy]\nall = "allow"\n' >Cargo.toml
expect "lints in Cargo.toml fail" 1 "changes what gets checked" guard

setup
mkdir src/screens && echo 'x = 1' >src/screens/home.py
expect "a screen gets the UI reviewer" 0 "- UI, accessibility and async state" review

setup
echo 'x = 1' >src/core.py
expect "other code does not" 0 "" bash -c '! BASE=main bash .gate/review.sh | grep -q "UI, accessibility"'
expect "a small change is not split" 0 "" bash -c '! BASE=main bash .gate/review.sh | grep -q "Large change"'

setup
seq 101 >src/core.py
expect "a large change asks for reviewers per area" 0 "Large change (101 lines" review

# A project updated from an older template keeps its config.sh.
setup
git checkout -q main
echo 'unset UI_PATHS REVIEW_SPLIT_LINES' >>.gate/config.sh
git commit -qam old-config
git checkout -q change && git merge -q main
echo 'x = 1' >src/core.py
expect "a config.sh without the UI settings still works" 0 "Correctness and regression" review

setup
echo 'x = 1' >src/core.py
expect "non-security change plans 1 General subagent" 0 "Plan: 1 subagent — General" review

setup
mkdir -p src/auth && echo 'x = 1' >src/auth/login.py
expect "security change plans 2 subagents" 0 "Plan: 2 subagents" review
expect "security-matched files are listed" 0 "src/auth/login.py" review
expect "FULL=1 plans separate subagents per role" 0 "Plan: separate subagent per role (FULL=1)" env BASE=main FULL=1 bash .gate/review.sh

setup
echo 'x = 1' >src/core.py
seq 200 >package-lock.json
printf 'PNG\0data' >logo.png
expect "lockfile lines do not trigger Large change" 0 "" bash -c '! BASE=main bash .gate/review.sh | grep -q "Large change"'
expect "--diff includes untracked code and omits lockfiles/assets" 0 "Omitted lockfiles/assets" bash -c 'out=$(BASE=main bash .gate/review.sh --diff); grep -q "+x = 1" <<<"$out" && ! grep -q "+200" <<<"$out" && printf "%s" "$out"'
expect "--diff can filter to a single path" 0 "+x = 1" bash -c 'BASE=main bash .gate/review.sh --diff -- src/core.py'

setup
echo 'a = 1' >src/core.py
git add -A && git commit -qm first
rev1=$(git rev-parse HEAD)
echo 'b = 2' >>src/core.py
expect "--diff <rev> shows only incremental changes" 0 "+b = 2" bash -c 'out=$(bash .gate/review.sh --diff "'"$rev1"'"); ! grep -q "+a = 1" <<<"$out" && printf "%s" "$out"'

# PreToolUse shunt hook (context protection & gate guard).
setup
for skip in 'describe.skipIf(true)' 'describe.runIf(false)' 'describe.concurrent.skipIf(true)' 'describe.concurrent.skip' 'suite.skip' 'describe.concurrent.only' 'describe.if(false)' 'describe.todoIf(true)'; do
  setup
  mkdir tests
  printf 'describe("g", () => {\ntest("a", () => {})\n})\n' >tests/a.test.ts
  git add -A
  git commit -qm suite
  git branch -qf main HEAD
  printf '%s("g", () => {\ntest("a", () => {})\n})\n' "$skip" >tests/a.test.ts
  expect "$skip fails" 1 "skip added" guard
done

seq 10 >src/small.py
seq 400 >src/large.py
seq 50 >bun.lock
# shellcheck disable=SC2329
shunt() { printf '%s' "$1" | python3 -I .gate/hooks/shunt.py; }
expect "shunt allows reading a small file" 0 "" bash -c '[ -z "$(printf "{\"tool_name\":\"Read\",\"tool_input\":{\"file_path\":\"src/small.py\"}}" | python3 -I .gate/hooks/shunt.py)" ]'
expect "shunt blocks unbounded Read on a large file" 0 "dotgate-reader" shunt '{"tool_name":"Read","tool_input":{"file_path":"src/large.py"}}'
expect "shunt allows bounded Read on a large file" 0 "" bash -c '[ -z "$(printf "{\"tool_name\":\"Read\",\"tool_input\":{\"file_path\":\"src/large.py\",\"offset\":1,\"limit\":100}}" | python3 -I .gate/hooks/shunt.py)" ]'
expect "shunt exempts dotgate-reader on large files" 0 "" bash -c '[ -z "$(printf "{\"tool_name\":\"Read\",\"agent_type\":\"dotgate-reader\",\"tool_input\":{\"file_path\":\"src/large.py\"}}" | python3 -I .gate/hooks/shunt.py)" ]'
expect "shunt blocks direct Read of lockfiles" 0 "permissionDecision" shunt '{"tool_name":"Read","tool_input":{"file_path":"bun.lock"}}'
expect "shunt exempts dotgate-reader on lockfiles" 0 "" bash -c '[ -z "$(printf "{\"tool_name\":\"Read\",\"agent_type\":\"dotgate-reader\",\"tool_input\":{\"file_path\":\"bun.lock\"}}" | python3 -I .gate/hooks/shunt.py)" ]'
expect "shunt blocks git push --no-verify" 0 "no-verify" shunt '{"tool_name":"Bash","tool_input":{"command":"git push --no-verify origin main"}}'
expect "shunt allows normal git push" 0 "" bash -c '[ -z "$(printf "{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"git push origin feat\"}}" | python3 -I .gate/hooks/shunt.py)" ]'
# $1: "blocks" or "allows"; $2: a shell command, as the agent would send it.
# shellcheck disable=SC2329
bash_hook() {
  local out
  out=$(python3 -I -c 'import json, sys; print(json.dumps({"tool_name": "Bash", "tool_input": {"command": sys.argv[1]}}))' "$2" |
    python3 -I .gate/hooks/shunt.py)
  case $1 in
    blocks) [[ $out == *no-verify* ]] ;;
    allows) [ -z "$out" ] ;;
  esac
}
while IFS= read -r command; do
  expect "shunt blocks: $command" 0 "" bash_hook blocks "$command"
done <<'CASES'
git commit -n -m x
git commit -nm "fix"
git commit -anm x
git commit -m x -n
git commit -m "a; b" -n
git -c user.name=x commit -n -m x
CASES
while IFS= read -r command; do
  expect "shunt allows: $command" 0 "" bash_hook allows "$command"
done <<'CASES'
git commit -m "add -n flag"
git commit -m 'explain -n'
git commit -m fix && git log -n 1
git commit -F msg.txt | head -n 5
git commit --no-edit
git commit -mnotes
git push -n origin feat
git log --grep commit -n 1
CASES
expect "shunt blocks raw cat of lockfiles" 0 "permissionDecision" shunt '{"tool_name":"Bash","tool_input":{"command":"cat bun.lock"}}'
expect "shunt allows grep on lockfiles" 0 "" bash -c '[ -z "$(printf "{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"cat bun.lock | grep zod\"}}" | python3 -I .gate/hooks/shunt.py)" ]'
expect "DOTGATE_SHUNT=0 disables shunt" 0 "" bash -c '[ -z "$(printf "{\"tool_name\":\"Read\",\"tool_input\":{\"file_path\":\"src/large.py\"}}" | DOTGATE_SHUNT=0 python3 -I .gate/hooks/shunt.py)" ]'
expect "shunt fails open on invalid JSON" 0 "" bash -c '[ -z "$(printf "not-json" | python3 -I .gate/hooks/shunt.py)" ]'

exit "$failed"
