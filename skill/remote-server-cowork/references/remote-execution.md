# Remote Execution Reference

## Basic Doctor Commands

Start every new host or rebuilt instance with a small environment check:

```bash
ssh remote-gpu-dev 'set -e; hostname; pwd; whoami; uname -a; python --version || true'
ssh remote-gpu-dev 'nvidia-smi || true'
ssh remote-gpu-dev 'python - <<'"'"'PY'"'"'
import importlib
for name in ["torch", "onnx", "onnxruntime", "tensorrt"]:
    try:
        mod = importlib.import_module(name)
        print(f"{name}: {getattr(mod, '__version__', 'unknown')}")
    except Exception as exc:
        print(f"{name}: unavailable ({exc})")
PY'
```

Use `scripts/remote_doctor.sh` when a compact report is enough.

## Running Commands Remotely

Prefer non-interactive commands from a known project directory:

```bash
ssh remote-gpu-dev 'cd /path/to/project && python -m package.command --arg value'
```

For long runs, capture logs:

```bash
ssh remote-gpu-dev 'cd /path/to/project && mkdir -p remote-runs/task/results && \
  python -m package.command --arg value 2>&1 | tee remote-runs/task/results/run.log'
```

If the command may run longer than the agent turn, start it with an explicit log and PID file:

```bash
ssh remote-gpu-dev 'cd /path/to/project && nohup python run.py > remote-runs/task/results/run.log 2>&1 & echo $! > remote-runs/task/results/run.pid'
```

Then poll with:

```bash
ssh remote-gpu-dev 'cd /path/to/project && ps -p "$(cat remote-runs/task/results/run.pid)" -o pid,etime,cmd || tail -n 80 remote-runs/task/results/run.log'
```

## GPU Runtime Checks

For CUDA/TensorRT work, record:

- GPU model and memory
- Driver version
- CUDA runtime version
- Python version
- PyTorch CUDA build and `torch.cuda.is_available()`
- ONNXRuntime version and available providers
- TensorRT Python version
- Whether `trtexec` exists

TensorRT compatibility is hardware- and version-sensitive. A parser/build failure on one GPU generation can be a runtime support issue rather than a model issue. TensorRT engines should be treated as environment-specific artifacts unless portability is explicitly validated.

## Benchmark Discipline

- Record batch sizes, warmup runs, measured runs, precision, device, and exact artifact path.
- Compare not only latency but also output parity against a trusted backend.
- Store JSON/CSV reports and the raw log.
- Pull the result files back to local before final analysis.
