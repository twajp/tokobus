"""Capture and validate simulator screenshots through an Appium session."""

import contextlib
import io
import json
import os
import re
import subprocess
import tempfile
import time
import traceback
import urllib.request
from dataclasses import dataclass
from pathlib import Path

from PIL import Image

SERVER_URL = "http://127.0.0.1:4723"
OUTPUT = Path("screenshots")
DIAGNOSTICS = Path("diagnostics")
IOS_APP = "jp.twa.TokoBus"
ANDROID_APP = "jp.twa.tokobus"
IOS_ARGUMENTS = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
IOS_SIZES = {
    "iphone-18-pro": (1206, 2622),
    "iphone-18-pro-max": (1320, 2868),
    "ipad-pro-13-inch-m5": (2064, 2752),
    "iphone-duo/outer": (1398, 2034),
    "iphone-duo/inner": (2007, 2853),
}
ORIENTATIONS = ("portrait", "landscape")


@dataclass(frozen=True)
class Display:
    folder: str
    size: tuple[int, int]
    hinge_angle: int | None = None
    android_natural_landscape: bool = False


@dataclass(frozen=True)
class Metrics:
    size: tuple[int, int]
    peak: float
    mean: float


def image_metrics(data: bytes) -> Metrics:
    with Image.open(io.BytesIO(data)) as image:
        if image.format != "PNG":
            raise ValueError("Screenshot is not a PNG")
        image.load()
        sample = image.convert("RGB").resize((80, 80), Image.Resampling.NEAREST)
        histogram = sample.histogram()
        peak = max(
            i for i in range(256)
            if histogram[i] or histogram[i + 256] or histogram[i + 512]
        ) / 255
        mean = sum((i % 256) * n for i, n in enumerate(histogram)) / (255 * 80 * 80 * 3)
        return Metrics(image.size, peak, mean)


def validate(data: bytes, display: Display, orientation: str, light: Metrics | None = None) -> Metrics:
    metrics = image_metrics(data)
    w, h = metrics.size
    print(f"{display.folder} {orientation}: {w}x{h}, peak={metrics.peak:.3f}, mean={metrics.mean:.3f}", flush=True)
    if tuple(sorted(metrics.size)) != display.size:
        raise ValueError(f"Expected display size {display.size}, got {metrics.size}")
    if (orientation == "portrait" and w >= h) or (orientation == "landscape" and w <= h):
        raise ValueError(f"Screenshot is not {orientation}")
    if metrics.peak <= 0.08:
        raise ValueError("Inactive/black display")
    if light is not None and light.mean <= metrics.mean + 0.1:
        raise ValueError("Dark appearance did not change sufficiently")
    return metrics


def adb(serial: str, *args: str) -> str:
    return subprocess.check_output(
        ["adb", "-s", serial, *args], text=True, stderr=subprocess.STDOUT, timeout=45
    ).strip()


def android_display(serial: str, slug: str) -> Display:
    result = adb(serial, "shell", "wm", "size")
    print(result, flush=True)
    physical = re.search(r"Physical size: (\d+)x(\d+)", result)
    override = re.search(r"Override size: (\d+)x(\d+)", result)
    if physical is None:
        raise ValueError(f"Unable to read Android display resolution: {result}")
    # Physical dimensions identify the natural orientation; an override, if
    # present, determines the effective resolution for screenshot validation.
    width, height = map(int, physical.groups())
    size = tuple(sorted(map(int, (override or physical).groups())))
    return Display(slug, size, android_natural_landscape=width > height)


def displays_for(platform: str, slug: str, serial: str) -> list[Display]:
    if platform == "android":
        return [android_display(serial, slug)]
    if slug == "iphone-duo":
        return [
            Display(f"{slug}/outer", IOS_SIZES[f"{slug}/outer"], 0),
            Display(f"{slug}/inner", IOS_SIZES[f"{slug}/inner"], 180),
        ]
    return [Display(slug, IOS_SIZES[slug])]


def display_id(entries: list[dict], expected: tuple[int, int]) -> int:
    """Select by native pixel dimensions, never by a hard-coded display ID."""
    matches = []
    for entry in entries:
        metrics = entry.get("metrics") or {}
        if (metrics.get("widthPixels") is not None and metrics.get("heightPixels") is not None
                and tuple(sorted((metrics["widthPixels"], metrics["heightPixels"]))) == expected):
            matches.append(entry["id"])
    if len(matches) != 1:
        raise ValueError(f"Expected exactly one {expected} display, found {matches}: {entries}")
    return matches[0]


