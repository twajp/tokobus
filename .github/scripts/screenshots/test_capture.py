import io
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

from PIL import Image

import capture
import devices
from capture import validate


def png(size, color):
    stream = io.BytesIO()
    Image.new("RGB", size, color).save(stream, format="PNG")
    return stream.getvalue()


class FakeDriver:
    """Mock Appium's client API; not a substitute for a simulator run."""

    def __init__(self, displays):
        self.panel = displays[0]
        self.orientation = "PORTRAIT"
        self.appearance = "light"
        self.angle = 0
        self.ids = {100 + i * 17: display for i, display in enumerate(displays)}
        self.calls = []

    def execute_script(self, command, arguments=None):
        self.calls.append(command)
        if command == "mobile: setSimulatedHingeAngle":
            self.angle = arguments["angle"]
        elif command == "mobile: getSimulatedHingeAngle":
            return self.angle
        elif command == "mobile: listDisplays":
            return [
                {"id": key, "metrics": {"widthPixels": value.size[0], "heightPixels": value.size[1]}}
                for key, value in self.ids.items()
            ]
        elif command == "mobile: setAppearance":
            self.appearance = arguments["style"]

    def update_settings(self, settings):
        self.panel = self.ids[settings["currentDisplayId"]]
        assert self.panel.hinge_angle == self.angle

    def terminate_app(self, app_id):
        pass

    def activate_app(self, app_id):
        pass

    def query_app_state(self, app_id):
        return 4

    def get_screenshot_as_png(self):
        w, h = self.panel.size
        portrait = self.orientation == "PORTRAIT"
        # Reproduce the rotation behavior observed on Duo inner and Pixel Tablet.
        if self.panel.hinge_angle == 180 or self.panel.folder == "pixel-tablet":
            portrait = not portrait
        return png((w, h) if portrait else (h, w), "white" if self.appearance == "light" else "#222222")


