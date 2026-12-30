import Foundation
import XCTest
import UIKit

final class ScreenshotUITests: XCTestCase {
    @MainActor
    func testCapture() throws {
        continueAfterFailure = false
        executionTimeAllowance = 1200
        let control = try FileManager.default.url(
            for: .documentDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        ).appendingPathComponent("capture-control", isDirectory: true)
        try FileManager.default.createDirectory(at: control, withIntermediateDirectories: true)
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 5)
        try Data().write(to: control.appendingPathComponent("ready-landscape"), options: .atomic)
        let ack = control.appendingPathComponent("ack-landscape")
        let deadline = Date().addingTimeInterval(600)
        while !FileManager.default.fileExists(atPath: ack.path), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: ack.path), "Landscape capture timed out")
    }
}
