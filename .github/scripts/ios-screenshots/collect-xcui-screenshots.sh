#!/usr/bin/env bash
set -euo pipefail

mkdir -p screenshots diagnostics artifacts
result="$RUNNER_TEMP/duo-xcui.xcresult"
exported="$RUNNER_TEMP/xcui-attachments"

# Recover every PNG already written to the test runner's data container,
# including partial results if the XCTest session did not complete.
if [[ -n "${SIMULATOR_UDID:-}" && -n "${SCREENSHOT_RUNNER_BUNDLE:-}" ]]; then
  container=$(xcrun simctl get_app_container "$SIMULATOR_UDID" "$SCREENSHOT_RUNNER_BUNDLE" data 2>/dev/null || true)
  if [[ -n "$container" && -d "$container/Documents/screenshots" ]]; then
    cp -R "$container/Documents/screenshots/." screenshots/
  fi
fi

# Standard result-bundle attachment export is a second source if the test
# runner no longer exists. Use the explicit attachment names, not filenames
# assigned by xcresulttool.
count=$(find screenshots -type f -name '*.png' | wc -l | tr -d ' ')
if [[ "$count" -lt 8 && -d "$result" ]]; then
  mkdir -p "$exported"
  if xcrun xcresulttool export attachments --path "$result" --output-path "$exported" > diagnostics/export-attachments.log 2>&1; then
    if [[ -f "$exported/manifest.json" ]]; then
      cp "$exported/manifest.json" diagnostics/attachments-manifest.json
      for panel in outer inner; do
        for orientation in portrait landscape; do
          for appearance in light dark; do
            folder="screenshots/$orientation/iphone-duo/$panel"
            file="$folder/$orientation-$appearance.png"
            [[ -s "$file" ]] && continue
            name="tokobus-shot-$panel-$orientation-$appearance"
            attachment=$(jq -r --arg name "$name" '
              first(.[] | .attachments[]? |
                select((.suggestedHumanReadableName // "") | startswith($name)) |
                .exportedFileName) // empty' "$exported/manifest.json")
            if [[ -n "$attachment" && -f "$exported/$attachment" ]]; then
              mkdir -p "$folder"
              cp "$exported/$attachment" "$file"
            fi
          done
        done
      done
    fi
  else
    cat diagnostics/export-attachments.log
  fi
fi

# Match the previous successful consolidated artifact layout.
for orientation in portrait landscape; do
  if [[ -d "screenshots/$orientation" ]]; then
    cp -R "screenshots/$orientation/." artifacts/
  fi
done
find screenshots -type f -name '*.png' | sort | tee diagnostics/captured-files.txt
