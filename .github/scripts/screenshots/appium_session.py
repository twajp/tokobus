"""Start the local Appium server and manage one driver session."""

import contextlib
import json
import subprocess
import time
import urllib.request
from pathlib import Path

from devices import ANDROID_APP, IOS_APP, IOS_ARGUMENTS

SERVER_URL = "http://127.0.0.1:4723"


@contextlib.contextmanager
def appium_server(log_path: Path):
    with log_path.open("w") as log:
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


@contextlib.contextmanager
def appium_session(platform: str, serial: str, device: str, app_path: Path,
                   log_path: Path):
    with appium_server(log_path):
        driver = create_driver(platform, serial, device, app_path)
        try:
            yield driver
        finally:
            try:
                driver.quit()
            except Exception as exc:
                print(f"Appium session cleanup failed: {exc}", flush=True)
