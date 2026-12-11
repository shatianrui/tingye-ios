#!/bin/bash
# Xcode Cloud: runs AFTER Xcode Cloud assigns its managed version/build number
# (CI_BUILD_NUMBER) and BEFORE xcodebuild. Xcode Cloud "Manage Version and Build
# Number" can overwrite CFBundleVersion with CI_BUILD_NUMBER (e.g. 175), which
# is <= the highest version already on App Store Connect (183), causing:
#   "The bundle version must be higher than the previously uploaded version."
#
# HARD enforcement (no agvtool dependency):
#   1. Python3 rewrites EVERY `CURRENT_PROJECT_VERSION = <digits>;` in
#      Tingye.xcodeproj/project.pbxproj to BUILD_NUMBER (fail if 0 replaced).
#   2. PlistBuddy (fallback: python3 plistlib) writes a LITERAL CFBundleVersion
#      into Tingye/Info.plist, so even if pbxproj gets clobbered again the
#      archived IPA still carries BUILD_NUMBER.
#   3. Verify both files; any mismatch => exit 1 with file excerpts.
set -euo pipefail

FLOOR=185
ASC_HIGHEST_KNOWN=183

# ---------------------------------------------------------------------------
# Resolve the REAL repository root. Xcode Cloud sometimes sets
# CI_PRIMARY_REPOSITORY_PATH to the ci_scripts directory itself (seen in
# test-without-building), not the repo root. Probe candidates for the repo
# marker file and cd into the first one that contains it.
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_MARKER="Tingye.xcodeproj/project.pbxproj"
CANDIDATES=()
if [[ -n "${CI_PRIMARY_REPOSITORY_PATH:-}" ]]; then
  CANDIDATES+=("$CI_PRIMARY_REPOSITORY_PATH" "$(dirname "$CI_PRIMARY_REPOSITORY_PATH")")
fi
CANDIDATES+=("${SCRIPT_DIR}/.." "." "..")

REPO_ROOT=""
for cand in "${CANDIDATES[@]}"; do
  if [[ -f "${cand}/${REPO_MARKER}" ]]; then
    REPO_ROOT="$(cd "$cand" && pwd)"
    break
  fi
done

if [[ -z "$REPO_ROOT" ]]; then
  echo "[ci_pre_xcodebuild] ERROR: could not locate repo root (marker: ${REPO_MARKER})" >&2
  echo "[ci_pre_xcodebuild] CI_PRIMARY_REPOSITORY_PATH=${CI_PRIMARY_REPOSITORY_PATH:-<unset>}" >&2
  echo "[ci_pre_xcodebuild] CI_XCODEBUILD_ACTION=${CI_XCODEBUILD_ACTION:-<unset>}" >&2
  echo "[ci_pre_xcodebuild] candidates tried:" >&2
  for cand in "${CANDIDATES[@]}"; do
    echo "[ci_pre_xcodebuild]   - ${cand}" >&2
  done
  echo "[ci_pre_xcodebuild] pwd: $(pwd)" >&2
  echo "[ci_pre_xcodebuild] ls:" >&2
  ls -la >&2 || true

  # During test-without-building Xcode Cloud may provide ONLY the ci_scripts
  # folder, with the source tree genuinely absent (seen in build #185). The
  # build number was already rewritten during build-for-testing, so there is
  # nothing to rewrite here: skip instead of failing the test action.
  # Never skip for archive/build/build-for-testing (those MUST rewrite the
  # build number). Reaching this branch already means the marker was NOT
  # found among any probed candidate, so a present repo can never be skipped.
  ACTION="${CI_XCODEBUILD_ACTION:-}"
  SKIP=0
  if [[ "$ACTION" == "test-without-building" ]]; then
    SKIP=1
  elif [[ -z "$ACTION" ]]; then
    # Fallback when the action env var is absent: only skip from a lone
    # ci_scripts directory whose parent also lacks the repo marker.
    if [[ "$(basename "$(pwd)")" == "ci_scripts" ]] \
       && [[ ! -f "./${REPO_MARKER}" && ! -f "../${REPO_MARKER}" ]]; then
      SKIP=1
    fi
  fi
  if (( SKIP == 1 )); then
    echo "[ci_pre_xcodebuild] SKIP: repository source absent during test-without-building; nothing to rewrite, continuing"
    exit 0
  fi
  exit 1
fi

cd "$REPO_ROOT"
echo "[ci_pre_xcodebuild] repo root: $(pwd)"

