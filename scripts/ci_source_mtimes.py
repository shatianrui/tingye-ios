#!/usr/bin/env python3
"""Keep Xcode incremental builds usable across CI runs.

actions/checkout gives every file a fresh mtime, so a restored DerivedData
cache would still recompile every in-repo source. `save` records each tracked
file's git blob id and mtime next to the cache; `restore` puts the old mtime
back only on files whose blob id is unchanged. Edited files keep their new
checkout mtime and are rebuilt as usual.

Usage: ci_source_mtimes.py save|restore <manifest.json>
"""
import json
import os
import subprocess
import sys


def tracked_blobs():
    out = subprocess.check_output(["git", "ls-files", "-s", "-z"])
    blobs = {}
    for record in out.split(b"\0"):
        if not record:
            continue
        meta, path = record.split(b"\t", 1)
        mode, blob, _stage = meta.split()
        if mode == b"160000":
            continue
        blobs[os.fsdecode(path)] = blob.decode()
    return blobs


def save(manifest):
    entries = {}
    for path, blob in tracked_blobs().items():
        try:
            entries[path] = [blob, os.stat(path).st_mtime_ns]
        except FileNotFoundError:
            continue  # excluded by sparse checkout
    os.makedirs(os.path.dirname(manifest) or ".", exist_ok=True)
    with open(manifest, "w") as f:
        json.dump(entries, f)
    print(f"Recorded mtimes for {len(entries)} files in {manifest}")


def restore(manifest):
    try:
        with open(manifest) as f:
            entries = json.load(f)
    except FileNotFoundError:
        print(f"No mtime manifest at {manifest}; full rebuild expected")
        return
    restored = changed = 0
    for path, blob in tracked_blobs().items():
        saved = entries.get(path)
        if not saved or not os.path.exists(path):
            continue
        if saved[0] != blob:
            changed += 1
            continue
        os.utime(path, ns=(saved[1], saved[1]), follow_symlinks=False)
        restored += 1
    print(f"Restored mtimes for {restored} unchanged files; {changed} changed files keep checkout mtime")


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in ("save", "restore"):
        sys.exit(__doc__)
    {"save": save, "restore": restore}[sys.argv[1]](sys.argv[2])
