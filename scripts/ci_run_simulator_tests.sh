#!/usr/bin/env bash
# Pre-boot and health-check an iPhone simulator, then run xcodebuild test.
# Retry once only when the runner crashes while preparing to run tests
# (XCTWaiter StallHandling / Instruments lockdown). Never retry assertion failures.
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
Usage:
  scripts/ci_run_simulator_tests.sh prepare [--udid <UDID>]
  scripts/ci_run_simulator_tests.sh wait-prepared
  scripts/ci_run_simulator_tests.sh build --suite <TingyeTests|TingyeUITests|all> --log <path.log>
  scripts/ci_run_simulator_tests.sh test --udid <UDID> --suite <TingyeTests|TingyeUITests> \
      --result-bundle <path.xcresult> --log <path.log> [--ui-profile <smoke|full>] \
      [--shard <index>/<count>] [--without-building | --xctestrun <path.xctestrun>]
EOF
  exit 2
}

log() { printf '[%s] %s\n' "$(date -u +%H:%M:%S)" "$*" >&2; }

CMD="${1:-}"
shift || true
UDID=""
SUITE=""
UI_PROFILE="full"
RESULT_BUNDLE=""
LOG_PATH=""
WITHOUT_BUILDING=0
XCTESTRUN=""
SHARD="1/1"
PROJECT="${TINGYE_XCODEPROJ:-Tingye.xcodeproj}"
SCHEME="${TINGYE_SCHEME:-Tingye}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --udid) UDID="${2:-}"; shift 2 ;;
    --suite) SUITE="${2:-}"; shift 2 ;;
    --ui-profile) UI_PROFILE="${2:-}"; shift 2 ;;
    --result-bundle) RESULT_BUNDLE="${2:-}"; shift 2 ;;
    --log) LOG_PATH="${2:-}"; shift 2 ;;
    --without-building) WITHOUT_BUILDING=1; shift ;;
    --xctestrun) XCTESTRUN="${2:-}"; WITHOUT_BUILDING=1; shift 2 ;;
    --shard) SHARD="${2:-}"; shift 2 ;;
    -h|--help) usage ;;
    *) log "Unknown argument: $1"; usage ;;
  esac
done

[[ -n "$CMD" ]] || usage

pick_iphone_simulator() {
  python3 - <<'PY'
import json
import re
import subprocess
import sys

devices = json.loads(subprocess.check_output(
    ["xcrun", "simctl", "list", "devices", "available", "-j"]
))["devices"]
runtimes = []
for runtime in devices:
    match = re.search(r"(?:^|\.)iOS(?=$|[ -])(?:[ -]+([0-9]+(?:[.-][0-9]+)*))?", runtime)
    if match:
        # Only parse the leading version. Keep unversioned iOS groups as a fallback.
        version = tuple(map(int, re.split(r"[.-]", match[1]))) if match[1] else ()
        runtimes.append((version, runtime))

# Prefer a standard iPhone (plain before Pro) on the newest runtime, the
# same policy as create_fresh_simulator. The first listed iPhone may be an
# unusual type such as "iPhone Duo" whose wide/odd window breaks UI layout.
def type_score(name):
    m = re.fullmatch(r"iPhone (\d+)", name)
    if m:
        return (2, int(m.group(1)))
    m = re.fullmatch(r"iPhone (\d+) Pro", name)
    if m:
        return (1, int(m.group(1)))
    return (0, 0)

fallback = None
for _, runtime in sorted(runtimes, reverse=True):
    candidates = [d for d in devices[runtime]
                if d.get("isAvailable") and d.get("name", "").startswith("iPhone") and d.get("udid")]
    if not candidates:
        continue
    best = max(candidates, key=lambda d: type_score(d.get("name", "")))
    if fallback is None:
        fallback = (best, runtime)
    if type_score(best.get("name", "")) > (0, 0):
        print(f"Selected {best['name']} on {runtime}", file=sys.stderr)
        print(best["udid"])
        sys.exit(0)

if fallback is not None:
    best, runtime = fallback
    print(f"Selected {best['name']} on {runtime} (no standard iPhone type available)", file=sys.stderr)
    print(best["udid"])
    sys.exit(0)

sys.exit("No available iPhone with a UDID. simctl runtime keys: " + (", ".join(devices) or "(none)"))
PY
}

