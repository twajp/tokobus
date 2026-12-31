"""Device discovery and platform-specific screenshot controls."""

import io
import json
import re
import subprocess
import tempfile
import time
from dataclasses import dataclass
from pathlib import Path

from PIL import Image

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


@dataclass(frozen=True)
class Display:
    folder: str
    size: tuple[int, int]
    hinge_angle: int | None = None
    android_natural_landscape: bool = False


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
    # Duo's inner panel may report an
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
    # - Delete this helper and its marked import/call in capture.py.
    # - Remove the selected_display parameter/plumbing from capture_variant()
    #   and capture_all() in capture.py; prepare_duo() need not return the ID.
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
