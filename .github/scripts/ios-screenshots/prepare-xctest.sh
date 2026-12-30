#!/usr/bin/env bash
set -euo pipefail

# XCTest is needed only for the physical landscape rotation.
# App launch and screenshot capture are handled directly by simctl.
mkdir -p ios/ScreenshotUITests
cp "$SCREENSHOT_SCRIPTS/ScreenshotUITests.swift" ios/ScreenshotUITests/ScreenshotUITests.swift

# Xcodeproj is normally preinstalled with CocoaPods on macOS runners.
ruby -e 'require "xcodeproj"' || gem install xcodeproj --version 1.27.0 --no-document
ruby "$SCREENSHOT_SCRIPTS/configure-xctest.rb"

xcodebuild build-for-testing \
  -workspace ios/Runner.xcworkspace \
  -scheme ScreenshotUITests \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$RUNNER_TEMP/screenshot-build" \
  -parallel-testing-enabled NO \
  -jobs 2 \
  FLUTTER_TARGET=lib/screenshot_main.dart ARCHS=arm64 \
  > diagnostics/build-for-testing.log 2>&1 || { tail -n 120 diagnostics/build-for-testing.log; exit 1; }

xctestrun=$(find "$RUNNER_TEMP/screenshot-build/Build/Products" -name '*.xctestrun' -print -quit)
test -n "$xctestrun"
echo "SCREENSHOT_XCTESTRUN=$xctestrun" >> "$GITHUB_ENV"
test_runner=$(find "$RUNNER_TEMP/screenshot-build/Build/Products" -type d -name 'ScreenshotUITests-Runner.app' -print -quit)
test -n "$test_runner"
runner_bundle=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$test_runner/Info.plist")
echo "SCREENSHOT_RUNNER_BUNDLE=$runner_bundle" >> "$GITHUB_ENV"