device_json() {
  local udid="$1"
  python3 - "$udid" <<'PY'
import json, sys, subprocess
udid = sys.argv[1]
devices = json.loads(subprocess.check_output(
    ["xcrun", "simctl", "list", "devices", "-j"]
))["devices"]
for runtime, group in devices.items():
    for device in group:
        if device.get("udid") == udid:
            print(json.dumps({
                "udid": udid,
                "name": device.get("name") or "",
                "state": device.get("state") or "",
                "runtime": runtime,
                "deviceTypeIdentifier": device.get("deviceTypeIdentifier") or "",
                "isAvailable": bool(device.get("isAvailable")),
            }))
            raise SystemExit(0)
raise SystemExit(f"Simulator {udid} was not listed by simctl")
PY
}

boot_simulator() {
  local udid="$1"
  local boot_out=""
  set +e
  boot_out="$(xcrun simctl boot "$udid" 2>&1)"
  local boot_code=$?
  set -e
  if [[ $boot_code -ne 0 ]]; then
    if printf '%s\n' "$boot_out" | grep -q "current state: Booted"; then
      log "Simulator $udid is already booted"
    else
      printf '%s\n' "$boot_out" >&2
      return "$boot_code"
    fi
  else
    log "Booted simulator $udid"
  fi
  bootstatus_wait "$udid" || return 1
  # Give DTServiceHub / Instruments a brief settle; wait_for_readiness retries immediately.
  sleep 1
}

bootstatus_wait() {
  local udid="$1"
  # Bound the wait so a wedged simulator cannot hang the whole job, and keep
  # all progress output on stderr: stdout is reserved for the final UDID.
  python3 - "$udid" <<'PY'
import subprocess, sys
udid = sys.argv[1]
try:
    result = subprocess.run(
        ["xcrun", "simctl", "bootstatus", udid, "-b"],
        capture_output=True, text=True, timeout=300,
    )
except subprocess.TimeoutExpired:
    print("simctl bootstatus timed out after 300s", file=sys.stderr)
    raise SystemExit(1)
sys.stderr.write(result.stdout or "")
sys.stderr.write(result.stderr or "")
raise SystemExit(result.returncode)
PY
}

wait_for_readiness() {
  local udid="$1"
  # iOS-appropriate readiness probes: `simctl getenv` and, as a fallback,
  # `simctl spawn ... launchctl print system`. Never spawn /bin/sh: it may
  # not exist (or may hang) inside the iOS guest and caused false failures.
  # Every probe attempt is timeout-wrapped and its output is logged.
  python3 - "$udid" "${TINGYE_READY_BUDGET:-180}" "${TINGYE_PROBE_TIMEOUT:-20}" <<'PY'
import subprocess, sys, time

udid = sys.argv[1]
budget = float(sys.argv[2])
probe_timeout = float(sys.argv[3])
deadline = time.monotonic() + budget
probes = (
    ["xcrun", "simctl", "getenv", udid, "SIMULATOR_UDID"],
    ["xcrun", "simctl", "spawn", udid, "launchctl", "print", "system"],
)

def run_probe(cmd):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=probe_timeout)
    except subprocess.TimeoutExpired:
        return False, f"timed out after {probe_timeout:g}s"
    except OSError as exc:
        return False, str(exc)
    out = ((r.stdout or "") + (r.stderr or "")).strip()
    if r.returncode == 0:
        return True, out[:200]
    return False, f"exit {r.returncode}: {out[:400]}"

attempt = 0
while time.monotonic() < deadline:
    attempt += 1
    for cmd in probes:
        label = " ".join(cmd[1:])
        ok, detail = run_probe(cmd)
        if ok:
            print(f"Simulator {udid} ready via `{label}` (attempt {attempt}): {detail}",
                  file=sys.stderr)
            raise SystemExit(0)
        print(f"Readiness probe `{label}` failed (attempt {attempt}): {detail}",
              file=sys.stderr)
    time.sleep(0.5)
