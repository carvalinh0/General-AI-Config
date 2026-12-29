#!/usr/bin/env bash
# Installs the agent configuration into a repository, or updates it: run the same
# command again. .gate/manifest records what was delivered, so a file you have
# not touched is updated in place. One you changed is never overwritten: if the
# template changed too, its version goes beside it, as <file>.agent-config-new.
#
#   curl -fsSL https://raw.githubusercontent.com/carvalinh0/dotgate/main/install.sh | bash
#   ... | bash -s -- /path/to/repo
#   ... | bash -s -- --agents claude,gemini
#   ... | bash -s -- --agents claude --subagent claude:general:sonnet:medium --subagent claude:security:opus:high
#
# --agents takes a list, all or none; without it the terminal is asked, once.
# --subagent <agent>:<general|security|reader>:<model>[:<effort>] sets subagent
# model and effort (repeatable). --configure-subagents re-prompts on update.
# Set CI=true or NONINTERACTIVE=1 to skip all interactive prompts.
# Without a path, installs into the current directory. Takes the latest release;
# REF picks a branch or tag instead. From a clone, takes what is checked out.
set -euo pipefail

repo=carvalinh0/dotgate
# Read here: inside a function, bash names a piped script "main".
self=${BASH_SOURCE[0]:-}
# Agents that need files of their own; the others read AGENTS.md.
known="claude gemini qwen aider continue cursor opencode"

# A public repository needs only curl; a private one, an authenticated gh.
download() {
  local url=${TARBALL_URL:-https://github.com/$repo/archive/$1.tar.gz}
  curl -fsSL "$url" -o "$2" 2>/dev/null && return 0
  command -v gh >/dev/null && gh api "repos/$repo/tarball/$1" >"$2" 2>/dev/null
}

# The highest vX.Y.Z tag, empty if there is none.
latest_release() {
  local tags
  tags=$(GIT_TERMINAL_PROMPT=0 git ls-remote --tags --refs "${REPO_URL:-https://github.com/$repo}" 2>/dev/null |
    sed 's#.*refs/tags/##') ||
    tags=$(gh api "repos/$repo/tags" --jq '.[].name' 2>/dev/null) || return 1
  printf '%s\n' "$tags" | { grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' || true; } |
    sort -t. -k1.2,1n -k2,2n -k3,3n | tail -1
}

# Sets `src` and `version`: the template beside this script in a clone,
# downloaded otherwise.
find_template() {
  if [ -n "$self" ] && [ -d "$(dirname "$self")/template" ]; then
    src=$(cd "$(dirname "$self")/template" && pwd)
    version=$(git -C "$src" describe --tags --always --dirty 2>/dev/null) || version=unknown
    return
  fi
  version=${REF:-}
  [ -n "$version" ] || version=$(latest_release) || version=""
  [ -n "$version" ] || {
    echo "No release of $repo found. Set REF to a branch or tag, such as REF=main." >&2
    exit 1
  }
  download "$version" "$tmp/repo.tar.gz" || {
    echo "Could not download $repo at $version." >&2
    exit 1
  }
  mkdir "$tmp/repo"
  tar -xzf "$tmp/repo.tar.gz" -C "$tmp/repo" --strip-components=1
  src=$tmp/repo/template
  [ -d "$src" ] || { echo "No template/ in $repo at $version" >&2; exit 1; }
}

# Ignoring CR, or a CRLF checkout would look like a customisation.
hash_of() { tr -d '\r' <"$1" | git hash-object --stdin; }

# The hash delivered last time, empty if none.
recorded() {
  [ -f "$manifest" ] || return 0
  awk -v path="$1" 'substr($0, index($0, "  ") + 2) == path { print $1 }' "$manifest"
}

# Terminal styles: disabled when not a TTY, NO_COLOR is set, or TERM=dumb.
c_bold="" c_dim="" c_cyan="" c_green="" c_yellow="" c_red="" c_blue="" c_reset=""
cursor_hidden=0
init_colors() {
  local fd=${1:-1}
  if [ -t "$fd" ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-}" != dumb ]; then
    c_bold=$'\033[1m' c_dim=$'\033[2m' c_cyan=$'\033[36m' c_green=$'\033[32m'
    c_yellow=$'\033[33m' c_red=$'\033[31m' c_blue=$'\033[34m' c_reset=$'\033[0m'
  else
    c_bold="" c_dim="" c_cyan="" c_green="" c_yellow="" c_red="" c_blue="" c_reset=""
  fi
}

cleanup() {
  [ "$cursor_hidden" = 0 ] || printf '\033[?25h' >&2
  [ -z "${tmp:-}" ] || rm -rf "$tmp"
}

die() {
  init_colors 2
  printf '  %s✗%s %s\n' "$c_red" "$c_reset" "$1" >&2
  exit 1
}

report() {
  local kind=$1 msg=$2 sym color
  case $kind in
    added)    sym="+" color=$c_green  n_added=$((n_added + 1)) ;;
    updated)  sym="~" color=$c_blue   n_updated=$((n_updated + 1)) ;;
    conflict) sym="!" color=$c_yellow n_conflict=$((n_conflict + 1)) ;;
    removed)  sym="-" color=$c_red    n_removed=$((n_removed + 1)) ;;
    kept)     sym="·" color=$c_dim    n_kept=$((n_kept + 1)) ;;
    skipped)  sym="·" color=$c_dim    n_skipped=$((n_skipped + 1)) ;;
    *)        sym=" " color="" ;;
  esac
  printf '  %s%s %-9s%s %s\n' "$color" "$sym" "$kind" "$c_reset" "$msg"
  changes=$((changes + 1))
}

