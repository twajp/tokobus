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

# XCTest is kept alive for the public XCUIHinge and XCUIDevice APIs.
# Each host request and acknowledgement uses a new, atomic file.
test_pid=
tail_pid=
control=
sequence=0
log="diagnostics/xctest.log"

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
  tail -n 100 "$log"
  return 1
}

request_xcui() {
  sequence=$((sequence + 1))
  local request="$control/request-$sequence"
  local ack="$control/ack-$sequence"
  local deadline=$((SECONDS + 75))
  printf '%s\n' "$*" > "$request.tmp" || return 1
  mv "$request.tmp" "$request" || return 1
  echo "Requested native action: $*"
  while (( SECONDS < deadline )); do
    if [[ -f "$ack" ]]; then return 0; fi
    if ! kill -0 "$test_pid" 2>/dev/null; then break; fi
    sleep 1
  done
  echo "::error::XCTest did not acknowledge $*"
  tail -n 100 "$log"
  return 1
}

launch_app() {
  local appearance=${1:-light}
  retry_command 75 xcrun simctl ui "$SIMULATOR_UDID" appearance "$appearance" || return 1
  request_xcui launch || return 1
  sleep 12
}

take_screenshot() {
  local display=$1 file=$2 timeout=$3
  local command=(xcrun simctl io "$SIMULATOR_UDID" screenshot --type=png)
  if [[ "$display" != default ]]; then command+=(--display="$display"); fi
  rm -f "$file"
  run_bounded "$timeout" "${command[@]}" "$file"
}

# Validate pixels, not just the orientation returned by XCUIDevice.
probe_orientation() {
  local folder=$1 orientation=$2 display=$3
  local probe="$RUNNER_TEMP/orientation-probe.png"
  take_screenshot "$display" "$probe" 45 &&
    "$RUNNER_TEMP/screenshot-validator" check "$probe" "$folder" "$orientation"
}

select_orientation() {
  local folder=$1 orientation=$2 display=$3
  local candidate
  local candidates
  # Duo's inner screen can be physically quarter-turned relative to the cover.
  # Preserve the tested candidates and fall back to the logical orientation.
  if [[ "$display" == default && "$orientation" == portrait ]]; then
    candidates=(portrait)
  elif [[ "$display" == default ]]; then
    candidates=(landscape-left landscape-right)
  elif [[ "$display" == 1 && "$orientation" == portrait ]]; then
    candidates=(portrait landscape-left landscape-right)
  elif [[ "$display" == 1 && "$orientation" == landscape ]]; then
    candidates=(landscape-left landscape-right portrait)
  elif [[ "$display" == 3 && "$orientation" == portrait ]]; then
    candidates=(landscape-left landscape-right portrait)
  else
    candidates=(portrait pud landscape-left landscape-right)
  fi
  if probe_orientation "$folder" "$orientation" "$display"; then return 0; fi
  for candidate in "${candidates[@]}"; do
    if request_xcui orientation "$candidate"; then
      sleep 7
      if probe_orientation "$folder" "$orientation" "$display"; then return 0; fi
    fi
  done
  echo "::error::$folder did not reach $orientation"
  run_bounded 30 xcrun simctl spawn "$SIMULATOR_UDID" log show --last 10m --style compact --predicate 'process == "SpringBoard" AND eventMessage CONTAINS "currentPose:"' > "diagnostics/${folder##*/}-$orientation-poses.log" 2>&1 || true
  return 1
}

capture_pair() {
  local folder=$1 orientation=$2 display=$3
  local appearance file temporary attempt
  local light="screenshots/$folder/$orientation-light.png"
  local checks
  mkdir -p "screenshots/$folder" || return 1
  for appearance in light dark; do
    file="screenshots/$folder/$orientation-$appearance.png"
    temporary="$RUNNER_TEMP/capture-$orientation-$appearance.png"
    checks=(check "$temporary" "$folder" "$orientation")
    if [[ "$appearance" == dark ]]; then checks+=("$light"); fi
    echo "Capturing $folder/$orientation-$appearance.png"
    retry_command 75 xcrun simctl ui "$SIMULATOR_UDID" appearance "$appearance" || return 1
    for attempt in 1 2 3; do
      if [[ "$attempt" == 3 ]]; then
        # Relaunch if an existing app scene did not adopt the system theme.
        launch_app "$appearance" || return 1
        select_orientation "$folder" "$orientation" "$display" || return 1
      else
        sleep 5
      fi
      if take_screenshot "$display" "$temporary" 75 &&
         "$RUNNER_TEMP/screenshot-validator" "${checks[@]}"; then
        mv -f "$temporary" "$file" || return 1
        break
      fi
      echo "Capture did not match the requested pose/appearance (attempt $attempt/3)"
    done
    test -s "$file" || return 1
    echo "Saved $file"
  done
}

capture_panel() {
  local folder=$1 display=$2 angle=${3:-}
  local orientation failed=0
  if [[ -n "$angle" ]]; then
    request_xcui hinge "$angle" || return 1
    sleep 8
  fi
  launch_app light || return 1
  if [[ "$display" != default ]]; then
    run_bounded 30 xcrun simctl io "$SIMULATOR_UDID" enumerate | tee "diagnostics/displays-${folder##*/}.log" || true
  fi
  for orientation in portrait landscape; do
    if select_orientation "$folder" "$orientation" "$display" &&
       capture_pair "$folder" "$orientation" "$display"; then
      echo "Verified capture: $folder $orientation"
    else
      failed=1
    fi
  done
  return "$failed"
}

echo "Starting native XCTest controller"
: > "$log"
tail -n +1 -F "$log" &
tail_pid=$!
xcodebuild test-without-building \
  -xctestrun "$SCREENSHOT_XCTESTRUN" \
  -destination "platform=iOS Simulator,id=$SIMULATOR_UDID" \
  -parallel-testing-enabled NO \
  -resultBundlePath "$RUNNER_TEMP/screenshot.xcresult" \
  > "$log" 2>&1 &
test_pid=$!

wait_for_control
failed=0
if [[ "$DEVICE_SLUG" == iphone-duo ]]; then
  capture_panel "$DEVICE_SLUG/outer" 1 0 || failed=1
  capture_panel "$DEVICE_SLUG/inner" 3 180 || failed=1
else
  capture_panel "$DEVICE_SLUG" default || failed=1
fi
if ! request_xcui finish; then
  failed=1
  kill "$test_pid" 2>/dev/null || true
fi
if ! wait "$test_pid"; then
  tail -n 100 "$log"
  failed=1
fi
test_pid=
exit "$failed"