print(f"Simulator {udid} never became ready within {budget:g}s", file=sys.stderr)
raise SystemExit(1)
PY
}

probe_instruments() {
  local udid="$1"
  python3 - "$udid" <<'PY'
import subprocess, sys

udid = sys.argv[1]
try:
    result = subprocess.run(
        ["xcrun", "xctrace", "list", "devices"],
        capture_output=True,
        text=True,
        timeout=90,
    )
except FileNotFoundError:
    print("xctrace is not available; skipping Instruments probe", file=sys.stderr)
    raise SystemExit(0)
except subprocess.TimeoutExpired:
    print("xctrace list devices timed out after 90s", file=sys.stderr)
    raise SystemExit(1)

out = (result.stdout or "") + "\n" + (result.stderr or "")
sys.stderr.write(out if out.endswith("\n") else out + "\n")
lower = out.lower()
if "deviceservice.lockdown" in lower or "failed to bless service hub" in lower:
    print("Instruments/lockdown probe failed: service hub is unhealthy", file=sys.stderr)
    raise SystemExit(1)
if udid.lower() not in lower:
    print(f"xctrace did not list simulator {udid}", file=sys.stderr)
    raise SystemExit(1)
if result.returncode != 0:
    print(f"xctrace list devices exited {result.returncode}", file=sys.stderr)
    raise SystemExit(result.returncode)
print(f"xctrace listed simulator {udid}", file=sys.stderr)
raise SystemExit(0)
PY
}

healthcheck() {
  local udid="$1"
  # Explicit || return: healthcheck runs inside `if`, where errexit is
  # suppressed, so a failed stage must short-circuit on its own.
  boot_simulator "$udid" || return 1
  log "Boot status complete"
  wait_for_readiness "$udid" || return 1
  log "Readiness probe passed"
  probe_instruments "$udid" || return 1
  log "Instruments probe passed"
}

shutdown_simulator() {
  local udid="$1"
  xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
}

erase_simulator() {
  local udid="$1"
  shutdown_simulator "$udid"
  sleep 2
  xcrun simctl erase "$udid" >&2
  log "Erased simulator $udid"
}

create_fresh_simulator() {
  local source_udid="$1"
  python3 - "$source_udid" <<'PY'
import json, re, subprocess, sys, time

source_udid = sys.argv[1]

def simctl_json(kind):
    return json.loads(subprocess.check_output(
        ["xcrun", "simctl", "list", kind, "-j"], text=True))

devices = simctl_json("devices")["devices"]
source = None
for runtime, group in devices.items():
    for device in group:
        if device.get("udid") == source_udid:
            source = {
                "runtime": runtime,
                "deviceTypeIdentifier": device.get("deviceTypeIdentifier") or "",
                "name": device.get("name") or "iPhone",
            }
            break
    if source:
        break

# Prefer a standard iPhone device type (iPhone 17 / 16 / 15, plain before Pro)
# on the newest available iOS runtime, instead of cloning an unusual source
# type such as "iPhone Duo" that may itself be the problem.
type_names = {d.get("identifier"): d.get("name", "")
              for d in simctl_json("devicetypes")["devicetypes"]}
runtimes = [r["identifier"] for r in simctl_json("runtimes")["runtimes"]
            if r.get("isAvailable")
            and r.get("identifier", "").startswith("com.apple.CoreSimulator.SimRuntime.iOS-")]

def runtime_version(ident):
    m = re.search(r"iOS-(\d+)-(\d+)(?:-(\d+))?$", ident)
    return tuple(int(g) for g in m.groups() if g is not None) if m else (0,)

def type_score(ident):
    name = type_names.get(ident, "")
    m = re.fullmatch(r"iPhone (\d+)", name)
    if m:
        return (2, int(m.group(1)))
    m = re.fullmatch(r"iPhone (\d+) Pro", name)
    if m:
        return (1, int(m.group(1)))
    return (0, 0)

chosen_type = chosen_runtime = None
for runtime in sorted(runtimes, key=runtime_version, reverse=True):
    # Only consider device types simctl shows as available on this runtime.
    candidates = {d.get("deviceTypeIdentifier") for d in devices.get(runtime, [])
                  if d.get("isAvailable") and d.get("deviceTypeIdentifier")}
    best = max(candidates, key=type_score, default=None)
    if best and type_score(best) > (0, 0):
        chosen_type, chosen_runtime = best, runtime
        break

name = time.strftime("Tingye CI %Y%m%d-%H%M%S")
args = ["xcrun", "simctl", "create", name]
if chosen_type:
    args.extend([chosen_type, chosen_runtime])
    print(
        f"Creating {name} with standard type {type_names.get(chosen_type, chosen_type)} "
        f"({chosen_type} / {chosen_runtime})",
        file=sys.stderr,
    )
elif source and source["deviceTypeIdentifier"] and source["runtime"]:
    args.extend([source["deviceTypeIdentifier"], source["runtime"]])
    print(
        f"No standard iPhone type available; creating {name} from {source['name']} "
        f"({source['deviceTypeIdentifier']} / {source['runtime']})",
        file=sys.stderr,
    )
else:
    print(
        f"Source simulator {source_udid} was gone; creating {name} with simctl defaults",
        file=sys.stderr,
    )
    args.append("iPhone")

created = subprocess.check_output(args, text=True).strip()
if not created:
    raise SystemExit("simctl create printed an empty UDID")
print(f"Created simulator {created}", file=sys.stderr)
print(created)
PY
}

