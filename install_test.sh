#!/usr/bin/env bash
# Installing, then updating from a newer template, in throwaway directories.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failed=0
# No terminal, or running this from one would stop at the agent prompt.
export INSTALL_TTY=$tmp/no-terminal

check() {
  local name=$1
  shift
  if "$@"; then
    echo "ok   $name"
  else
    echo "FAIL $name"
    failed=1
  fi
}
# shellcheck disable=SC2329
holds() { [ -f "$1" ] && [ "$(cat "$1")" = "$2" ]; }
# shellcheck disable=SC2329
absent() { [ ! -e "$1" ]; }
# shellcheck disable=SC2329
refused() { ! run 2>/dev/null; }

# A copy of the installer beside a small template, to change between runs.
src=$tmp/src dest=$tmp/dest
mkdir -p "$src/template/.gate" "$dest"
cp "$here/install.sh" "$src/"
for f in same changed custom both gone gone-custom deleted; do
  echo v1 >"$src/template/$f"
done
echo v1 >"$src/template/.gate/script.sh"
run() { bash "$src/install.sh" "$dest" >"$tmp/out"; }

run
check "installs" holds "$dest/changed" v1
check "records what it installed" test -s "$dest/.gate/manifest"

echo mine >"$dest/custom"
echo mine >"$dest/both"
echo mine >"$dest/gone-custom"
rm "$dest/deleted"
for f in changed both deleted; do echo v2 >"$src/template/$f"; done
rm "$src/template/gone" "$src/template/gone-custom"
echo v1 >"$src/template/new"
run

check "updates an untouched file" holds "$dest/changed" v2
check "adds a new file" holds "$dest/new" v1
check "keeps a customised file the template did not change" holds "$dest/custom" mine
check "without a copy beside it" absent "$dest/custom.agent-config-new"
check "keeps a customised file the template changed" holds "$dest/both" mine
check "with the new version beside it" holds "$dest/both.agent-config-new" v2
check "removes an untouched file the template dropped" absent "$dest/gone"
check "keeps a customised one" holds "$dest/gone-custom" mine
check "does not bring back a deleted file" absent "$dest/deleted"

cp "$dest/.gate/manifest" "$tmp/before"
run
check "a second run changes nothing" cmp -s "$tmp/before" "$dest/.gate/manifest"
check "and says so" grep -q "Already up to date" "$tmp/out"

printf 'v2\r\n' >"$dest/changed"
echo v3 >"$src/template/changed"
run
check "CRLF alone is not a customisation" holds "$dest/changed" v3

echo victim >"$tmp/victim"
printf '%s  ../victim\n' "$(echo victim | git hash-object --stdin)" >>"$dest/.gate/manifest"
run
check "ignores a manifest path outside the repository" holds "$tmp/victim" victim

# Links in the repository must never lead a write or a delete outside it.
fresh() {
  rm -rf "$dest" "$tmp/out-dir" "$src/template"
  mkdir -p "$dest" "$tmp/out-dir" "$src/template/.gate" "$src/template/sub"
  echo v1 >"$src/template/file"
  echo v1 >"$src/template/sub/inner"
  echo v1 >"$src/template/.gate/script.sh"
  echo keep >"$tmp/victim"
}

fresh
ln -s "$tmp/victim" "$dest/file"
run
check "does not write through a linked file" holds "$tmp/victim" keep
check "and says why" grep -q "symlink" "$tmp/out"

fresh
ln -s "$tmp/created" "$dest/file"
run
check "does not create the target of a dangling link" absent "$tmp/created"

fresh
ln -s "$tmp/out-dir" "$dest/sub"
run
check "does not write into a linked directory" absent "$tmp/out-dir/inner"

fresh
run
rm "$src/template/sub/inner"
rmdir "$src/template/sub"
mv "$dest/sub/inner" "$tmp/out-dir/inner"
rmdir "$dest/sub"
ln -s "$tmp/out-dir" "$dest/sub"
run
check "does not delete through a linked directory" holds "$tmp/out-dir/inner" v1

fresh
echo mine >"$dest/file"
ln -s "$tmp/victim" "$dest/file.agent-config-new"
run
check "replaces a link where the new version goes" holds "$tmp/victim" keep

