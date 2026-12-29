#!/usr/bin/env bash
# Installs the agent configuration into a repository, or updates it: run the same
# command again. .gate/manifest records what was delivered, so a file you have
# not touched is updated in place. One you changed is never overwritten: if the
# template changed too, its version goes beside it, as <file>.agent-config-new.
#
#   curl -fsSL https://raw.githubusercontent.com/carvalinh0/General-AI-Config/main/install.sh | bash
#   ... | bash -s -- /path/to/repo
#
# Without a path, installs into the current directory. Takes the latest release;
# REF picks a branch or tag instead. From a clone, takes what is checked out.
set -euo pipefail

repo=carvalinh0/General-AI-Config
# Read here: inside a function, bash names a piped script "main".
self=${BASH_SOURCE[0]:-}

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

report() {
  printf '%-9s %s\n' "$1" "$2"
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

# Everything runs from here, so a download cut in half runs nothing.
main() {
  local dest=${1:-.} file
  command -v git >/dev/null || { echo "Missing tool: git" >&2; exit 1; }
  [ -d "$dest" ] || { echo "Not a directory: $dest" >&2; exit 1; }
  dest=$(cd "$dest" && pwd)
  if [ "$dest" = / ] || [ "$dest" = "${HOME:-}" ]; then
    echo "Refusing to install into $dest: run it inside a repository." >&2
    exit 1
  fi
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  find_template
  manifest=$dest/.gate/manifest
  local previous="" record
  for record in manifest version; do
    if linked "$dest" ".gate/$record"; then
      echo "Refusing to follow a symlink: $dest/.gate/$record" >&2
      exit 1
    fi
  done
  [ ! -f "$dest/.gate/version" ] || previous=$(head -n1 "$dest/.gate/version")
  changes=0
  while IFS= read -r -d '' file; do
    sync_file "${file#"$src"/}" "$dest"
  done < <(find "$src" -type f -print0)
  drop_removed "$dest"
  mkdir -p "$dest/.gate"
  sort -k2 "$tmp/manifest" >"$manifest"
  echo "$version" >"$dest/.gate/version"
  if [ -n "$previous" ] && [ "$previous" != "$version" ]; then
    version="$previous -> $version"
  fi
  if [ "$changes" = 0 ]; then
    echo "Already up to date ($version)."
  else
    printf '\nDone (%s). Open your agent in %s and ask it to use the adopt-agent-config skill.\n' "$version" "$dest"
  fi
}

main "$@"
