#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
  echo "Usage: $0 <ssh-host-alias> [local-output-file]" >&2
  exit 2
fi

host="$1"
out="${2:-}"

run_report() {
  ssh "$host" 'bash -s' <<'REMOTE'
set -euo pipefail
echo "## Host"
date -Iseconds || true
hostname || true
pwd || true
whoami || true
uname -a || true

echo
echo "## GPU"
nvidia-smi || true

echo
echo "## Python"
python --version || true
python - <<'PY' || true
import importlib
mods = ["torch", "onnx", "onnxruntime", "onnxscript", "tensorrt"]
for name in mods:
    try:
        mod = importlib.import_module(name)
        print(f"{name}: {getattr(mod, '__version__', 'unknown')}")
        if name == "torch":
            print(f"torch.cuda.is_available: {mod.cuda.is_available()}")
            print(f"torch.version.cuda: {getattr(mod.version, 'cuda', None)}")
        if name == "onnxruntime":
            print(f"onnxruntime providers: {mod.get_available_providers()}")
    except Exception as exc:
        print(f"{name}: unavailable ({exc})")
PY

echo
echo "## Tools"
command -v python || true
command -v pip || true
command -v rsync || true
command -v trtexec || true
REMOTE
}

if [ -n "$out" ]; then
  mkdir -p "$(dirname "$out")"
  run_report | tee "$out"
else
  run_report
fi
