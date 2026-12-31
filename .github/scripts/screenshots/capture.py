"""Capture and verify screenshots for one configured device."""

import contextlib
import io
import os
import subprocess
import time
import traceback
from pathlib import Path

from PIL import Image, ImageStat

from devices import (
    ANDROID_APP,
    IOS_APP,
    IOS_ARGUMENTS,
    Display,
    displays_for,
    orientation_candidates,
    override_ios_status_bar,
    prepare_appearance,
    prepare_duo,
    preserve_duo_native_resolution,  # TODO(appium-duo-resolution): Remove with the fallback.
)

OUTPUT = Path("screenshots")
DIAGNOSTICS = Path("diagnostics")
ORIENTATIONS = ("portrait", "landscape")
SERVER_URL = "http://127.0.0.1:4723"
CAPTURE_ATTEMPTS = 3


def validate(data: bytes, display: Display, orientation: str,
             light: float | None = None) -> float:
    expected = display.size if orientation == "portrait" else display.size[::-1]
    with Image.open(io.BytesIO(data)) as image:
        if image.format != "PNG":
            raise ValueError("Screenshot is not a PNG")
        if image.size != expected or expected[0] == expected[1]:
            raise ValueError(f"Expected {expected} ({orientation}), got {image.size}")

        # Sample for brightness checks only; the saved PNG is never modified.
        sample = image.convert("RGB").resize((80, 80), Image.Resampling.NEAREST)
        stats = ImageStat.Stat(sample)
        peak = max(maximum for _, maximum in stats.extrema) / 255
        mean = sum(stats.mean) / (3 * 255)

    print(f"{display.folder} {orientation}: {expected[0]}x{expected[1]}, "
          f"peak={peak:.3f}, mean={mean:.3f}", flush=True)
    if peak <= 0.08:
        raise ValueError("Inactive/black display")
    if light is not None and light <= mean + 0.1:
        raise ValueError("Dark appearance did not change sufficiently")
    return mean


def screenshot_path(platform: str, display: Display, orientation: str,
                    appearance: str) -> Path:
    return OUTPUT / platform / display.folder / f"{orientation}-{appearance}.png"


def capture_variant(driver, platform: str, serial: str, display: Display,
                    orientation: str, appearance: str, light: float | None = None,
                    *, selected_display: int | None = None) -> float:
    destination = screenshot_path(platform, display, orientation, appearance)
    destination.parent.mkdir(parents=True, exist_ok=True)
    last_error = None
    for attempt in range(1, CAPTURE_ATTEMPTS + 1):
        try:
            prepare_appearance(driver, platform, serial, appearance)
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
                    brightness = validate(data, display, orientation, light)
                    destination.write_bytes(data)
                    print(f"Saved {destination}", flush=True)
                    return brightness
                except Exception as exc:
                    last_error = exc
                    print(f"Orientation command {candidate}: {exc}", flush=True)
                    # Preserve the attempted original image separately for diagnosis.
                    if data is not None:
                        failed = DIAGNOSTICS / "failed" / display.folder / f"{orientation}-{appearance}-{attempt}-{candidate}.png"
                        failed.parent.mkdir(parents=True, exist_ok=True)
                        failed.write_bytes(data)
        except Exception as exc:
            last_error = exc
        print(f"{destination} attempt {attempt}/{CAPTURE_ATTEMPTS} failed: {last_error}", flush=True)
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


def verify_paths(platform: str, displays: list[Display]) -> None:
    # Each PNG is already validated before it is written.
    expected = {
        screenshot_path(platform, display, orientation, appearance)
        for display in displays
        for orientation in ORIENTATIONS
        for appearance in ("light", "dark")
    }
    actual = set(OUTPUT.rglob("*.png"))
    if actual != expected:
        raise RuntimeError(f"Missing: {expected - actual}; unexpected: {actual - expected}")
    print(f"Verified all {len(expected)} screenshots", flush=True)


def create_driver(platform: str, serial: str, device: str, app_path: Path):
    from appium import webdriver
    from appium.options.common import AppiumOptions
    from appium.webdriver.client_config import AppiumClientConfig

    capabilities = {
        "platformName": "iOS" if platform == "ios" else "Android",
        "appium:automationName": "XCUITest" if platform == "ios" else "UiAutomator2",
        "appium:udid": serial,
        "appium:deviceName": device,
        "appium:app": str(app_path.resolve(strict=True)),
        "appium:newCommandTimeout": 300,
    }
    if platform == "ios":
        capabilities.update({
            "appium:bundleId": IOS_APP,
            "appium:processArguments": {"args": IOS_ARGUMENTS},
            "appium:simulatorStartupTimeout": 300000,
            "appium:wdaLaunchTimeout": 300000,
            "appium:wdaConnectionTimeout": 120000,
            "appium:screenshotQuality": 0,
            "appium:showXcodeLog": True,
        })
    else:
        capabilities.update({
            "appium:appPackage": ANDROID_APP,
            "appium:appActivity": ".MainActivity",
            "appium:language": "ja",
            "appium:locale": "JP",
            "appium:autoGrantPermissions": True,
            "appium:uiautomator2ServerInstallTimeout": 120000,
            "appium:uiautomator2ServerLaunchTimeout": 120000,
            "appium:adbExecTimeout": 60000,
        })
    options = AppiumOptions().load_capabilities(capabilities)
    config = AppiumClientConfig(remote_server_addr=SERVER_URL, timeout=600)
    return webdriver.Remote(options=options, client_config=config)


@contextlib.contextmanager
def appium_session(platform: str, serial: str, device: str, app_path: Path,
                   log_path: Path):
    from appium.webdriver.appium_service import AppiumService

    service = AppiumService()
    with log_path.open("w") as log:
        try:
            service.start(
                args=["--address", "127.0.0.1", "--port", "4723", "--log-no-colors", "--log-timestamp"],
                timeout_ms=120000, stdout=log, stderr=subprocess.STDOUT,
            )
            driver = create_driver(platform, serial, device, app_path)
            try:
                yield driver
            finally:
                try:
                    driver.quit()
                except Exception as exc:
                    print(f"Appium session cleanup failed: {exc}", flush=True)
        finally:
            service.stop(timeout=15)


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
        verify_paths(platform, displays)


if __name__ == "__main__":
    main()