fresh
mkdir "$dest/.gate"
ln -s "$tmp/victim" "$dest/.gate/manifest"
check "refuses a linked manifest" refused
check "without writing through it" holds "$tmp/victim" keep

fresh
ln -s "$tmp/out-dir" "$dest/.gate"
check "refuses a linked .gate" refused
check "without writing into it" absent "$tmp/out-dir/manifest"

# Piped, the installer asks the repository for its latest release.
fresh
git init -q -b main "$tmp/remote"
git -C "$tmp/remote" -c user.email=t@e -c user.name=t commit -qm one --allow-empty
mkdir -p "$tmp/pkg/repo" && cp -r "$src/template" "$tmp/pkg/repo/"
tar -czf "$tmp/repo.tgz" -C "$tmp/pkg" repo
piped() {
  rm -rf "$dest" && mkdir "$dest"
  piped_again
}
piped_again() {
  REPO_URL=$tmp/remote TARBALL_URL=file://$tmp/repo.tgz bash -s -- "$dest" <"$here/install.sh" >"$tmp/out" 2>&1
}
# shellcheck disable=SC2329
no_release() { ! piped && grep -q "No release" "$tmp/out"; }

# A project may have a template/ of its own: piped, it must not be installed.
mkdir -p "$tmp/project/template" && echo theirs >"$tmp/project/template/theirs"
cd "$tmp/project"

check "without a release, says so and stops" no_release
for tag in v0.2.0 v0.9.0 v0.10.0 v0.11.0-rc1 other; do git -C "$tmp/remote" tag "$tag"; done
piped
check "takes the highest release, not a candidate" holds "$dest/.gate/version" v0.10.0
piped_again
check "names the version when nothing changes" grep -q "Already up to date (v0.10.0)" "$tmp/out"
echo v0.9.0 >"$dest/.gate/version"
piped_again
check "says which version it came from" grep -q "v0.9.0 -> v0.10.0" "$tmp/out"
REF=main piped
check "REF picks something else" holds "$dest/.gate/version" main
check "ignores a template/ in the current directory" absent "$dest/theirs"

# Choosing the agents.
fresh
mkdir -p "$src/template/.claude" "$src/template/.qwen" "$src/template/.continue"
for f in AGENTS.md GEMINI.md .aider.conf.yml .claude/CLAUDE.md .qwen/settings.json .continue/agents.md; do
  echo v1 >"$src/template/$f"
done
choose() { bash "$src/install.sh" "$@" "$dest" >"$tmp/out" 2>&1; }
reset() { rm -rf "$dest" && mkdir "$dest"; }
# shellcheck disable=SC2329
only_claude() {
  [ -f "$dest/.claude/CLAUDE.md" ] && [ -f "$dest/AGENTS.md" ] && absent "$dest/GEMINI.md" &&
    absent "$dest/.qwen" && absent "$dest/.continue" && absent "$dest/.aider.conf.yml"
}

reset && choose
check "without a terminal, installs every agent" test -f "$dest/GEMINI.md" -a -f "$dest/.claude/CLAUDE.md"
reset && choose --agents claude
check "installs only the chosen agents" only_claude
check "remembers the choice" holds "$dest/.gate/agents" claude
choose
check "an update keeps the choice" only_claude
choose --agents gemini,qwen
check "adds the newly chosen" test -f "$dest/GEMINI.md" -a -f "$dest/.qwen/settings.json"
check "removes the dropped, if untouched" absent "$dest/.claude/CLAUDE.md"
echo mine >"$dest/GEMINI.md"
choose --agents none
check "keeps a dropped file that was customised" holds "$dest/GEMINI.md" mine
check "none leaves the general files" test -f "$dest/AGENTS.md" -a ! -e "$dest/.qwen/settings.json"

