#!/usr/bin/env bash
set -euo pipefail

mkdir -p screenshots diagnostics
xcodebuild -version
xcrun simctl list runtimes
xcrun simctl list devicetypes
if ! xcrun simctl list runtimes -j | jq -e --arg runtime "$IOS_RUNTIME" '.runtimes[] | select(.identifier == $runtime and .isAvailable)' > /dev/null; then
  xcodebuild -downloadPlatform iOS -buildVersion "$IOS_VERSION"
fi
xcrun simctl list runtimes -j | jq -e --arg runtime "$IOS_RUNTIME" '.runtimes[] | select(.identifier == $runtime and .isAvailable)' > /dev/null
udid=$(xcrun simctl list devices available -j | jq -r --arg runtime "$IOS_RUNTIME" --arg name "$DEVICE_NAME" --arg type "$DEVICE_TYPE" 'first(.devices[$runtime][]? | select(.name == $name or .deviceTypeIdentifier == $type) | .udid) // empty')
if [[ -z "$udid" ]]; then
  udid=$(xcrun simctl create "$DEVICE_NAME" "$DEVICE_TYPE" "$IOS_RUNTIME")
fi
test -n "$udid"
echo "SIMULATOR_UDID=$udid" >> "$GITHUB_ENV"
printf '%s: %s (%s)\n' "$DEVICE_NAME" "$udid" "$IOS_RUNTIME" | tee diagnostics/selected-device.txt
xcrun simctl list devices available | tee diagnostics/devices.txt