# Pick max(FLOOR, committed pbxproj version, CI_BUILD_NUMBER) so later cloud builds
# keep increasing and never downgrade a higher CURRENT_PROJECT_VERSION in pbxproj.
PBXPROJ_HIGHEST="$(python3 -c '
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
nums = [int(m) for m in re.findall(r"CURRENT_PROJECT_VERSION = (\d+);", text)]
print(max(nums) if nums else 0)
' Tingye.xcodeproj/project.pbxproj)"
BUILD_NUMBER="$FLOOR"
if [[ "${PBXPROJ_HIGHEST}" =~ ^[0-9]+$ ]] && (( PBXPROJ_HIGHEST > BUILD_NUMBER )); then
  BUILD_NUMBER="$PBXPROJ_HIGHEST"
fi
if [[ -n "${CI_BUILD_NUMBER:-}" && "${CI_BUILD_NUMBER}" =~ ^[0-9]+$ ]]; then
  if (( CI_BUILD_NUMBER > BUILD_NUMBER )); then
    BUILD_NUMBER="$CI_BUILD_NUMBER"
  fi
fi
# Final guarantee: >= FLOOR and strictly greater than ASC's known highest.
if (( BUILD_NUMBER <= ASC_HIGHEST_KNOWN )); then BUILD_NUMBER=$((ASC_HIGHEST_KNOWN + 1)); fi
if (( BUILD_NUMBER < FLOOR )); then BUILD_NUMBER="$FLOOR"; fi

echo "[ci_pre_xcodebuild] CI_BUILD_NUMBER=${CI_BUILD_NUMBER:-<unset>}"
echo "[ci_pre_xcodebuild] Forcing CFBundleVersion / CURRENT_PROJECT_VERSION = ${BUILD_NUMBER} (floor=${FLOOR}, ASC highest known=${ASC_HIGHEST_KNOWN})"

PBXPROJ="Tingye.xcodeproj/project.pbxproj"
INFOPLIST="Tingye/Info.plist"

for f in "$PBXPROJ" "$INFOPLIST"; do
  if [[ ! -f "$f" ]]; then
    echo "[ci_pre_xcodebuild] ERROR: missing file: $f" >&2
    exit 1
  fi
done

# ---------------------------------------------------------------------------
# 1) Rewrite ALL CURRENT_PROJECT_VERSION entries in pbxproj via Python3.
#    agvtool is intentionally NOT used (fails with exit 3 when apple-generic
#    versioning is not enabled, and previously killed this script).
# ---------------------------------------------------------------------------
echo "[ci_pre_xcodebuild] Rewriting CURRENT_PROJECT_VERSION entries in ${PBXPROJ} via python3"
python3 - "$PBXPROJ" "$BUILD_NUMBER" <<'PYEOF'
import re, sys

path, build_number = sys.argv[1], sys.argv[2]
with open(path, "r", encoding="utf-8") as fh:
    text = fh.read()

pattern = re.compile(r"CURRENT_PROJECT_VERSION = \d+;")
matches = pattern.findall(text)
print(f"[ci_pre_xcodebuild] found {len(matches)} CURRENT_PROJECT_VERSION entries: {matches}")
if not matches:
    print("[ci_pre_xcodebuild] ERROR: no CURRENT_PROJECT_VERSION entries found; aborting", file=sys.stderr)
    sys.exit(1)

new_text, count = pattern.subn(f"CURRENT_PROJECT_VERSION = {build_number};", text)
print(f"[ci_pre_xcodebuild] replaced {count} entries -> {build_number}")
if count == 0:
    print("[ci_pre_xcodebuild] ERROR: 0 replacements made; aborting", file=sys.stderr)
    sys.exit(1)

with open(path, "w", encoding="utf-8") as fh:
    fh.write(new_text)
PYEOF
echo "[ci_pre_xcodebuild] pbxproj entries after rewrite:"
grep -n "CURRENT_PROJECT_VERSION" "$PBXPROJ" || true

# ---------------------------------------------------------------------------
# 2) Write a LITERAL CFBundleVersion into Info.plist (replacing the
#    $(CURRENT_PROJECT_VERSION) placeholder). PlistBuddy first, plistlib backup.
# ---------------------------------------------------------------------------
echo "[ci_pre_xcodebuild] Setting literal CFBundleVersion=${BUILD_NUMBER} in ${INFOPLIST}"
PLIST_SET_OK=0
if [[ -x /usr/libexec/PlistBuddy ]]; then
  if /usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${BUILD_NUMBER}" "$INFOPLIST"; then
    echo "[ci_pre_xcodebuild] PlistBuddy Set succeeded"
    PLIST_SET_OK=1
  else
    echo "[ci_pre_xcodebuild] WARNING: PlistBuddy Set failed; trying Add"
    if /usr/libexec/PlistBuddy -c "Add :CFBundleVersion string ${BUILD_NUMBER}" "$INFOPLIST"; then
      echo "[ci_pre_xcodebuild] PlistBuddy Add succeeded"
      PLIST_SET_OK=1
    fi
  fi