prepare_udid() {
  local udid="$1"
  log "Health-checking simulator $udid"
  if healthcheck "$udid"; then
    printf '%s\n' "$udid"
    return 0
  fi

  log "Initial health check failed; erasing and rebooting $udid"
  erase_simulator "$udid"
  if healthcheck "$udid"; then
    printf '%s\n' "$udid"
    return 0
  fi

  log "Erase/reboot still unhealthy; creating a fresh simulator"
  shutdown_simulator "$udid"
  local fresh
  fresh="$(create_fresh_simulator "$udid")"
  if healthcheck "$fresh"; then
    printf '%s\n' "$fresh"
    return 0
  fi
  log "Fresh simulator $fresh also failed the health check"
  return 1
}

is_startup_runner_crash() {
  local log_file="$1"
  python3 - "$log_file" <<'PY'
import re, sys
from pathlib import Path

path = Path(sys.argv[1])
if not path.exists():
    raise SystemExit(1)
text = path.read_text(errors="replace")

# If any test case actually started, this is not a prepare-time crash.
# Covers both the classic "Test Case '-[...]' started" format and the
# Xcode 16+ "Test case '...' passed on ..." format.
if re.search(r"Test [Cc]ase '.+' (started|passed|failed)", text):
    print("Not a startup crash: at least one Test Case started", file=sys.stderr)
    raise SystemExit(1)
if re.search(r"Executed [1-9][0-9]* tests?", text):
    print("Not a startup crash: xcodebuild reported executed tests", file=sys.stderr)
    raise SystemExit(1)

patterns = (
    r"crashed while preparing to run tests",
    r"XCTWaiter\(StallHandling\) handleStalledWait",
    r"com\.apple\.instruments\.deviceservice\.lockdown",
    r"DTServiceHubClient failed to bless service hub",
)
matched = [pat for pat in patterns if re.search(pat, text)]
if matched:
    print("Startup/prepare crash signatures: " + "; ".join(matched), file=sys.stderr)
    raise SystemExit(0)

print("No startup-crash signature in the log; not retrying", file=sys.stderr)
raise SystemExit(1)
PY
}

common_xcode_args() {
  XCODE_EXTRA_ARGS=()
  if [[ -n "${DERIVED_DATA_DIR:-}" ]]; then
    mkdir -p "$DERIVED_DATA_DIR"
    XCODE_EXTRA_ARGS+=("-derivedDataPath" "$DERIVED_DATA_DIR")
  fi
  if [[ -n "${SPM_SOURCE_PACKAGES_DIR:-}" ]]; then
    mkdir -p "$SPM_SOURCE_PACKAGES_DIR"
    XCODE_EXTRA_ARGS+=("-clonedSourcePackagesDirPath" "$SPM_SOURCE_PACKAGES_DIR")
  fi
}

