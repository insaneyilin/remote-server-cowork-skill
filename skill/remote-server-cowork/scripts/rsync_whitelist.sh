#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 3 ] || [ "$#" -gt 4 ]; then
  echo "Usage: $0 <ssh-host-alias> <remote-project-root> <manifest-file> [local-root]" >&2
  exit 2
fi

host="$1"
remote_root="$2"
manifest="$3"
local_root="${4:-.}"

if [ ! -f "$manifest" ]; then
  echo "Manifest not found: $manifest" >&2
  exit 1
fi

ssh "$host" "mkdir -p '$remote_root'"
rsync -az --progress --files-from="$manifest" "$local_root"/ "$host:$remote_root"/
