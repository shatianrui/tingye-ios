#!/usr/bin/env python3
"""Fail before a build if tracked files look like local signing secrets."""
import pathlib, re, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
FORBIDDEN = re.compile(r"(?:^|/)(?:\.signing|signing|tingye-signing)/|"
                       r"\.(?:p12|pfx|p8|cer|mobileprovision|provisionprofile|keychain|keychain-db)$", re.I)
paths = subprocess.check_output(["git", "ls-files", "-z"], cwd=ROOT).decode().split("\0")
found = [p for p in paths if p and FORBIDDEN.search(p)]
if found:
    print("Tracked signing material is forbidden:\n" + "\n".join(found), file=sys.stderr)
    raise SystemExit(1)
print("No tracked signing certificates, profiles, private keys, or local signing directories.")
