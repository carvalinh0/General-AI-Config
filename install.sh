#!/usr/bin/env bash
# Installs the agent configuration into a repository without overwriting
# anything. A file that already exists and differs gets the template's version
# beside it, as <file>.agent-config-new, for the adopt-agent-config skill.
#
#   curl -fsSL https://raw.githubusercontent.com/carvalinh0/General-AI-Config/main/install.sh | bash
#   ... | bash -s -- /path/to/repo
#
# Without a path, installs into the current directory. REF picks a branch or tag.
set -euo pipefail

repo=carvalinh0/General-AI-Config

# A public repository needs only curl; a private one, an authenticated gh.
download() {
  local url=${TARBALL_URL:-https://github.com/$repo/archive/$1.tar.gz}
  curl -fsSL "$url" -o "$2" 2>/dev/null && return 0
  command -v gh >/dev/null && gh api "repos/$repo/tarball/$1" >"$2" 2>/dev/null
}

# Sets `src`: the template beside this script in a clone, downloaded otherwise.
find_template() {
  local script=${BASH_SOURCE[0]:-}
  if [ -n "$script" ] && [ -d "$(dirname "$script")/template" ]; then
    src=$(cd "$(dirname "$script")/template" && pwd)
    return
  fi
  download "${REF:-main}" "$tmp/repo.tar.gz" || {
    echo "Could not download $repo. If it is private, run 'gh auth login'." >&2
    exit 1
  }
  mkdir "$tmp/repo"
  tar -xzf "$tmp/repo.tar.gz" -C "$tmp/repo" --strip-components=1
  src=$tmp/repo/template
  [ -d "$src" ] || { echo "No template/ in $repo at ${REF:-main}" >&2; exit 1; }
}

copy_file() {
  local rel=$1 target=$2/$1
  mkdir -p "$(dirname "$target")"
  if [ ! -e "$target" ]; then
    cp -p "$src/$rel" "$target"
    echo "added     $rel"
  elif ! cmp -s "$src/$rel" "$target"; then
    cp -p "$src/$rel" "$target.agent-config-new"
    echo "exists    $rel  (see $rel.agent-config-new)"
  fi
}

# Everything runs from here, so a download cut in half runs nothing.
main() {
  local dest=${1:-.} file
  [ -d "$dest" ] || { echo "Not a directory: $dest" >&2; exit 1; }
  dest=$(cd "$dest" && pwd)
  if [ "$dest" = / ] || [ "$dest" = "${HOME:-}" ]; then
    echo "Refusing to install into $dest: run it inside a repository." >&2
    exit 1
  fi
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  find_template
  while IFS= read -r -d '' file; do
    copy_file "${file#"$src"/}" "$dest"
  done < <(find "$src" -type f -print0)
  printf '\nDone. Open your agent in %s and ask it to use the adopt-agent-config skill.\n' "$dest"
}

main "$@"
