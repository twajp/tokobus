#!/usr/bin/env bash
set -euo pipefail

run_bounded() {
  python3 "$SCREENSHOT_SCRIPTS/run-with-timeout.py" "$@"
}

retry_command() {
  local timeout=$1
  shift
  local attempt
  for attempt in 1 2; do
    if run_bounded "$timeout" "$@"; then return 0; fi
    echo "Command failed (attempt $attempt/2): $*" >&2
    if [[ "$attempt" == 1 ]]; then sleep 5; fi
  done
  return 1
}

launch_app() {
  local appearance=${1:-light}
  retry_command 75 xcrun simctl ui "$SIMULATOR_UDID" appearance "$appearance" || return 1
  duo_pose launch || return 1
  sleep 12
}

# XCTest is kept alive for the public XCUIHinge and XCUIDevice APIs.
# Every pose request and acknowledgement uses a new, atomic file.
test_pid=
tail_pid=
control=
sequence=0

cleanup() {
  if [[ -n "$test_pid" ]]; then kill "$test_pid" 2>/dev/null || true; fi
  if [[ -n "$tail_pid" ]]; then kill "$tail_pid" 2>/dev/null || true; fi
}
trap cleanup EXIT

wait_for_control() {
  local deadline=$((SECONDS + 480))
  local container
  while (( SECONDS < deadline )); do
    container=$(run_bounded 30 xcrun simctl get_app_container "$SIMULATOR_UDID" "$SCREENSHOT_RUNNER_BUNDLE" data 2>/dev/null || true)
    if [[ -n "$container" && -f "$container/Documents/capture-control/ready" ]]; then
      control="$container/Documents/capture-control"
      return 0
    fi
    if ! kill -0 "$test_pid" 2>/dev/null; then break; fi
    sleep 2
  done
  echo "::error::XCTest did not become ready"
  tail -n 100 diagnostics/duo-xcui-xctest.log
  return 1
}

duo_pose() {
  sequence=$((sequence + 1))
  local request="$control/request-$sequence"
  local ack="$control/ack-$sequence"
  local deadline=$((SECONDS + 75))
  printf '%s\n' "$*" > "$request.tmp" || return 1
  mv "$request.tmp" "$request" || return 1
  echo "Requested native pose: $*"
  while (( SECONDS < deadline )); do
    if [[ -f "$ack" ]]; then return 0; fi
    if ! kill -0 "$test_pid" 2>/dev/null; then break; fi
    sleep 1
  done
  echo "::error::XCTest did not acknowledge $*"
  tail -n 100 diagnostics/duo-xcui-xctest.log
  return 1
}

# Capture only the requested display. Its dimensions and non-black pixels
# prove that the physical pose actually changed, not merely the API state.
duo_probe() {
  local orientation=$1 display=$2
  local probe="$RUNNER_TEMP/duo-orientation-probe.png"
  rm -f "$probe"
  run_bounded 45 xcrun simctl io "$SIMULATOR_UDID" screenshot --type=png --display="$display" "$probe" &&
    "$RUNNER_TEMP/check-duo-image" "$probe" "$orientation" "$display"
}

select_duo_orientation() {
  local orientation=$1 display=$2 folder=$3
  local candidate
  local candidates
  # Include the logical orientation as a fallback: the inner screen can
  # be physically quarter-turned relative to the cover.
  if [[ "$display" == 1 && "$orientation" == portrait ]]; then
    candidates=(portrait landscape-left landscape-right)
  elif [[ "$display" == 1 && "$orientation" == landscape ]]; then
    candidates=(landscape-left landscape-right portrait)
  elif [[ "$display" == 3 && "$orientation" == portrait ]]; then
    candidates=(landscape-left landscape-right portrait)
  else
    candidates=(portrait pud landscape-left landscape-right)
  fi
  if duo_probe "$orientation" "$display"; then return 0; fi
  for candidate in "${candidates[@]}"; do
    if duo_pose orientation "$candidate"; then
      sleep 7
      if duo_probe "$orientation" "$display"; then return 0; fi
    fi
  done
  echo "::error::Duo display $display did not reach $orientation"
  run_bounded 30 xcrun simctl spawn "$SIMULATOR_UDID" log show --last 10m --style compact --predicate 'process == "SpringBoard" AND eventMessage CONTAINS "currentPose:"' > "diagnostics/duo-${folder##*/}-$orientation-poses.log" 2>&1 || true
  return 1
}

capture_pair() {
  local folder=$1 orientation=$2 display=$3
  local appearance file temporary attempt
  local light="screenshots/$orientation/$folder/$orientation-light.png"
  local checks
  mkdir -p "screenshots/$orientation/$folder" || return 1
  for appearance in light dark; do
    file="screenshots/$orientation/$folder/$orientation-$appearance.png"
    temporary="$RUNNER_TEMP/duo-$display-$orientation-$appearance.png"
    checks=("$temporary" "$orientation" "$display")
    if [[ "$appearance" == dark ]]; then checks+=("$light"); fi
    echo "Capturing $folder/$orientation-$appearance.png"
    retry_command 75 xcrun simctl ui "$SIMULATOR_UDID" appearance "$appearance" || return 1
    for attempt in 1 2 3; do
      if [[ "$attempt" == 3 ]]; then
        # An app relaunch inherits the selected system appearance if the
        # running scene has not refreshed after a theme change.
        launch_app "$appearance" || return 1
        select_duo_orientation "$orientation" "$display" "$folder" || return 1
      else
        sleep 5
      fi
      rm -f "$temporary"
      if run_bounded 75 xcrun simctl io "$SIMULATOR_UDID" screenshot --type=png --display="$display" "$temporary" &&
         "$RUNNER_TEMP/check-duo-image" "${checks[@]}"; then
        mv -f "$temporary" "$file" || return 1
        break
      fi
      echo "Capture did not match the requested pose/appearance (attempt $attempt/3)"
    done
    test -s "$file" || return 1
    echo "Saved $file"
  done
}

capture_duo_display() {
  local folder=$1 display=$2 angle=$3
  local orientation failed=0
  duo_pose hinge "$angle" || return 1
  sleep 8
  launch_app light || return 1
  run_bounded 30 xcrun simctl io "$SIMULATOR_UDID" enumerate | tee "diagnostics/displays-${folder##*/}.log" || true
  for orientation in portrait landscape; do
    if select_duo_orientation "$orientation" "$display" "$folder" &&
       capture_pair "$folder" "$orientation" "$display"; then
      echo "Verified capture: $folder $orientation"
    else
      failed=1
    fi
  done
  return "$failed"
}

echo "Starting native XCTest pose controller"
: > diagnostics/duo-xcui-xctest.log
tail -n +1 -F diagnostics/duo-xcui-xctest.log &
tail_pid=$!
xcodebuild test-without-building \
  -xctestrun "$SCREENSHOT_XCTESTRUN" \
  -destination "platform=iOS Simulator,id=$SIMULATOR_UDID" \
  -parallel-testing-enabled NO \
  -resultBundlePath "$RUNNER_TEMP/duo-xcui.xcresult" \
  > diagnostics/duo-xcui-xctest.log 2>&1 &
test_pid=$!

wait_for_control
failed=0
capture_duo_display "$DEVICE_SLUG/outer" 1 0 || failed=1
capture_duo_display "$DEVICE_SLUG/inner" 3 180 || failed=1
if ! duo_pose finish; then
  failed=1
  kill "$test_pid" 2>/dev/null || true
fi
if ! wait "$test_pid"; then
  tail -n 100 diagnostics/duo-xcui-xctest.log
  failed=1
fi
test_pid=
exit "$failed"
