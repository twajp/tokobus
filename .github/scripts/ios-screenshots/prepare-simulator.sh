#!/usr/bin/env bash
set -euo pipefail

mkdir -p screenshots diagnostics
xcodebuild -version
xcrun simctl list runtimes
xcrun simctl list devicetypes

# A platform version may have multiple runtimes, including a dedicated Duo
# runtime. Try compatible runtimes rather than assuming one identifier.
select_device() {
  local runtimes runtime udid
  runtimes=$(xcrun simctl list runtimes -j | jq -r --arg version "$IOS_VERSION" '
    [.runtimes[] | select(.isAvailable and
      (.version == $version or .version == ($version + ".0")) and
      (.identifier | startswith("com.apple.CoreSimulator.SimRuntime.iOS-")))]
    | sort_by(if (.identifier | endswith("-iPhone19-4")) then 0 else 1 end)
    | .[].identifier') || return 1

  while IFS= read -r runtime; do
    [[ -n "$runtime" ]] || continue
    udid=$(xcrun simctl list devices available -j | jq -r       --arg runtime "$runtime" --arg name "$DEVICE_NAME" --arg type "$DEVICE_TYPE"       'first(.devices[$runtime][]? | select(.name == $name or .deviceTypeIdentifier == $type) | .udid) // empty') || continue
    if [[ -z "$udid" ]]; then
      udid=$(xcrun simctl create "$DEVICE_NAME" "$DEVICE_TYPE" "$runtime") || continue
    fi
    [[ -n "$udid" ]] || continue
    printf 'SIMULATOR_UDID=%s\nIOS_RUNTIME=%s\n' "$udid" "$runtime" >> "$GITHUB_ENV"
    printf '%s: %s (%s)\n' "$DEVICE_NAME" "$udid" "$runtime" | tee diagnostics/selected-device.txt
    return 0
  done <<< "$runtimes"
  return 1
}

if ! select_device; then
  echo "Downloading iOS $IOS_VERSION simulator runtime"
  if ! xcodebuild -downloadPlatform iOS -buildVersion "$IOS_VERSION" 2>&1 | tee diagnostics/runtime-download.log; then
    echo "::warning::Runtime download returned an error; checking installed runtimes again"
  fi
  xcrun simctl list runtimes | tee diagnostics/runtimes.txt
  if ! select_device; then
    echo "::error::No available iOS $IOS_VERSION runtime supports $DEVICE_NAME"
    exit 1
  fi
fi
xcrun simctl list devices available | tee diagnostics/devices.txt