# Whether the path, or a directory on the way to it inside the repository, is a
# symlink: following one could write or delete outside.
linked() {
  local path=$1 part rest=$2
  while [ -n "$rest" ]; do
    part=${rest%%/*}
    path=$path/$part
    [ ! -L "$path" ] || return 0
    case $rest in */*) rest=${rest#*/} ;; *) rest= ;; esac
  done
  return 1
}

sync_file() {
  local rel=$1 target=$2/$1 new old current
  new=$(hash_of "$src/$rel")
  old=$(recorded "$rel")
  echo "$new  $rel" >>"$tmp/manifest"
  if linked "$2" "$rel"; then
    report skipped "$rel  (a symlink is in the way: compare it by hand)"
    return
  fi
  if [ ! -e "$target" ]; then
    if [ -z "$old" ]; then
      mkdir -p "$(dirname "$target")"
      cp -p "$src/$rel" "$target"
      report added "$rel"
    elif [ "$old" != "$new" ]; then
      report skipped "$rel  (deleted here, changed in the template)"
    fi
    return
  fi
  current=$(hash_of "$target")
  if [ "$current" = "$new" ] || [ "$old" = "$new" ]; then
    return
  fi
  if [ "$current" = "$old" ]; then
    cp -p "$src/$rel" "$target"
    report updated "$rel"
  else
    rm -f "$target.agent-config-new"
    cp -p "$src/$rel" "$target.agent-config-new"
    report conflict "$rel  (see $rel.agent-config-new)"
  fi
}

# Files delivered before and no longer in the template.
drop_removed() {
  local dest=$1 old rel
  [ -f "$manifest" ] || return 0
  while read -r old rel; do
    # The manifest is a file in the repository: never follow it outside.
    case /$rel/ in //* | */../*) continue ;; esac
    if [ -e "$src/$rel" ] || linked "$dest" "$rel" || [ ! -f "$dest/$rel" ]; then continue; fi
    if [ "$(hash_of "$dest/$rel")" = "$old" ]; then
      rm "$dest/$rel"
      report removed "$rel"
    else
      report kept "$rel  (gone from the template, changed here)"
    fi
  done <"$manifest"
}

# The files only one agent reads, as paths in the template.
files_of() {
  case $1 in
    claude) echo .claude ;;
    gemini) echo GEMINI.md ;;
    qwen) echo .qwen ;;
    aider) echo .aider.conf.yml ;;
    continue) echo .continue ;;
    cursor) echo .cursor ;;
    opencode) echo .opencode ;;
  esac
}