def prepare_duo(driver, display: Display) -> int:
    driver.execute_script("mobile: setSimulatedHingeAngle", {"angle": display.hinge_angle})
    deadline = time.monotonic() + 45
    while time.monotonic() < deadline:
        try:
            angle = driver.execute_script("mobile: getSimulatedHingeAngle")
            if abs(float(angle) - display.hinge_angle) <= 3:
                break
        except Exception as exc:
            print(f"Waiting for hinge reading: {exc}", flush=True)
        time.sleep(2)
    else:
        raise RuntimeError(f"Hinge did not reach {display.hinge_angle} degrees")
    # Display IDs are session/runtime-specific. Re-query after a fold transition.
    time.sleep(8)
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        entries = driver.execute_script("mobile: listDisplays")
        print(f"Appium displays: {json.dumps(entries)}", flush=True)
        try:
            target = display_id(entries, display.size)
        except ValueError as exc:
            print(exc, flush=True)
            time.sleep(3)
            continue
        driver.update_settings({"currentDisplayId": target})
        print(f"Selected {display.folder} (display {target})", flush=True)
        return target  # TODO(appium-duo-resolution): Return ID only for the workaround.
    raise RuntimeError(f"Could not identify {display.folder}")


def override_ios_status_bar(serial: str) -> None:
    # Apply this after Appium has launched the app. bootstatus alone does not
    # ensure SpringBoard is ready to handle status_bar on all simulators.
    # A cosmetic override must not prevent otherwise valid screenshots.
    try:
        subprocess.run(
            ["xcrun", "simctl", "status_bar", serial, "override",
             "--time", "9:41", "--dataNetwork", "wifi", "--wifiMode", "active",
             "--wifiBars", "3", "--cellularMode", "active", "--cellularBars", "4",
             "--batteryState", "discharging", "--batteryLevel", "100"],
            check=True, timeout=90,
        )
    except (subprocess.SubprocessError, OSError) as exc:
        print(f"::warning::iOS status bar override failed; continuing with the default status bar: {exc}", flush=True)
    else:
        print("iOS status bar override completed", flush=True)


def set_theme(driver, platform: str, serial: str, appearance: str) -> None:
    if platform == "ios":
        driver.execute_script("mobile: setAppearance", {"style": appearance})
    else:
        # UiAutomator2 does not expose a dedicated theme command. Use local ADB,
        # not Appium's insecure remote-shell extension.
        adb(serial, "shell", "cmd", "uimode", "night", "yes" if appearance == "dark" else "no")


def relaunch(driver, platform: str) -> None:
    app_id = IOS_APP if platform == "ios" else ANDROID_APP
    driver.terminate_app(app_id)
    if platform == "ios":
        driver.execute_script("mobile: launchApp", {
            "bundleId": app_id, "arguments": IOS_ARGUMENTS, "asAppUnderTest": True,
        })
    else:
        driver.activate_app(app_id)
    time.sleep(8)
    if int(driver.query_app_state(app_id)) != 4:
        raise RuntimeError(f"{app_id} is not in the foreground")


def orientation_candidates(display: Display, target: str) -> tuple[str, ...]:
    requested = target.upper()
    opposite = "LANDSCAPE" if requested == "PORTRAIT" else "PORTRAIT"
    if display.android_natural_landscape:
        # UiAutomator2's rotation is relative to the natural orientation.
        # On landscape-native devices (e.g. Pixel Tablet), try the opposite
        # command first. Validation always checks the actual PNG orientation.
        return (opposite, requested)
    if display.hinge_angle is None:
        return (requested,)
    # As in the native implementation, Duo's inner panel may report an
    # orientation quarter-turned relative to its physical screenshot.
    return (opposite, requested) if display.hinge_angle == 180 else (requested, opposite)


