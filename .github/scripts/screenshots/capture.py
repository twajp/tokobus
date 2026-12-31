"""Capture and verify screenshots for one configured device."""

import os
import subprocess
import time
import traceback
from pathlib import Path

from appium_session import appium_session
from devices import (
    Display,
    displays_for,
    orientation_candidates,
    override_ios_status_bar,
    prepare_duo,
    preserve_duo_native_resolution,  # TODO(appium-duo-resolution): Remove with the fallback.
    relaunch,
    set_theme,
)
from image_validation import Metrics, validate

OUTPUT = Path("screenshots")
DIAGNOSTICS = Path("diagnostics")
ORIENTATIONS = ("portrait", "landscape")
CAPTURE_ATTEMPTS = 3


def screenshot_path(platform: str, display: Display, orientation: str,
                    appearance: str) -> Path:
    return OUTPUT / platform / display.folder / f"{orientation}-{appearance}.png"


def capture_variant(driver, platform: str, serial: str, display: Display,
                    orientation: str, appearance: str, light: Metrics | None = None,
                    *, selected_display: int | None = None) -> Metrics:
    destination = screenshot_path(platform, display, orientation, appearance)
    destination.parent.mkdir(parents=True, exist_ok=True)
    last_error = None
    for attempt in range(1, CAPTURE_ATTEMPTS + 1):
        try:
            set_theme(driver, platform, serial, appearance)
            relaunch(driver, platform)
            for candidate in orientation_candidates(display, orientation):
                data = None
                try:
                    driver.orientation = candidate
                    time.sleep(6)
                    # Capture through Appium first. Never rotate, resize or crop.
                    data = driver.get_screenshot_as_png()
                    # TODO(appium-duo-resolution): Remove this fallback block after the upstream fix.
                    if platform == "ios" and selected_display is not None:
                        data = preserve_duo_native_resolution(data, serial, display, selected_display)
                    metrics = validate(data, display, orientation, light)
                    destination.write_bytes(data)
                    print(f"Saved {destination}", flush=True)
                    return metrics
                except Exception as exc:
                    last_error = exc
                    print(f"Orientation command {candidate}: {exc}", flush=True)
                    # Preserve the attempted original image separately for diagnosis.
                    if data is not None:
                        failed = DIAGNOSTICS / "failed" / display.folder / f"{orientation}-{appearance}-{attempt}-{candidate}.png"
                        failed.parent.mkdir(parents=True, exist_ok=True)
                        failed.write_bytes(data)
            raise RuntimeError(f"No valid {orientation} image: {last_error}")
        except Exception as exc:
            last_error = exc
            print(f"{destination} attempt {attempt}/{CAPTURE_ATTEMPTS} failed: {exc}", flush=True)
            if attempt < CAPTURE_ATTEMPTS:
                time.sleep(3)
    raise RuntimeError(f"Failed to capture {destination}") from last_error


def capture_all(driver, platform: str, serial: str, displays: list[Display]) -> None:
    failures = []
    for display in displays:
        # TODO(appium-duo-resolution): Remove ID plumbing with the fallback.
        selected_display = None
        if display.hinge_angle is not None:
            try:
                selected_display = prepare_duo(driver, display)
            except Exception:
                traceback.print_exc()
                failures.append(display.folder)
                continue
        for orientation in ORIENTATIONS:
            try:
                light = capture_variant(driver, platform, serial, display, orientation, "light",
                                        selected_display=selected_display)
                capture_variant(driver, platform, serial, display, orientation, "dark", light,
                                selected_display=selected_display)
            except Exception:
                traceback.print_exc()
                failures.append(f"{display.folder}/{orientation}")
    if failures:
        raise RuntimeError(f"Screenshot capture failed: {', '.join(failures)}")


def verify_all(platform: str, displays: list[Display]) -> None:
    expected_paths = set()
    for display in displays:
        for orientation in ORIENTATIONS:
            light = screenshot_path(platform, display, orientation, "light")
            dark = screenshot_path(platform, display, orientation, "dark")
            expected_paths.update((light, dark))
            metrics = validate(light.read_bytes(), display, orientation)
            validate(dark.read_bytes(), display, orientation, metrics)
    if set(OUTPUT.rglob("*.png")) != expected_paths:
        raise RuntimeError("Unexpected screenshot paths or file count")
    print(f"Verified all {len(expected_paths)} screenshots", flush=True)


def main() -> None:
    platform = os.environ["SCREENSHOT_PLATFORM"]
    slug = os.environ["DEVICE_SLUG"]
    if platform not in ("ios", "android"):
        raise ValueError(f"Unknown platform {platform}")
    OUTPUT.mkdir(exist_ok=True)
    DIAGNOSTICS.mkdir(exist_ok=True)
    if platform == "ios":
        serial = os.environ["SIMULATOR_UDID"]
        app_path = Path("build/ios/iphonesimulator/Runner.app")
    else:
        serial = subprocess.check_output(["adb", "get-serialno"], text=True, timeout=30).strip()
        if not serial.startswith("emulator-"):
            raise RuntimeError(f"Expected an Android emulator, got {serial}")
        app_path = Path("build/app/outputs/flutter-apk/app-debug.apk")
    displays = displays_for(platform, slug, serial)
    with appium_session(platform, serial, os.environ["DEVICE_NAME"], app_path,
                        DIAGNOSTICS / "appium.log") as driver:
        if platform == "ios":
            override_ios_status_bar(serial)
        capture_all(driver, platform, serial, displays)
        verify_all(platform, displays)


if __name__ == "__main__":
    main()