run_xcodebuild_build() {
  local log_file="$1"
  mkdir -p "$(dirname "$log_file")"
  log "Building $SUITE for iOS Simulator ($(uname -m))"
  common_xcode_args
  local selection=()
  [[ "$SUITE" == "all" ]] || selection=("-only-testing:${SUITE}")
  set +e
  xcodebuild build-for-testing \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -destination "generic/platform=iOS Simulator" \
    ${selection[@]+"${selection[@]}"} \
    -skipPackageUpdates \
    -onlyUsePackageVersionsFromResolvedFile \
    ${XCODE_EXTRA_ARGS[@]+"${XCODE_EXTRA_ARGS[@]}"} \
    ARCHS="$(uname -m)" \
    ONLY_ACTIVE_ARCH=YES \
    COMPILER_INDEX_STORE_ENABLE=NO \
    SWIFT_EMIT_LOC_STRINGS=NO \
    ENABLE_PREVIEWS=NO \
    ENABLE_CODE_COVERAGE=NO \
    2>&1 | tee "$log_file"
  local code=${PIPESTATUS[0]}
  set -e
  return "$code"
}

run_xcodebuild() {
  local udid="$1"
  local bundle="$2"
  local log_file="$3"
  mkdir -p "$(dirname "$bundle")" "$(dirname "$log_file")"
  rm -rf "$bundle"
  local source_args=()
  if [[ -n "$XCTESTRUN" ]]; then
    # Products built by another job: no project, packages or DerivedData needed.
    source_args=(-xctestrun "$XCTESTRUN")
  else
    common_xcode_args
    source_args=(-project "$PROJECT" -scheme "$SCHEME" ${XCODE_EXTRA_ARGS[@]+"${XCODE_EXTRA_ARGS[@]}"})
  fi
  local action="test"
  local build_flags=(
    COMPILER_INDEX_STORE_ENABLE=NO
    SWIFT_EMIT_LOC_STRINGS=NO
    ENABLE_PREVIEWS=NO
    ENABLE_CODE_COVERAGE=NO
  )
  if [[ "$WITHOUT_BUILDING" -eq 1 ]]; then
    action="test-without-building"
    build_flags=()
  fi
  log "Running $SUITE ($UI_PROFILE profile, shard $SHARD, $action) on $udid"
  set +e
  xcodebuild "$action" \
    "${source_args[@]}" \
    -destination "platform=iOS Simulator,id=${udid}" \
    -parallel-testing-enabled NO \
    "${test_selection[@]}" \
    -resultBundlePath "$bundle" \
    ${build_flags[@]+"${build_flags[@]}"} \
    2>&1 | tee "$log_file"
  local code=${PIPESTATUS[0]}
  set -e
  return "$code"
}

list_ui_tests() {
  # Full-profile shards need method names; read them from the UI test sources.
  python3 - "${TINGYE_UI_TEST_DIR:-TingyeUITests}" <<'PY'
import pathlib, re, sys
for path in sorted(pathlib.Path(sys.argv[1]).glob("*.swift")):
    cls = None
    for line in path.read_text().splitlines():
        m = re.match(r"\s*(?:final\s+)?class\s+(\w+)\s*:\s*XCTestCase", line)
        if m:
            cls = m.group(1)
            continue
        m = re.match(r"\s*(?:@MainActor\s+)?func\s+(test\w+)\s*\(\s*\)", line)
        if m and cls:
            print(f"{cls}/{m.group(1)}")
PY
}