def preserve_duo_native_resolution(data: bytes, serial: str, display: Display,
                                   selected_display: int) -> bytes:
    # TODO(appium-duo-resolution): Temporary workaround for XCUITest driver
    # 13.17.6 / WebDriverAgent returning 2006x2852 instead of 2007x2853 pixels
    # on the Duo inner display. App Store Connect requires the native size.
    # Remove only after the updated driver returns 2007x2853 (portrait) and
    # 2853x2007 (landscape) in all four light/dark cases without simctl.
    #
    # Removal checklist (search for "appium-duo-resolution"):
    # - Delete this helper and its marked call in capture_variant().
    # - Remove the selected_display parameter/plumbing from capture_variant()
    #   and capture_all(); prepare_duo() need not return the display ID anymore.
    # - Remove the tempfile import and test_duo_inner_native_resolution_fallback.
    # Keep prepare_duo()'s display selection and validate()'s exact-size checks.
    #
    # Only the observed one-pixel rounding case is eligible for native capture.
    # Do not resize or pad the image, or relax the strict resolution validation.
    if display.folder != "iphone-duo/inner":
        return data
    with Image.open(io.BytesIO(data)) as image:
        rounded = image.format == "PNG" and tuple(sorted(image.size)) == tuple(
            dimension - 1 for dimension in display.size
        )
    if not rounded:
        return data
    print(f"Appium returned a rounded inner display image; capturing display {selected_display} with simctl", flush=True)
    with tempfile.TemporaryDirectory(prefix="duo-screenshot-") as directory:
        path = Path(directory) / "screenshot.png"
        subprocess.run(
            ["xcrun", "simctl", "io", serial, "screenshot", "--type=png",
             f"--display={selected_display}", str(path)],
            check=True, timeout=75,
        )
        return path.read_bytes()


def capture_variant(driver, platform: str, serial: str, display: Display,
                    orientation: str, appearance: str, light: Metrics | None = None,
                    *, selected_display: int | None = None) -> Metrics:
    destination = OUTPUT / platform / display.folder / f"{orientation}-{appearance}.png"
    destination.parent.mkdir(parents=True, exist_ok=True)
    last_error = None
    for attempt in range(1, 4):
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
                    print(f"Pose {candidate}: {exc}", flush=True)
                    # Preserve the attempted original image separately for diagnosis.
                    if data is not None:
                        failed = DIAGNOSTICS / "failed" / display.folder / f"{orientation}-{appearance}-{attempt}-{candidate}.png"
                        failed.parent.mkdir(parents=True, exist_ok=True)
                        failed.write_bytes(data)
            raise RuntimeError(f"No valid {orientation} image: {last_error}")
        except Exception as exc:
            last_error = exc
            print(f"{destination} attempt {attempt}/3 failed: {exc}", flush=True)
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
            base = OUTPUT / platform / display.folder
            light = base / f"{orientation}-light.png"
            dark = base / f"{orientation}-dark.png"
            expected_paths.update((light, dark))
            metrics = validate(light.read_bytes(), display, orientation)
            validate(dark.read_bytes(), display, orientation, metrics)
    if set(OUTPUT.rglob("*.png")) != expected_paths:
        raise RuntimeError("Unexpected screenshot paths or file count")
    print(f"Verified all {len(expected_paths)} screenshots", flush=True)


@contextlib.contextmanager
def appium_server():
    with (DIAGNOSTICS / "appium.log").open("w") as log:
        server = subprocess.Popen(
            ["appium", "--address", "127.0.0.1", "--port", "4723", "--log-no-colors", "--log-timestamp"],
            stdout=log, stderr=subprocess.STDOUT,
        )
        try:
            for _ in range(60):
                if server.poll() is not None:
                    raise RuntimeError(f"Appium exited: {server.returncode}")
                try:
                    with urllib.request.urlopen(f"{SERVER_URL}/status", timeout=2) as response:
                        if json.load(response).get("value", {}).get("ready"):
                            break
                except (OSError, ValueError):
                    pass
                time.sleep(2)
            else:
                raise RuntimeError("Appium did not become ready")
            yield
        finally:
            server.terminate()
            try:
                server.wait(timeout=15)
            except subprocess.TimeoutExpired:
                server.kill()
                server.wait()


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
    with appium_server():
        driver = create_driver(platform, serial, os.environ["DEVICE_NAME"], app_path)
        try:
            if platform == "ios":
                override_ios_status_bar(serial)
            capture_all(driver, platform, serial, displays)
            verify_all(platform, displays)
        finally:
            try:
                driver.quit()
            except Exception as exc:
                print(f"Appium session cleanup failed: {exc}", flush=True)


if __name__ == "__main__":
    main()
