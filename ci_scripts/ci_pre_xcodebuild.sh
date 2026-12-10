#!/bin/bash
# Xcode Cloud: runs AFTER Xcode Cloud assigns its managed version/build number
# (CI_BUILD_NUMBER) and BEFORE xcodebuild. Xcode Cloud "Manage Version and Build
# Number" overwrites CFBundleVersion with CI_BUILD_NUMBER (e.g. 175), which is
# <= the highest version already on App Store Connect (183), causing:
#   "The bundle version must be higher than the previously uploaded version."
# Force the build number to be >= 185 (strictly greater than ASC's 183/184).
set -euo pipefail

FLOOR=185
ASC_HIGHEST_KNOWN=183

REPO_ROOT="${CI_PRIMARY_REPOSITORY_PATH:-.}"
cd "$REPO_ROOT"

# Pick max(FLOOR, CI_BUILD_NUMBER) so later cloud builds keep increasing.
BUILD_NUMBER="$FLOOR"
if [[ -n "${CI_BUILD_NUMBER:-}" && "${CI_BUILD_NUMBER}" =~ ^[0-9]+$ ]]; then
  if (( CI_BUILD_NUMBER > BUILD_NUMBER )); then
    BUILD_NUMBER="$CI_BUILD_NUMBER"
  fi
fi
# Final guarantee: >= FLOOR and strictly greater than ASC's known highest.
if (( BUILD_NUMBER < FLOOR )); then BUILD_NUMBER="$FLOOR"; fi
if (( BUILD_NUMBER <= ASC_HIGHEST_KNOWN )); then BUILD_NUMBER=$((ASC_HIGHEST_KNOWN + 1)); fi
if (( BUILD_NUMBER < FLOOR )); then BUILD_NUMBER="$FLOOR"; fi

echo "[ci_pre_xcodebuild] CI_BUILD_NUMBER=${CI_BUILD_NUMBER:-<unset>}"
echo "[ci_pre_xcodebuild] Forcing CFBundleVersion / CURRENT_PROJECT_VERSION = ${BUILD_NUMBER} (floor=${FLOOR}, ASC highest known=${ASC_HIGHEST_KNOWN})"

PBXPROJ="Tingye.xcodeproj/project.pbxproj"

if command -v xcrun >/dev/null 2>&1 && xcrun --find agvtool >/dev/null 2>&1; then
  echo "[ci_pre_xcodebuild] Using agvtool new-version -all ${BUILD_NUMBER}"
  xcrun agvtool new-version -all "$BUILD_NUMBER"
else
  echo "[ci_pre_xcodebuild] agvtool unavailable; editing ${PBXPROJ} directly"
fi

# Verify / enforce in pbxproj regardless (Info.plist uses $(CURRENT_PROJECT_VERSION)).
if grep -q "CURRENT_PROJECT_VERSION = ${BUILD_NUMBER};" "$PBXPROJ" && \
   ! grep -E "CURRENT_PROJECT_VERSION = [0-9]+;" "$PBXPROJ" | grep -qv "= ${BUILD_NUMBER};"; then
  echo "[ci_pre_xcodebuild] pbxproj already consistent at ${BUILD_NUMBER}"
else
  echo "[ci_pre_xcodebuild] Rewriting all CURRENT_PROJECT_VERSION entries to ${BUILD_NUMBER}"
  sed -i.bak -E "s/CURRENT_PROJECT_VERSION = [0-9]+;/CURRENT_PROJECT_VERSION = ${BUILD_NUMBER};/g" "$PBXPROJ"
  rm -f "${PBXPROJ}.bak"
fi

echo "[ci_pre_xcodebuild] Resulting entries:"
grep -n "CURRENT_PROJECT_VERSION" "$PBXPROJ"
echo "[ci_pre_xcodebuild] Done. Build number = ${BUILD_NUMBER}"