# "1, gemini" or "all" or "none" as agent names, in the order of `known`.
parse_agents() {
  local words name word i chosen=" "
  read -ra words <<<"${1//,/ }"
  [ "${#words[@]}" -gt 0 ] || words=(all)
  for word in "${words[@]}"; do
    i=0
    case $word in
      all) chosen+="$known " && continue ;;
      none) continue ;;
    esac
    for name in $known; do
      i=$((i + 1))
      if [ "$word" = "$name" ] || [ "$word" = "$i" ]; then
        chosen+="$name "
        continue 2
      fi
    done
    echo "Unknown agent: $word. Choose from: $known, all, none." >&2
    return 1
  done
  words=()
  for name in $known; do
    case $chosen in *" $name "*) words+=("$name") ;; esac
  done
  echo "${words[*]:-none}"
}

hint_of() {
  case $1 in
    claude) echo "CLAUDE.md, permissions, skills, subagents" ;;
    gemini) echo "GEMINI.md" ;;
    qwen) echo ".qwen/settings.json" ;;
    aider) echo ".aider.conf.yml" ;;
    continue) echo ".continue/rules/agents.md" ;;
    cursor) echo ".cursor/agents/ subagents" ;;
    opencode) echo ".opencode/agents/ subagents" ;;
  esac
}

is_interactive() {
  local tty=${INSTALL_TTY:-/dev/tty}
  [ -z "${CI:-}" ] && [ -z "${NONINTERACTIVE:-}" ] && { : <"$tty"; } 2>/dev/null
}

default_subagent() {
  case "$1:$2" in
    claude:general) echo "sonnet:medium" ;;
    claude:security) echo "inherit:high" ;;
    claude:reader) echo "haiku:low" ;;
    opencode:general) echo "anthropic/claude-sonnet-5-5:medium" ;;
    opencode:security) echo "anthropic/claude-opus-5-6:high" ;;
    opencode:reader) echo "anthropic/claude-haiku-4-5:low" ;;
    cursor:general) echo "sonnet:" ;;
    cursor:security) echo "inherit:" ;;
    cursor:reader) echo "haiku:" ;;
  esac
}

subagent_file() {
  local dir file
  case $1 in
    claude) dir=.claude/agents ;;
    opencode) dir=.opencode/agents ;;
    cursor) dir=.cursor/agents ;;
    *) return 1 ;;
  esac
  case $2 in
    general) file=dotgate-reviewer.md ;;
    security) file=dotgate-security-reviewer.md ;;
    reader) file=dotgate-reader.md ;;
    *) return 1 ;;
  esac
  echo "$dir/$file"
}

validate_subagent_spec() {
  local spec=$1 agent role model effort rest
  IFS=: read -r agent role model effort rest <<<"$spec"
  [ -z "$rest" ] || die "Invalid --subagent spec '$spec' (expected agent:role:model[:effort])"
  case $agent in claude | opencode | cursor) ;; *) die "Agent '$agent' has no configurable subagents (use claude, opencode or cursor)" ;; esac
  case $role in general | security | reader) ;; *) die "Subagent role '$role' must be general, security or reader" ;; esac
  [ -n "$model" ] || die "Subagent model cannot be empty in '$spec'"
  if [ "$agent" = claude ] && [ -n "$effort" ]; then
    case $effort in low | medium | high | max) ;; *) die "Claude effort must be low, medium, high or max (got '$effort')" ;; esac
  fi
  if [ "$agent" = opencode ] && [ -n "$effort" ]; then
    case $effort in low | medium | high | max | none) ;; *) die "OpenCode effort must be low, medium, high, max or none (got '$effort')" ;; esac
  fi
}