# The checkbox list, fed the keys a terminal would send.
keys() {
  reset
  printf '%b' "$1" >"$tmp/tty"
  INSTALL_TTY=$tmp/tty choose
}
# shellcheck disable=SC2329
picked() { keys "$1" && holds "$dest/.gate/agents" "$2"; }
check "Enter keeps every agent checked" picked '\n' "claude gemini qwen aider continue cursor opencode"
check "space unchecks the current one" picked ' \n' "gemini qwen aider continue cursor opencode"
check "arrows move" picked '\e[B \e[B\e[B\e[A \n' "claude aider continue cursor opencode"
check "j, k and numbers work too" picked 'jj k 567\n' "claude aider"
check "a unchecks all" picked 'a\n' none
check "a again checks all" picked 'aa\n' "claude gemini qwen aider continue cursor opencode"
check "draws the boxes" grep -q '\[x\] claude' "$tmp/out"
keys ' \n'
check "and the empty ones" grep -q '\[ \] claude' "$tmp/out"
# shellcheck disable=SC2329
gone() { ! keys ' ' && absent "$dest/AGENTS.md"; }
check "a terminal that closes installs nothing" gone

# CI / NONINTERACTIVE skips terminal prompts cleanly.
reset
printf ' ' >"$tmp/tty"
CI=true INSTALL_TTY=$tmp/tty choose
check "CI=true skips interactive prompts" holds "$dest/.gate/agents" "claude gemini qwen aider continue cursor opencode"

# Subagent model & effort configuration (flags, interactive prompt, persistence across updates).
mkdir -p "$src/template/.claude/agents" "$src/template/.opencode/agents" "$src/template/.cursor/agents"
cp "$here/template/.claude/agents/"*.md "$src/template/.claude/agents/"
cp "$here/template/.opencode/agents/"*.md "$src/template/.opencode/agents/"
cp "$here/template/.cursor/agents/"*.md "$src/template/.cursor/agents/"

reset
choose --agents claude,opencode,cursor \
  --subagent claude:general:haiku:low \
  --subagent claude:security:opus:max \
  --subagent claude:reader:sonnet:low \
  --subagent opencode:general:openai/gpt-5:low \
  --subagent cursor:general:fast
check "applies claude general model and effort" grep -q '^model: haiku$' "$dest/.claude/agents/dotgate-reviewer.md"
check "applies claude general effort" grep -q '^effort: low$' "$dest/.claude/agents/dotgate-reviewer.md"
check "applies claude security model" grep -q '^model: opus$' "$dest/.claude/agents/dotgate-security-reviewer.md"
check "applies claude security effort" grep -q '^effort: max$' "$dest/.claude/agents/dotgate-security-reviewer.md"
check "applies claude reader model" grep -q '^model: sonnet$' "$dest/.claude/agents/dotgate-reader.md"
check "applies opencode model#effort" grep -q '^model: openai/gpt-5#low$' "$dest/.opencode/agents/dotgate-reviewer.md"
check "applies cursor model" grep -q '^model: fast$' "$dest/.cursor/agents/dotgate-reviewer.md"
check "persists subagent choices" test -s "$dest/.gate/subagents"

# Updating the template preserves user subagent choices without conflict.
echo "# updated prompt" >>"$src/template/.claude/agents/dotgate-reviewer.md"
choose
check "update keeps custom model without conflict" grep -q '^model: haiku$' "$dest/.claude/agents/dotgate-reviewer.md"
check "update brings new prompt text" grep -q '# updated prompt' "$dest/.claude/agents/dotgate-reviewer.md"
check "update creates no conflict file" absent "$dest/.claude/agents/dotgate-reviewer.md.agent-config-new"

# Interactive subagent model/effort prompt works from TTY.
reset
printf 'sonnet\nhigh\nopus\nmax\nhaiku\nlow\n' >"$tmp/subtty"
SUBAGENT_TTY=$tmp/subtty INSTALL_TTY=$tmp/subtty choose --agents claude
check "interactive prompt sets claude general effort" grep -q '^effort: high$' "$dest/.claude/agents/dotgate-reviewer.md"
check "interactive prompt sets claude security model" grep -q '^model: opus$' "$dest/.claude/agents/dotgate-security-reviewer.md"
check "interactive prompt sets claude reader model" grep -q '^model: haiku$' "$dest/.claude/agents/dotgate-reader.md"

# shellcheck disable=SC2329
rejected() { ! choose --agents cluade && absent "$dest/AGENTS.md"; }
reset
check "an unknown agent installs nothing" rejected

# shellcheck disable=SC2329
bad_effort() { ! choose --agents claude --subagent claude:general:sonnet:turbo && absent "$dest/AGENTS.md"; }
reset
check "an invalid effort is rejected" bad_effort

exit "$failed"
