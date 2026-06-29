#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  install.sh [--target codex|claude|all] [--dest DIR]

Defaults:
  --target all

Default destinations:
  codex  -> ${CODEX_HOME:-$HOME/.codex}/skills
  claude -> $HOME/.claude/skills

When --dest is provided, it is used as the skills root for the selected target.
For --target all, --dest is not allowed because Codex and Claude normally use different roots.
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

if [ "$target" = "all" ] && [ -n "$dest" ]; then
  echo "--dest cannot be used with --target all" >&2
  exit 2
fi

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

if [ "$target" = "codex" ]; then
  root="${dest:-${CODEX_HOME:-$HOME/.codex}/skills}"
  install_one "$root" "Codex"
elif [ "$target" = "claude" ]; then
  root="${dest:-$HOME/.claude/skills}"
  install_one "$root" "Claude Code"
else
  install_one "${CODEX_HOME:-$HOME/.codex}/skills" "Codex"
  install_one "$HOME/.claude/skills" "Claude Code"
fi