# Read saved value for <agent>:<role> from a subagents config file (empty if unset).
saved_subagent() {
  local file=$1 key="$2:$3" line
  [ -f "$file" ] || return 0
  while IFS= read -r line; do
    case $line in "$key":*) echo "${line#"$key":}"; return 0 ;; esac
  done <"$file"
}

# Ask the user for subagent model/effort for selected providers that ship subagents.
configure_subagents() {
  local agents=$1 dest=$2 reconfigure=$3 overrides_file=$4 out_file=$5
  local tty=${SUBAGENT_TTY:-${INSTALL_TTY:-/dev/tty}} agent role def def_m def_e cur m e ans
  local saved=$dest/.gate/subagents
  local interactive=0
  if is_interactive && { [ "$reconfigure" = 1 ] || [ ! -f "$saved" ]; }; then
    interactive=1
  fi
  : >"$out_file"
  local opened_tty=0
  for agent in claude opencode cursor; do
    case " $agents " in *" $agent "*) ;; *) continue ;; esac
    [ -f "$src/$(subagent_file "$agent" general)" ] || continue
    local prompt_this=0
    if [ "$interactive" = 1 ] && [ ! -s "$overrides_file" ]; then
      prompt_this=1
    elif [ "$interactive" = 1 ] && [ "$reconfigure" = 1 ]; then
      prompt_this=1
    fi
    if [ "$prompt_this" = 1 ] && [ "$opened_tty" = 0 ]; then
      exec 4<"$tty"
      opened_tty=1
      init_colors 2
    fi
    if [ "$prompt_this" = 1 ]; then
      printf '\n  %sSubagents for %s%s %s(Enter keeps default)%s\n' "$c_bold" "$agent" "$c_reset" "$c_dim" "$c_reset" >&2
    fi
    for role in general security reader; do
      [ -f "$src/$(subagent_file "$agent" "$role")" ] || continue
      def=$(default_subagent "$agent" "$role")
      cur=$(saved_subagent "$overrides_file" "$agent" "$role")
      [ -n "$cur" ] || cur=$(saved_subagent "$saved" "$agent" "$role")
      [ -n "$cur" ] || cur=$def
      case $cur in
        *:*) def_m=${cur%%:*}; def_e=${cur#*:} ;;
        *) def_m=$cur; def_e=${def#*:} ;;
      esac
      m=$def_m
      e=$def_e
      if [ "$prompt_this" = 1 ]; then
        local hint=""
        case $agent in
          claude) hint="sonnet/opus/haiku/inherit" ;;
          opencode) hint="provider/model" ;;
          cursor) hint="model/inherit" ;;
        esac
        printf '    %s model [%s] (%s): ' "$role" "$def_m" "$hint" >&2
        if IFS= read -r ans <&4; then
          ans=${ans%$'\r'}
          [ -z "$ans" ] || m=$ans
        else
          prompt_this=0
        fi
        if [ "$prompt_this" = 1 ] && { [ "$agent" = claude ] || [ "$agent" = opencode ]; }; then
          local ehint="low/medium/high/max"
          [ "$agent" != opencode ] || ehint="low/medium/high/max/none"
          printf '    %s effort [%s] (%s): ' "$role" "$def_e" "$ehint" >&2
          if IFS= read -r ans <&4; then
            ans=${ans%$'\r'}
            [ -z "$ans" ] || e=$ans
          else
            prompt_this=0
          fi
        fi
      fi
      validate_subagent_spec "$agent:$role:$m:$e"
      printf '%s:%s:%s:%s\n' "$agent" "$role" "$m" "$e" >>"$out_file"
    done
  done
  [ "$opened_tty" = 0 ] || exec 4<&-
}

