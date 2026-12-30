#!/usr/bin/env bash
set -euo pipefail

# Bound each simulator operation independently: a stalled display
# query or screenshot must not consume the entire job timeout.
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
  retry_command 75 xcrun simctl ui "$SIMULATOR_UDID" appearance light || return 1
  retry_command 90 xcrun simctl launch --terminate-running-process "$SIMULATOR_UDID" "$APP_BUNDLE_ID" -AppleLanguages '(ja)' -AppleLocale ja_JP || return 1
  sleep 12
}

capture_pair() {
  local folder=$1 orientation=$2 display=$3
  local appearance file temporary
  mkdir -p "screenshots/$orientation/$folder" || return 1
  for appearance in light dark; do
    file="screenshots/$orientation/$folder/$orientation-$appearance.png"
    echo "Capturing $folder/$orientation-$appearance.png"
    retry_command 75 xcrun simctl ui "$SIMULATOR_UDID" appearance "$appearance" || return 1
    sleep 4
    if [[ "$display" == default ]]; then
      retry_command 75 xcrun simctl io "$SIMULATOR_UDID" screenshot --type=png "$file" || return 1
    else
      # Never publish a Duo screenshot with the wrong orientation
      # or an inactive display, even if simctl returned success.
      temporary="$RUNNER_TEMP/duo-$display-$orientation-$appearance.png"
      rm -f "$temporary"
      retry_command 75 xcrun simctl io "$SIMULATOR_UDID" screenshot --type=png --display="$display" "$temporary" || return 1
      "$RUNNER_TEMP/check-duo-image" "$temporary" "$orientation" "$display" || return 1
      mv -f "$temporary" "$file" || return 1
    fi
    test -s "$file" || return 1
    echo "Saved $file"
  done
}
duo_pose() {
  retry_command 60 xcrun simctl spawn "$SIMULATOR_UDID" "$RUNNER_TEMP/duo-pose" "$@"
}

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
  # The inner panel is a quarter turn relative to the cover.
  # Appium PR #81/#156 confirms these physical panel mappings.
  local candidates
  if [[ "$display" == 1 && "$orientation" == portrait ]]; then
    candidates=(portrait)
  elif [[ "$display" == 1 && "$orientation" == landscape ]]; then
    candidates=(landscape-left landscape-right)
  elif [[ "$display" == 3 && "$orientation" == portrait ]]; then
    candidates=(landscape-left landscape-right)
  else
    candidates=(portrait pud)
  fi
  if duo_probe "$orientation" "$display"; then return 0; fi
  for candidate in "${candidates[@]}"; do
    # Only a live screenshot of the required physical dimensions
    # proves rotation; a successfully posted event alone does not.
    if duo_pose orientation "$candidate"; then
      sleep 7
      if duo_probe "$orientation" "$display"; then return 0; fi
    fi
  done
  echo "::error::Duo display $display did not reach $orientation"
  run_bounded 30 xcrun simctl spawn "$SIMULATOR_UDID" log show --last 10m --style compact --predicate 'process == "SpringBoard" AND eventMessage CONTAINS "currentPose:"' > "diagnostics/duo-${folder##*/}-$orientation-poses.log" 2>&1 || true
  return 1
}

capture_duo_display() {
  local folder=$1 display=$2 angle=$3
  local orientation failed=0
  duo_pose hinge "$angle" || return 1
  sleep 8
  launch_app || return 1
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

# Normal devices begin in portrait; Duo captures both orientations per panel.
capture_initial() {
  run_bounded 45 xcrun simctl status_bar "$SIMULATOR_UDID" override --time '9:41' --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100 || true
  retry_command 120 xcrun simctl install "$SIMULATOR_UDID" build/ios/iphonesimulator/Runner.app
  if [[ "$DEVICE_SLUG" == iphone-duo ]]; then
    failed=0
    capture_duo_display "$DEVICE_SLUG/outer" 1 0 || failed=1
    capture_duo_display "$DEVICE_SLUG/inner" 3 180 || failed=1
    return "$failed"
  fi
  launch_app
  capture_pair "$DEVICE_SLUG" portrait default
}

# Normal devices use an XCTest session to rotate the physical simulator.
capture_landscape() {
  udid=$SIMULATOR_UDID
  slug=$DEVICE_SLUG
  test_pid=
  tail_pid=
  cleanup() {
    if [[ -n "$test_pid" ]]; then kill "$test_pid" 2>/dev/null || true; fi
    if [[ -n "$tail_pid" ]]; then kill "$tail_pid" 2>/dev/null || true; fi
  }
  trap cleanup EXIT

  wait_for_ready() {
    echo "Waiting for XCTest: landscape"
    local deadline=$((SECONDS + 720))
    local container
    while (( SECONDS < deadline )); do
      container=$(run_bounded 30 xcrun simctl get_app_container "$udid" "$SCREENSHOT_RUNNER_BUNDLE" data 2>/dev/null || true)
      if [[ -n "$container" && -f "$container/Documents/capture-control/ready-landscape" ]]; then
        control="$container/Documents/capture-control"
        echo "XCTest ready: landscape"
        return 0
      fi
      if ! kill -0 "$test_pid" 2>/dev/null; then
        echo "UI test exited before landscape was ready"
        tail -n 100 "diagnostics/$slug-xctest.log"
        return 1
      fi
      sleep 2
    done
    echo "Timed out waiting for $slug landscape"
    tail -n 100 "diagnostics/$slug-xctest.log"
    return 1
  }

  echo "Starting XCTest on $DEVICE_NAME"
  log="diagnostics/$slug-xctest.log"
  : > "$log"
  tail -n +1 -F "$log" &
  tail_pid=$!
  xcodebuild test-without-building \
    -xctestrun "$SCREENSHOT_XCTESTRUN" \
    -destination "platform=iOS Simulator,id=$udid" \
    -parallel-testing-enabled NO \
    -resultBundlePath "$RUNNER_TEMP/$slug.xcresult" \
    > "$log" 2>&1 &
  test_pid=$!

  wait_for_ready
  launch_app
  capture_pair "$slug" landscape default
  touch "$control/ack-landscape"
  wait "$test_pid" || { tail -n 100 "$log"; exit 1; }
  test_pid=
}

case "${1:-}" in
  initial) capture_initial ;;
  landscape) capture_landscape ;;
  *) echo "Usage: $0 initial|landscape" >&2; exit 2 ;;
esac
