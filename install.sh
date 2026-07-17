#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  install.sh [--target codex|claude|all] [--dest PROJECT_ROOT]

Defaults:
  --target all

Default destinations (global):
  codex  -> ${CODEX_HOME:-$HOME/.codex}/skills/remote-server-cowork
  claude -> $HOME/.claude/skills/remote-server-cowork

When --dest is provided, it is treated as a project root directory.
The script will install into <dest>/.claude/skills/ or <dest>/.codex/skills/
depending on the target. This is useful for project-local skill installation.

Examples:
  bash install.sh                            # install globally for both
  bash install.sh --target claude            # install globally for Claude Code
  bash install.sh --target claude --dest .   # install into ./.claude/skills/
  bash install.sh --target all --dest Debug  # install into Debug/.claude/skills/ and Debug/.codex/skills/
USAGE
}

target="all"
dest=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --target)
      target="${2:-}"
      shift 2
      ;;
    --dest)
      dest="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

case "$target" in
  codex|claude|all) ;;
  *)
    echo "Invalid --target: $target" >&2
    usage >&2
    exit 2
    ;;
esac

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
skill_name="remote-server-cowork"
src="$script_dir/skill/$skill_name"

if [ ! -f "$src/SKILL.md" ]; then
  echo "Skill source not found: $src" >&2
  exit 1
fi

install_one() {
  local root="$1"
  local label="$2"
  local dst="$root/$skill_name"

  mkdir -p "$root"
  rm -rf "$dst"
  cp -R "$src" "$dst"
  chmod +x "$dst/scripts/"*.sh 2>/dev/null || true
  echo "Installed $skill_name for $label: $dst"
}

resolve_root() {
  local platform="$1"
  if [ -n "$dest" ]; then
    echo "$dest/.$platform/skills"
  elif [ "$platform" = "codex" ]; then
    echo "${CODEX_HOME:-$HOME/.codex}/skills"
  else
    echo "$HOME/.claude/skills"
  fi
}

if [ "$target" = "codex" ]; then
  install_one "$(resolve_root codex)" "Codex"
elif [ "$target" = "claude" ]; then
  install_one "$(resolve_root claude)" "Claude Code"
else
  install_one "$(resolve_root codex)" "Codex"
  install_one "$(resolve_root claude)" "Claude Code"
fi
