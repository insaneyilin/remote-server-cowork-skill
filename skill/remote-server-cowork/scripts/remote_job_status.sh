#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: remote_job_status.sh <ssh-host> <pid-or-pid-file> [log-file] [--tail N]

Check the status of a remote background job.

Arguments:
  ssh-host        SSH host alias or address
  pid-or-pid-file Remote PID (number) or path to a remote file containing the PID
  log-file        Optional remote log file path to tail
  --tail N        Number of log lines to show (default: 30)

Output (machine-parseable first line):
  STATUS=RUNNING PID=<pid> ELAPSED=<time>
  STATUS=NOT_RUNNING PID=<pid>

Examples:
  remote_job_status.sh gpu-dev 12345
  remote_job_status.sh gpu-dev /mnt/workspace/task/run.pid /mnt/workspace/task/run.log
  remote_job_status.sh gpu-dev 12345 /tmp/train.log --tail 50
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
pid_arg="$2"
shift 2

log_file=""
tail_n=30

while [ "$#" -gt 0 ]; do
  case "$1" in
    --tail)
      if [ "$#" -lt 2 ]; then
        echo "--tail requires a value" >&2
        exit 2
      fi
      tail_n="$2"
      shift 2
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
      if [ -n "$log_file" ]; then
        echo "Only one log file may be provided" >&2
        exit 2
      fi
      log_file="$1"
      shift
      ;;
  esac
done

if [[ ! "$tail_n" =~ ^[0-9]+$ ]]; then
  echo "--tail must be a non-negative integer" >&2
  exit 2
fi

ssh "$host" bash -s -- "$pid_arg" "$log_file" "$tail_n" <<'REMOTE'
set -euo pipefail

pid_arg="$1"
log_file="$2"
tail_n="$3"

if [[ "$pid_arg" =~ ^[0-9]+$ ]]; then
  pid="$pid_arg"
else
  if [ ! -f "$pid_arg" ]; then
    echo "STATUS=ERROR PID=unknown REASON=pid_file_not_found:$pid_arg"
    exit 1
  fi
  pid=$(tr -d '[:space:]' < "$pid_arg")
fi

if [[ ! "$pid" =~ ^[0-9]+$ ]]; then
  echo "STATUS=ERROR PID=$pid REASON=invalid_pid"
  exit 1
fi

if ps -p "$pid" > /dev/null 2>&1; then
  elapsed=$(ps -p "$pid" -o etime= 2>/dev/null | tr -d ' ' || echo "unknown")
  cmd=$(ps -p "$pid" -o args= 2>/dev/null | head -c 120 || echo "unknown")
  echo "STATUS=RUNNING PID=$pid ELAPSED=$elapsed"
  echo "CMD=$cmd"
else
  echo "STATUS=NOT_RUNNING PID=$pid"
fi

# Show log tail if requested
if [ -n "$log_file" ] && [ -f "$log_file" ]; then
  echo ""
  echo "--- LOG (last $tail_n lines): $log_file ---"
  tail -n "$tail_n" "$log_file"
elif [ -n "$log_file" ]; then
  echo ""
  echo "--- LOG: $log_file not found ---"
fi
REMOTE
