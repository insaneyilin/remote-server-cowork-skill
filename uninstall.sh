#!/usr/bin/env bash
set -euo pipefail

skill_name="remote-server-cowork"
rm -rf "${CODEX_HOME:-$HOME/.codex}/skills/$skill_name"
rm -rf "$HOME/.claude/skills/$skill_name"
echo "Removed $skill_name from Codex and Claude Code default skill roots."
