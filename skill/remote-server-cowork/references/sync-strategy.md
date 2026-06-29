# Sync Strategy Reference

## Principle

Use whitelist sync for remote coworking. Large repositories often contain run outputs, logs, checkpoints, datasets, build outputs, `.venv/`, caches, and old experiment artifacts. A whitelist avoids accidental multi-GB transfers caused by incomplete exclude rules.

## Recommended Directory Layout

Local:

```text
remote-runs/<date>_<task>/
  sync_manifest.txt
  commands.md
  wheels/
  checkpoints/
  exported/
  results/
    from_remote/
    from_remote_exported_tree/
```

Remote:

```text
<remote-project-root>/
  src/
  tests/
  pyproject.toml
  remote-runs/<date>_<task>/
    wheels/
    checkpoints/
    exported/
    results/
```

## Manifest-First Sync

Create a manifest such as:

```text
pyproject.toml
poetry.lock
src
tests
remote-runs/<date>_<task>/checkpoints/model.pt
```

Sync with:

```bash
rsync -az --delete --progress \
  --files-from=remote-runs/<date>_<task>/sync_manifest.txt \
  ./ remote-gpu-dev:/path/to/project/
```

Use `--delete` only when the remote target is a task-owned mirror directory or when the user accepts that remote-only files under synced paths may be removed. Without that guarantee, omit `--delete`.

## Large Artifacts

Transfer large files separately so interrupted transfers are easier to resume:

```bash
rsync -av --progress --partial \
  remote-runs/<date>_<task>/wheels/ \
  remote-gpu-dev:/path/to/project/remote-runs/<date>_<task>/wheels/
```

Portable rsync note: some macOS/system rsync versions do not support `--append-verify`. Prefer `--partial` unless the installed version is known to support append verification.

## Pullback

Pull logs and reports back with structure preserved:

```bash
rsync -az --progress \
  remote-gpu-dev:/path/to/project/remote-runs/<date>_<task>/results/ \
  remote-runs/<date>_<task>/results/from_remote/
```

For generated artifact trees with repeated filenames like `model.onnx`, `export_report.json`, or `benchmark.json`, keep the full model/experiment subdirectory instead of flattening.

## Source-of-Truth Rule

- Tracked source edits should normally happen locally.
- Remote edits are acceptable for temporary scripts and task-local scratch files.
- If tracked source was edited remotely, immediately pull the changed file back and inspect `git diff` locally before continuing.