# Patch frontmatter in `$src` before hashing so updates preserve user choices.
apply_subagents() {
  local cfg=$1 agent role m e rel path model_val
  [ -s "$cfg" ] || return 0
  while IFS=: read -r agent role m e; do
    [ -n "$agent" ] || continue
    rel=$(subagent_file "$agent" "$role") || continue
    path=$src/$rel
    [ -f "$path" ] || continue
    if [ "$agent" = opencode ]; then
      model_val=$m
      [ -z "$e" ] || [ "$e" = none ] || model_val="$m#$e"
      awk -v mv="$model_val" '
        NR == 1 && $0 == "---" { in_fm = 1; print; next }
        in_fm && $0 == "---" { in_fm = 0; print; next }
        in_fm && /^model:/ { print "model: " mv; next }
        { print }
      ' "$path" >"$path.tmp" && mv "$path.tmp" "$path"
    elif [ "$agent" = claude ]; then
      awk -v mv="$m" -v ev="$e" '
        NR == 1 && $0 == "---" { in_fm = 1; print; next }
        in_fm && $0 == "---" {
          if (ev != "" && !saw_effort) print "effort: " ev
          in_fm = 0; print; next
        }
        in_fm && /^model:/ { print "model: " mv; next }
        in_fm && /^effort:/ { saw_effort = 1; if (ev != "") print "effort: " ev; next }
        { print }
      ' "$path" >"$path.tmp" && mv "$path.tmp" "$path"
    elif [ "$agent" = cursor ]; then
      awk -v mv="$m" '
        NR == 1 && $0 == "---" { in_fm = 1; print; next }
        in_fm && $0 == "---" { in_fm = 0; print; next }
        in_fm && /^model:/ { print "model: " mv; next }
        { print }
      ' "$path" >"$path.tmp" && mv "$path.tmp" "$path"
    fi
  done <"$cfg"
}

# The list with its boxes; `checked` and `cursor` belong to ask_agents.
draw_agents() {
  local i=0 name box pointer mark_c name_c
  for name in $known; do
    if [ "${checked[i]}" = 0 ]; then
      box="[ ]" mark_c=$c_dim
    else
      box="[x]" mark_c=$c_green
    fi
    if [ "$i" = "$cursor" ]; then
      pointer="${c_cyan}❯${c_reset}" name_c=$c_bold
    else
      pointer=" " name_c=""
    fi
    printf '\r  %s %s%s%s %s%-10s%s %s%s%s\033[K\n' \
      "$pointer" "$mark_c" "$box" "$c_reset" \
      "$name_c" "$name" "$c_reset" \
      "$c_dim" "$(hint_of "$name")" "$c_reset"
    i=$((i + 1))
  done >&2
}

toggle() { checked[$1]=$((1 - checked[$1])); }

# Checks every box, or clears them if all are already checked.
toggle_all() {
  local i to=0
  for i in "${!checked[@]}"; do
    [ "${checked[i]}" = 1 ] || to=1
  done
  for i in "${!checked[@]}"; do checked[i]=$to; done
}

press() {
  local key=$1 count=${#checked[@]}
  case $key in
    k | $'\e[A') cursor=$(((cursor + count - 1) % count)) ;;
    j | $'\e[B') cursor=$(((cursor + 1) % count)) ;;
    " ") toggle "$cursor" ;;
    a) toggle_all ;;
    [1-9]) [ "$key" -gt "$count" ] || toggle $((key - 1)) ;;
  esac
}

