import Foundation
import UIKit
import XCUIAutomation
import XCTest

// Only the native pose controls belong in the XCTest process. The host
// captures the active display with simctl, because XCUIScreen.screens can
// enumerate inactive Duo displays whose screenshot() terminates the test.
final class ScreenshotUITests: XCTestCase {
    @MainActor
    func testCapture() throws {
        continueAfterFailure = false
        executionTimeAllowance = 1500
        let device = XCUIDevice.shared
        let app = XCUIApplication(bundleIdentifier: "jp.twa.TokoBus")
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launch()

        let control = try FileManager.default.url(
            for: .documentDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        ).appendingPathComponent("capture-control", isDirectory: true)
        if FileManager.default.fileExists(atPath: control.path) {
            try FileManager.default.removeItem(at: control)
        }
        try FileManager.default.createDirectory(at: control, withIntermediateDirectories: true)
        try Data().write(to: control.appendingPathComponent("ready"), options: .atomic)

        var sequence = 1
        let deadline = Date().addingTimeInterval(1380)
        while Date() < deadline {
            let request = control.appendingPathComponent("request-\(sequence)")
            guard FileManager.default.fileExists(atPath: request.path) else {
                Thread.sleep(forTimeInterval: 0.5)
                continue
            }
            let command = try String(contentsOf: request, encoding: .utf8)
                .split(whereSeparator: \.isWhitespace)
            guard let operation = command.first else {
                XCTFail("Empty pose request")
                return
            }
            switch operation {
            case "hinge":
                guard command.count == 2, command[1] == "0" || command[1] == "180" else {
                    XCTFail("Invalid hinge request: \(command)")
                    return
                }
                let hinge = try XCTUnwrap(device.hinge, "XCUIAutomation did not expose a Duo hinge")
                hinge.angle = command[1] == "0" ? 0 : .pi
                print("Requested hinge angle \(command[1])")
            case "orientation":
                guard command.count == 2 else {
                    XCTFail("Invalid orientation request")
                    return
                }
                let orientation: UIDeviceOrientation
                switch command[1] {
                case "portrait": orientation = .portrait
                case "landscape-left": orientation = .landscapeLeft
                case "landscape-right": orientation = .landscapeRight
                case "pud": orientation = .portraitUpsideDown
                default:
                    XCTFail("Invalid orientation request: \(command)")
                    return
                }
                device.orientation = orientation
                print("Requested orientation \(command[1])")
            case "launch":
                app.launch()
                XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
            case "finish":
                try Data().write(to: control.appendingPathComponent("ack-\(sequence)"), options: .atomic)
                return
            default:
                XCTFail("Unknown pose request: \(command)")
                return
            }
            try Data().write(to: control.appendingPathComponent("ack-\(sequence)"), options: .atomic)
            sequence += 1
        }
        XCTFail("Timed out waiting for host capture commands")
    }
}
