#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: bootstrap_remote.sh <ssh-host> <remote-project-root> [requirements-file] [options]

Install Python dependencies on a remote machine.

Arguments:
  ssh-host              SSH host alias or address
  remote-project-root   Remote project directory (used as working directory)
  requirements-file     Optional local requirements file to install from

Options:
  --pip-args ARGS       Additional pip install arguments (e.g. "--index-url ...")
  --check-only          Only check what's installed, don't install anything

Behavior:
  - If a local requirements-file is given, copies it to remote and runs pip install -r
  - If no file is given, checks for requirements.txt or pyproject.toml in remote-project-root
  - Only does pip-level installs; never runs apt/yum/system-level commands

Examples:
  bootstrap_remote.sh gpu-dev /mnt/workspace/project ./requirements-remote.txt
  bootstrap_remote.sh gpu-dev /mnt/workspace/project --check-only
  bootstrap_remote.sh gpu-dev /mnt/workspace/project ./req.txt --pip-args "--index-url https://mirror.example.com/simple"
USAGE
}

if [[ "${1:-}" = "-h" || "${1:-}" = "--help" ]]; then
  usage
  exit 0
fi

if [ "$#" -lt 2 ]; then
  usage >&2
  exit 2
fi

host="$1"
remote_root="$2"
shift 2

req_file=""
pip_args=""
check_only=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --pip-args)
      if [ "$#" -lt 2 ]; then
        echo "--pip-args requires a value" >&2
        exit 2
      fi
      pip_args="$2"
      shift 2
      ;;
    --check-only)
      check_only="true"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --*)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
    *)
      if [ -n "$req_file" ]; then
        echo "Only one requirements file may be provided" >&2
        exit 2
      fi
      req_file="$1"
      shift
      ;;
  esac
done

if [ -n "$check_only" ]; then
  echo "Checking installed packages on $host:$remote_root ..."
  ssh "$host" bash -s -- "$remote_root" <<'REMOTE'
set -euo pipefail
cd "$1"
pip list --format=columns 2>/dev/null | sed -n '1,50p'
REMOTE
  exit 0
fi

if [ -n "$req_file" ]; then
  if [ ! -f "$req_file" ]; then
    echo "Requirements file not found: $req_file" >&2
    exit 1
  fi

  remote_req="/tmp/bootstrap_requirements_$(date +%s).txt"
  echo "Copying $req_file -> $host:$remote_req"
  scp -q "$req_file" "$host:$remote_req"

  echo "Installing from $req_file on $host ..."
  set +e
  ssh "$host" bash -s -- "$remote_root" "$remote_req" "$pip_args" <<'REMOTE' | tail -20
set -euo pipefail
set -f
cd "$1"
req_file="$2"
pip_args="$3"
# pip_args is intentionally word-split into additional pip arguments.
pip install -r "$req_file" $pip_args 2>&1
REMOTE
  install_exit=${PIPESTATUS[0]}
  set -e

  ssh "$host" "rm -f '$remote_req'" 2>/dev/null || true

else
  echo "No local requirements file given. Checking remote project for installable specs..."
  set +e
  ssh "$host" bash -s -- "$remote_root" "$pip_args" <<'REMOTE'
set -euo pipefail
set -f
cd "$1"
pip_args="$2"

if [ -f "requirements.txt" ]; then
  echo "Found requirements.txt, installing..."
  pip install -r requirements.txt $pip_args 2>&1 | tail -20
elif [ -f "pyproject.toml" ]; then
  echo "Found pyproject.toml, installing project..."
  pip install -e . $pip_args 2>&1 | tail -20
else
  echo "No requirements.txt or pyproject.toml found in $(pwd)"
  echo "Provide a local requirements file as the third argument."
  exit 1
fi
REMOTE
  install_exit=${PIPESTATUS[0]}
  set -e
fi

echo ""
if [ "${install_exit:-0}" -eq 0 ]; then
  echo "--- Bootstrap complete ---"
else
  echo "--- Bootstrap finished with errors (exit $install_exit) ---"
  exit "$install_exit"
fi