# Stdin is the script when piped, so the keys are read from the terminal.
ask_agents() {
  local tty=${INSTALL_TTY:-/dev/tty} key rest cursor=0 name i=0
  local names=() checked=() chosen=()
  is_interactive || {
    echo all
    return
  }
  init_colors 2
  for name in $known; do
    names+=("$name")
    checked+=(1)
  done
  {
    printf '\n  %s%sdotgate%s\n' "$c_bold" "$c_cyan" "$c_reset"
    printf '  %s──────────────────────────────────────────%s\n' "$c_dim" "$c_reset"
    printf '  %sAntigravity, Codex, Copilot, Cursor and others read AGENTS.md automatically.%s\n' "$c_dim" "$c_reset"
    printf '  %sAlso install config files for:%s  %s(↑/↓ move · space toggle · a all · enter ok)%s\n\n' \
      "$c_bold" "$c_reset" "$c_dim" "$c_reset"
  } >&2
  if [ -t 2 ]; then
    printf '\033[?25l' >&2
    cursor_hidden=1
  fi
  exec 3<"$tty"
  draw_agents
  while :; do
    IFS= read -rsn1 key <&3 || {
      [ "$cursor_hidden" = 0 ] || { printf '\033[?25h' >&2; cursor_hidden=0; }
      echo "The terminal closed before the choice was confirmed." >&2
      return 1
    }
    [ -n "$key" ] || break
    if [ "$key" = $'\e' ]; then
      IFS= read -rsn2 -t 1 rest <&3 || rest=""
      key+=$rest
    fi
    press "$key"
    printf '\033[%dA' "${#names[@]}" >&2
    draw_agents
  done
  exec 3<&-
  if [ "$cursor_hidden" = 1 ]; then
    printf '\033[?25h' >&2
    cursor_hidden=0
  fi
  for name in "${names[@]}"; do
    [ "${checked[i]}" = 0 ] || chosen+=("$name")
    i=$((i + 1))
  done
  echo "${chosen[*]:-none}"
}

# The flag, then the last choice, then the question. An install from before the
# choice existed had every agent.
select_agents() {
  local flag=$1 dest=$2 answer
  if [ -n "$flag" ]; then
    answer=$flag
  elif [ -f "$dest/.gate/agents" ]; then
    answer=$(head -n1 "$dest/.gate/agents")
  elif [ -f "$dest/.gate/manifest" ]; then
    answer=all
  else
    answer=$(ask_agents) || return 1
  fi
  parse_agents "$answer"
}

# Narrows `src` to the chosen agents, so that a dropped one counts as removed.
keep_agents() {
  local name
  cp -Rp "$src" "$tmp/selected"
  src=$tmp/selected
  for name in $known; do
    case " $1 " in *" $name "*) ;; *) rm -rf "${src:?}/$(files_of "$name")" ;; esac
  done
}