pick_shard() {
  # Longest-processing-time-first split, weighted by measured CI durations so
  # each shard finishes at about the same time. Unknown tests count as 60 s.
  local index="$1" count="$2"
  shift 2
  python3 - "$index" "$count" "$@" <<'PY'
import sys
index, count, tests = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3:]
# Seconds per test on the GitHub xcode-27 runner (Tests run 53114228466).
seconds = {
    "testAppThemePickerSwitchesEveryTheme": 298,
    "testOriginalReaderKeepsTypographyAndContentsReachable": 111,
    "testReaderKeepsActionSlotsAndChapterNavigationDoesNotSeekAudio": 95,
    "testOriginalReaderChromeDoesNotResizeOrMoveItsColumn": 94,
    "testEPUBDerivedFixtureSmokeAndSearch": 84,
    "testPDFReaderKeepsReadingToolsAndNotesReachable": 79,
    "testLaunchResumeOpensMostRecentReadingAndCanReturnToShelf": 60,
    "testMiniPlayerOnlyExpandsAndTogglesAndEndNeedsConfirmation": 57,
    "testPDFReaderChromeDoesNotResizeScaleOrMoveItsPage": 52,
    "testShelfViewOptionsPanelFiltersSortsAndProtectsDeletion": 52,
    "testSystemFilePickerPresentsFromSources": 52,
    "testMarginProfileAndReadingStatsRemainAvailable": 46,
    "testLandscapePlayerKeepsPlaybackVisible": 39,
    "testLargestTypePlayerControlsRemainReachable": 35,
    "testMixedImportUsesResultsInsteadOfSuccessAlert": 31,
    "testPlayerToolsAreDirectAndPreservePausedState": 30,
    "testPlayerCanScrubSentencesAndKeepPaused": 29,
}
weight = lambda t: seconds.get(t.rsplit("/", 1)[-1], 60)
loads = [0] * count
shards = [[] for _ in range(count)]
for test in sorted(tests, key=lambda t: (-weight(t), t)):
    slot = min(range(count), key=lambda i: (loads[i], i))
    loads[slot] += weight(test)
    shards[slot].append(test)
print(f"Shard {index}/{count}: ~{loads[index - 1]} s of {sum(loads)} s", file=sys.stderr)
print("\n".join(shards[index - 1]))
PY
}