else
  echo "[ci_pre_xcodebuild] PlistBuddy not available"
fi
if (( PLIST_SET_OK == 0 )); then
  echo "[ci_pre_xcodebuild] Falling back to python3 plistlib"
  python3 - "$INFOPLIST" "$BUILD_NUMBER" <<'PYEOF'
import plistlib, sys

path, build_number = sys.argv[1], sys.argv[2]
with open(path, "rb") as fh:
    fmt = plistlib.FMT_XML
    data = fh.read()
try:
    plist = plistlib.loads(data)
except Exception:
    print("[ci_pre_xcodebuild] ERROR: cannot parse Info.plist", file=sys.stderr)
    raise
plist["CFBundleVersion"] = str(build_number)
with open(path, "wb") as fh:
    plistlib.dump(plist, fh, fmt=plistlib.FMT_XML)
print(f"[ci_pre_xcodebuild] plistlib wrote CFBundleVersion={build_number}")
PYEOF
fi
echo "[ci_pre_xcodebuild] Info.plist CFBundleVersion lines:"
grep -n -A1 "CFBundleVersion" "$INFOPLIST" || true

# ---------------------------------------------------------------------------
# 3) Verify: Info.plist CFBundleVersion == BUILD_NUMBER, and EVERY pbxproj
#    CURRENT_PROJECT_VERSION == BUILD_NUMBER. All checks are explicit `if`s;
#    no bare grep pipelines that could kill the success path via pipefail.
# ---------------------------------------------------------------------------
echo "[ci_pre_xcodebuild] Verifying..."

ACTUAL_PLIST_VERSION=""
if [[ -x /usr/libexec/PlistBuddy ]]; then
  ACTUAL_PLIST_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$INFOPLIST" 2>/dev/null || true)"
fi
if [[ "$ACTUAL_PLIST_VERSION" != "$BUILD_NUMBER" ]] && command -v plutil >/dev/null 2>&1; then
  ACTUAL_PLIST_VERSION="$(plutil -extract CFBundleVersion raw -o - "$INFOPLIST" 2>/dev/null || true)"
fi
if [[ "$ACTUAL_PLIST_VERSION" != "$BUILD_NUMBER" ]]; then
  ACTUAL_PLIST_VERSION="$(python3 -c 'import plistlib,sys; print(plistlib.load(open(sys.argv[1],"rb")).get("CFBundleVersion",""))' "$INFOPLIST" 2>/dev/null || true)"
fi
echo "[ci_pre_xcodebuild] Info.plist CFBundleVersion read back: '${ACTUAL_PLIST_VERSION}' (expected '${BUILD_NUMBER}')"
if [[ "$ACTUAL_PLIST_VERSION" != "$BUILD_NUMBER" ]]; then
  echo "[ci_pre_xcodebuild] ERROR: Info.plist CFBundleVersion mismatch" >&2
  echo "[ci_pre_xcodebuild] ---- Info.plist excerpt ----" >&2
  grep -n -B1 -A1 "CFBundleVersion" "$INFOPLIST" >&2 || true
  exit 1
fi

if ! python3 - "$PBXPROJ" "$BUILD_NUMBER" <<'PYEOF'
import re, sys

path, build_number = sys.argv[1], sys.argv[2]
with open(path, "r", encoding="utf-8") as fh:
    text = fh.read()
entries = re.findall(r"CURRENT_PROJECT_VERSION = (\d+);", text)
print(f"[ci_pre_xcodebuild] pbxproj verification: {len(entries)} entries, values={sorted(set(entries))}")
if not entries:
    print("[ci_pre_xcodebuild] ERROR: no CURRENT_PROJECT_VERSION entries found", file=sys.stderr)
    sys.exit(1)
bad = [v for v in entries if v != build_number]
if bad:
    print(f"[ci_pre_xcodebuild] ERROR: entries != {build_number}: {bad}", file=sys.stderr)
    sys.exit(1)
PYEOF
then
  echo "[ci_pre_xcodebuild] ERROR: pbxproj verification failed" >&2
  echo "[ci_pre_xcodebuild] ---- pbxproj excerpt ----" >&2
  grep -n "CURRENT_PROJECT_VERSION" "$PBXPROJ" >&2 || true
  exit 1
fi

echo "[ci_pre_xcodebuild] SUCCESS: CFBundleVersion (literal Info.plist) and all CURRENT_PROJECT_VERSION (pbxproj) = ${BUILD_NUMBER} (> ${ASC_HIGHEST_KNOWN})"
