#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: pull_results.sh <ssh-host> <remote-task-dir> <local-task-dir> [options]

Pull results from a remote task directory to local.

Arguments:
  ssh-host         SSH host alias or address
  remote-task-dir  Remote directory to pull from (e.g. /mnt/workspace/task/results)
  local-task-dir   Local directory to pull into

Options:
  --include GLOB   Only pull files matching this glob (can repeat)
  --subdir DIR     Pull a specific subdirectory instead of the whole remote-task-dir
  --dry-run        Show what would be transferred without actually doing it

By default, pulls the entire remote-task-dir preserving directory structure.

Examples:
  pull_results.sh gpu-dev /mnt/workspace/task/results ./results/from_remote
  pull_results.sh gpu-dev /mnt/workspace/task ./local-task --subdir results
  pull_results.sh gpu-dev /mnt/workspace/task ./local-task --include "*.json" --include "*.log"
USAGE
}

if [ "$#" -lt 3 ]; then
  usage >&2
  exit 2
fi

host="$1"
remote_dir="$2"
local_dir="$3"
shift 3

includes=()
subdir=""
dry_run=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --include)
      includes+=("$2")
      shift 2
      ;;
    --subdir)
      subdir="$2"
      shift 2
      ;;
    --dry-run)
      dry_run="--dry-run"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

# Build source path
src="${remote_dir}"
if [ -n "$subdir" ]; then
  src="${remote_dir}/${subdir}"
fi

# Ensure trailing slash for rsync directory behavior
src="${src%/}/"

# Build rsync command
rsync_args=(-az --progress $dry_run)

if [ "${#includes[@]}" -gt 0 ]; then
  for pattern in "${includes[@]}"; do
    rsync_args+=(--include="*/")
    rsync_args+=(--include="$pattern")
  done
  rsync_args+=(--exclude="*")
fi

# Create local directory
mkdir -p "$local_dir"

echo "Pulling: $host:$src -> $local_dir/"
rsync "${rsync_args[@]}" "$host:$src" "$local_dir/"

# Summary
if [ -z "$dry_run" ]; then
  echo ""
  echo "--- Pull complete ---"
  file_count=$(find "$local_dir" -type f | wc -l | tr -d ' ')
  total_size=$(du -sh "$local_dir" 2>/dev/null | cut -f1)
  echo "Files: $file_count"
  echo "Total size: $total_size"
  echo "Location: $local_dir"
fi