case "$CMD" in
  prepare)
    log "Preparing simulator"
    if [[ -z "$UDID" ]]; then
      UDID="$(pick_iphone_simulator)"
    fi
    prepare_udid "$UDID"
    log "Simulator prepared"
    ;;
  wait-prepared)
    # Pairs with a background `prepare` that writes TestResults/sim-udid.txt,
    # sim-prepare.log and, once finished, its exit code to sim-prepare.exit.
    for _ in $(seq 1 900); do
      [[ -f TestResults/sim-prepare.exit ]] && break
      sleep 1
    done
    cat TestResults/sim-prepare.log >&2 || true
    if [[ "$(cat TestResults/sim-prepare.exit 2>/dev/null)" != "0" ]]; then
      log "Simulator preparation failed or timed out"
      exit 1
    fi
    UDID="$(cat TestResults/sim-udid.txt)"
    [[ -n "${GITHUB_OUTPUT:-}" ]] && echo "udid=$UDID" >> "$GITHUB_OUTPUT"
    log "Using simulator UDID: $UDID"
    ;;
  build)
    [[ -n "$SUITE" && -n "$LOG_PATH" ]] || usage
    run_xcodebuild_build "$LOG_PATH"
    ;;
  test)
    [[ -n "$UDID" && -n "$SUITE" && -n "$RESULT_BUNDLE" && -n "$LOG_PATH" ]] || usage
    [[ "$SHARD" =~ ^([1-9][0-9]*)/([1-9][0-9]*)$ ]] || usage
    shard_index="${BASH_REMATCH[1]}"
    shard_count="${BASH_REMATCH[2]}"
    (( shard_index <= shard_count )) || usage
    if (( shard_count > 1 )) && [[ "$SUITE" != "TingyeUITests" ]]; then
      log "--shard is only supported for TingyeUITests"
      usage
    fi
    test_selection=("-only-testing:${SUITE}")
    candidates=()
    case "$UI_PROFILE" in
      full)
        if (( shard_count > 1 )); then
          while IFS= read -r test; do candidates+=("$test"); done < <(list_ui_tests)
        fi
        ;;
      smoke)
        [[ "$SUITE" == "TingyeUITests" ]] || usage
        # Keep one representative flow for each critical surface and format.
        for test in \
          testAppThemePickerSwitchesEveryTheme \
          testLaunchResumeOpensMostRecentReadingAndCanReturnToShelf \
          testShelfViewOptionsPanelFiltersSortsAndProtectsDeletion \
          testEPUBDerivedFixtureSmokeAndSearch \
          testOriginalReaderKeepsTypographyAndContentsReachable \
          testMarginProfileAndReadingStatsRemainAvailable \
          testPDFReaderKeepsReadingToolsAndNotesReachable \
          testOriginalReaderChromeDoesNotResizeOrMoveItsColumn \
          testPDFReaderChromeDoesNotResizeScaleOrMoveItsPage \
          testReaderKeepsActionSlotsAndChapterNavigationDoesNotSeekAudio \
          testMiniPlayerOnlyExpandsAndTogglesAndEndNeedsConfirmation \
          testPlayerCanScrubSentencesAndKeepPaused \
          testPlayerToolsAreDirectAndPreservePausedState \
          testLandscapePlayerKeepsPlaybackVisible \
          testLargestTypePlayerControlsRemainReachable \
          testMixedImportUsesResultsInsteadOfSuccessAlert \
          testSystemFilePickerPresentsFromSources; do
          candidates+=("DesignFlowTests/${test}")
        done
        # A renamed or deleted test would otherwise be skipped silently by -only-testing.
        known="$(list_ui_tests)"
        for test in "${candidates[@]}"; do
          if ! grep -qxF "$test" <<<"$known"; then
            log "Smoke test $test no longer exists in TingyeUITests"
            exit 2
          fi
        done
        ;;
      *) usage ;;
    esac
    if (( ${#candidates[@]} > 0 )); then
      test_selection=()
      while IFS= read -r test; do
        test_selection+=("-only-testing:${SUITE}/${test}")
      done < <(pick_shard "$shard_index" "$shard_count" "${candidates[@]}")
      if (( ${#test_selection[@]} == 0 )); then
        log "Shard $SHARD has no tests"
        exit 0
      fi
      log "Shard $SHARD runs ${#test_selection[@]} of ${#candidates[@]} tests"
    fi
    # Capture the real exit code via `|| code=$?`. Reading `$?` after
    # `if run_xcodebuild; then ...; fi` would yield 0 even on failure.
    first_code=0
    run_xcodebuild "$UDID" "$RESULT_BUNDLE" "$LOG_PATH" || first_code=$?
    if [[ "$first_code" -eq 0 ]]; then
      exit 0
    fi
    if ! is_startup_runner_crash "$LOG_PATH"; then
      log "xcodebuild exited $first_code; not retrying"
      exit "$first_code"
    fi

    log "Retrying once on a freshly created simulator (first attempt exit $first_code)"
    if [[ -d "$RESULT_BUNDLE" ]]; then
      rm -rf "${RESULT_BUNDLE%.xcresult}-attempt1.xcresult"
      mv "$RESULT_BUNDLE" "${RESULT_BUNDLE%.xcresult}-attempt1.xcresult"
    fi
    if [[ -f "$LOG_PATH" ]]; then
      cp "$LOG_PATH" "${LOG_PATH}.attempt1"
    fi
    shutdown_simulator "$UDID"
    if ! fresh="$(create_fresh_simulator "$UDID")" || [[ -z "$fresh" ]]; then
      log "Could not create a fresh simulator for the retry"
      exit "$first_code"
    fi
    if ! prepared="$(prepare_udid "$fresh")" || [[ -z "$prepared" ]]; then
      log "Could not prepare a healthy simulator for the retry"
      exit "$first_code"
    fi
    retry_code=0
    run_xcodebuild "$prepared" "$RESULT_BUNDLE" "$LOG_PATH" || retry_code=$?
    if [[ "$retry_code" -eq 0 ]]; then
      log "Retry on $prepared succeeded"
      exit 0
    fi
    log "Retry on $prepared exited $retry_code"
    exit "$retry_code"
    ;;
  *)
    usage
    ;;
esac