class CaptureTests(unittest.TestCase):
    def test_appium_session_quits_on_capture_failure(self):
        service, driver = Mock(), Mock()
        module = Mock(AppiumService=Mock(return_value=service))
        args = ("ios", "simulator-uuid", "iPhone Duo", Path("Runner.app"))
        with tempfile.TemporaryDirectory() as directory:
            log_path = Path(directory) / "appium.log"
            with patch.dict(sys.modules, {"appium.webdriver.appium_service": module}):
                with patch.object(capture, "create_driver", return_value=driver) as create:
                    with self.assertRaisesRegex(RuntimeError, "capture failed"):
                        with capture.appium_session(*args, log_path) as session:
                            self.assertIs(session, driver)
                            raise RuntimeError("capture failed")
                    service.start.assert_called_once()
                    self.assertEqual(
                        service.start.call_args.kwargs["args"][:4],
                        ["--address", "127.0.0.1", "--port", "4723"],
                    )
                    create.assert_called_once_with(*args)
                    driver.quit.assert_called_once()
                    service.stop.assert_called_once_with(timeout=15)

    def test_validation(self):
        display = devices.Display("test", (40, 80))
        light = validate(png((40, 80), "white"), display, "portrait")
        self.assertEqual(light, 1.0)
        self.assertAlmostEqual(validate(png((40, 80), "#222222"), display, "portrait", light), 34 / 255)
        for bad, theme in [
            (png((40, 80), "black"), None),
            (png((80, 40), "white"), None),
            (png((20, 40), "white"), None),
            (png((40, 80), "white"), light),
        ]:
            with self.assertRaises(ValueError):
                validate(bad, display, "portrait", theme)

    def test_display_selection_requires_correct_dimensions(self):
        entries = [
            {"id": 42, "metrics": {"widthPixels": 2853, "heightPixels": 2007}},
            {"id": 99, "metrics": {"widthPixels": 1398, "heightPixels": 2034}},
        ]
        self.assertEqual(devices.display_id(entries, (1398, 2034)), 99)
        self.assertEqual(devices.display_id(entries, (2007, 2853)), 42)
        with self.assertRaises(ValueError):
            devices.display_id(entries, (1206, 2622))

    def test_ios_status_bar_override(self):
        with patch.object(devices.subprocess, "run") as command:
            devices.override_ios_status_bar("simulator-uuid")
            command.assert_called_once_with(
                ["xcrun", "simctl", "status_bar", "simulator-uuid", "override",
                 "--time", "9:41", "--dataNetwork", "wifi", "--wifiMode", "active",
                 "--wifiBars", "3", "--cellularMode", "active", "--cellularBars", "4",
                 "--batteryState", "discharging", "--batteryLevel", "100"],
                check=True, timeout=90,
            )

    def test_ios_status_bar_override_failure_is_nonfatal(self):
        for error in (
            devices.subprocess.TimeoutExpired("simctl", 90),
            devices.subprocess.CalledProcessError(1, "simctl"),
            OSError("simctl unavailable"),
        ):
            with self.subTest(error=error), patch.object(devices.subprocess, "run", side_effect=error), patch("builtins.print") as log:
                devices.override_ios_status_bar("simulator-uuid")
                self.assertIn("::warning::iOS status bar override failed", log.call_args.args[0])

    def test_android_natural_orientation(self):
        with patch.object(devices, "adb", return_value="Physical size: 1080x2400") as adb:
            phone = devices.android_display("emulator-5554", "pixel-8")
            adb.assert_called_once_with("emulator-5554", "shell", "wm", "size")
        self.assertEqual(phone.size, (1080, 2400))
        self.assertEqual(devices.orientation_candidates(phone, "portrait"), ("PORTRAIT",))
        self.assertEqual(devices.orientation_candidates(phone, "landscape"), ("LANDSCAPE",))

        with patch.object(devices, "adb", return_value="Physical size: 2560x1600\nOverride size: 1200x1920"):
            tablet = devices.android_display("emulator-5554", "tablet")
        self.assertEqual(tablet.size, (1200, 1920))
        self.assertEqual(devices.orientation_candidates(tablet, "portrait"), ("LANDSCAPE", "PORTRAIT"))
        self.assertEqual(devices.orientation_candidates(tablet, "landscape"), ("PORTRAIT", "LANDSCAPE"))

        with patch.object(devices, "adb", return_value="Override size: 1200x1920"):
            with self.assertRaises(ValueError):
                devices.android_display("emulator-5554", "tablet")

    # TODO(appium-duo-resolution): Remove this test when the workaround is deleted.
    def test_duo_inner_native_resolution_fallback(self):
        display = devices.Display("iphone-duo/inner", (2007, 2853), 180)
        for orientation, rounded_size, native_size in [
            ("portrait", (2006, 2852), (2007, 2853)),
            ("landscape", (2852, 2006), (2853, 2007)),
        ]:
            rounded = png(rounded_size, "white")
            native = png(native_size, "white")

            def simctl(command, **kwargs):
                self.assertEqual(command[:-1], [
                    "xcrun", "simctl", "io", "simulator-uuid", "screenshot",
                    "--type=png", "--display=117",
                ])
                self.assertTrue(kwargs["check"])
                Path(command[-1]).write_bytes(native)

            with patch.object(devices.subprocess, "run", side_effect=simctl) as command:
                result = devices.preserve_duo_native_resolution(rounded, "simulator-uuid", display, 117)
                command.assert_called_once()
                self.assertEqual(result, native)
                validate(result, display, orientation)

            # Native Appium images and other incorrect sizes do not trigger a
            # fallback; the strict validator still rejects a wrong display.
            invalid = png((1398, 2034), "white")
            with patch.object(devices.subprocess, "run") as command:
                self.assertEqual(devices.preserve_duo_native_resolution(native, "simulator-uuid", display, 117), native)
                self.assertEqual(devices.preserve_duo_native_resolution(invalid, "simulator-uuid", display, 117), invalid)
                command.assert_not_called()
                with self.assertRaises(ValueError):
                    validate(invalid, display, orientation)

    def test_verify_paths_rejects_incomplete_output(self):
        display = devices.Display("phone", (40, 80))
        with tempfile.TemporaryDirectory() as directory, patch.object(capture, "OUTPUT", Path(directory)):
            with self.assertRaisesRegex(RuntimeError, "Missing:"):
                capture.verify_paths("android", [display])

    def test_all_28_paths(self):
        cases = [
            ("ios", "iphone-18-pro"), ("ios", "iphone-18-pro-max"),
            ("ios", "ipad-pro-13-inch-m5"), ("ios", "iphone-duo"),
            ("android", "pixel-8"), ("android", "pixel-tablet"),
        ]
        count = 0
        with tempfile.TemporaryDirectory() as temp, patch.object(capture.time, "sleep"):
            for platform, slug in cases:
                root = Path(temp) / slug
                output = root / "screenshots"
                diagnostics = root / "diagnostics"
                wm_size = "Physical size: 2560x1600" if slug == "pixel-tablet" else "Physical size: 1080x2400"
                with patch.object(capture, "OUTPUT", output), patch.object(capture, "DIAGNOSTICS", diagnostics):
                    with patch.object(devices, "adb", return_value=wm_size):
                        displays = devices.displays_for(platform, slug, "emulator-5554")
                    driver = FakeDriver(displays)

                    def adb_theme(serial, *args):
                        self.assertEqual(args[:4], ("shell", "cmd", "uimode", "night"))
                        driver.appearance = "dark" if args[-1] == "yes" else "light"
                        return ""

                    with patch.object(devices, "adb", side_effect=adb_theme):
                        capture.capture_all(driver, platform, "emulator-5554", displays)
                        capture.verify_paths(platform, displays)
                    got = {file.relative_to(output).as_posix() for file in output.rglob("*.png")}
                    expected = {
                        f"{platform}/{display.folder}/{orientation}-{appearance}.png"
                        for display in displays
                        for orientation in capture.ORIENTATIONS
                        for appearance in ("light", "dark")
                    }
                    self.assertEqual(got, expected)
                    self.assertFalse(list(diagnostics.rglob("*.png")), "Unexpected failed capture")
                    self.assertEqual("mobile: setSimulatedHingeAngle" in driver.calls, slug == "iphone-duo")
                    count += len(got)
        self.assertEqual(count, 28)


if __name__ == "__main__":
    unittest.main()