# Everything runs from here, so a download cut in half runs nothing.
main() {
  local dest="" agents="" file reconfigure_subagents=0
  local subagent_specs=()
  while [ $# -gt 0 ]; do
    case $1 in
      --agents)
        [ -n "${2:-}" ] || { echo "--agents needs a list, all or none" >&2; exit 1; }
        agents=$2
        shift 2
        ;;
      --subagent)
        [ -n "${2:-}" ] || { echo "--subagent needs agent:role:model[:effort]" >&2; exit 1; }
        validate_subagent_spec "$2"
        subagent_specs+=("$2")
        shift 2
        ;;
      --configure-subagents)
        reconfigure_subagents=1
        shift
        ;;
      -*) echo "Unknown option: $1" >&2; exit 1 ;;
      *) dest=$1; shift ;;
    esac
  done
  dest=${dest:-.}
  command -v git >/dev/null || die "Missing tool: git"
  [ -d "$dest" ] || die "Not a directory: $dest"
  dest=$(cd "$dest" && pwd)
  if [ "$dest" = / ] || [ "$dest" = "${HOME:-}" ]; then
    die "Refusing to install into $dest: run it inside a repository."
  fi
  tmp=$(mktemp -d)
  trap cleanup EXIT
  agents=$(select_agents "$agents" "$dest")
  find_template
  keep_agents "$agents"
  manifest=$dest/.gate/manifest
  local previous="" record
  for record in manifest version agents subagents; do
    if linked "$dest" ".gate/$record"; then
      die "Refusing to follow a symlink: $dest/.gate/$record"
    fi
  done
  : >"$tmp/overrides"
  if [ "${#subagent_specs[@]}" -gt 0 ]; then
    local spec
    for spec in "${subagent_specs[@]}"; do
      printf '%s\n' "$spec" >>"$tmp/overrides"
    done
  fi
  configure_subagents "$agents" "$dest" "$reconfigure_subagents" "$tmp/overrides" "$tmp/subagents"
  apply_subagents "$tmp/subagents"
  [ ! -f "$dest/.gate/version" ] || previous=$(head -n1 "$dest/.gate/version")
  local display_ver=$version
  if [ -n "$previous" ] && [ "$previous" != "$version" ]; then
    display_ver="$previous -> $version"
  fi
  init_colors 1
  printf '\n  %s%sdotgate%s  %s%s%s\n' "$c_bold" "$c_cyan" "$c_reset" "$c_dim" "$display_ver" "$c_reset"
  printf '  %s──────────────────────────────────────────%s\n' "$c_dim" "$c_reset"
  printf '  %starget%s   %s\n' "$c_dim" "$c_reset" "$dest"
  printf '  %sagents%s   %s\n\n' "$c_dim" "$c_reset" "${agents// /, }"
  changes=0 n_added=0 n_updated=0 n_conflict=0 n_removed=0 n_kept=0 n_skipped=0
  while IFS= read -r -d '' file; do
    sync_file "${file#"$src"/}" "$dest"
  done < <(find "$src" -type f -print0 | LC_ALL=C sort -z)
  drop_removed "$dest"
  mkdir -p "$dest/.gate"
  sort -k2 "$tmp/manifest" >"$manifest"
  echo "$version" >"$dest/.gate/version"
  echo "$agents" >"$dest/.gate/agents"
  if [ -s "$tmp/subagents" ]; then
    cp "$tmp/subagents" "$dest/.gate/subagents"
  fi
  if [ "$changes" = 0 ]; then
    printf '  %s✓%s Already up to date (%s).\n\n' "$c_green" "$c_reset" "$display_ver"
  else
    local verb="Installed" stats=""
    [ -z "$previous" ] || verb="Updated"
    [ "$n_added" -eq 0 ] || stats+="${stats:+, }${n_added} added"
    [ "$n_updated" -eq 0 ] || stats+="${stats:+, }${n_updated} updated"
    [ "$n_conflict" -eq 0 ] || stats+="${stats:+, }${n_conflict} conflict"
    [ "$n_removed" -eq 0 ] || stats+="${stats:+, }${n_removed} removed"
    [ "$n_kept" -eq 0 ] || stats+="${stats:+, }${n_kept} kept"
    [ "$n_skipped" -eq 0 ] || stats+="${stats:+, }${n_skipped} skipped"
    printf '\n  %s──────────────────────────────────────────%s\n' "$c_dim" "$c_reset"
    printf '  %s✓%s %s%s dotgate%s %s(%s)%s  %s·  %s%s\n\n' \
      "$c_green" "$c_reset" "$c_bold" "$verb" "$c_reset" \
      "$c_dim" "$display_ver" "$c_reset" "$c_dim" "$stats" "$c_reset"
    printf '  %sNext steps:%s\n' "$c_bold" "$c_reset"
    printf '    %s1.%s Open your agent in %s%s%s and ask:\n' "$c_dim" "$c_reset" "$c_cyan" "$dest" "$c_reset"
    printf '       %suse the adopt-agent-config skill%s\n' "$c_bold" "$c_reset"
    if [ "$n_conflict" -gt 0 ]; then
      printf '    %s2.%s Review the %s*.agent-config-new%s files during adoption.\n' "$c_dim" "$c_reset" "$c_yellow" "$c_reset"
    fi
    printf '\n'
  fi
}

main "$@"
