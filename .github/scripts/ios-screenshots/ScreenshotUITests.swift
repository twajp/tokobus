import CoreGraphics
import Foundation
import ImageIO
import UIKit
import XCUIAutomation
import XCTest

// Experiment: use only the public XCUIAutomation APIs introduced or available
// in Xcode 27.3. Do not fall back to the private Duo HID helper.
final class ScreenshotUITests: XCTestCase {
    private enum Panel: String, CaseIterable {
        case outer, inner

        var angle: CGFloat { self == .outer ? 0 : .pi }
        var size: [Int] { self == .outer ? [1398, 2034] : [2007, 2853] }

        func candidates(for orientation: CaptureOrientation) -> [UIDeviceOrientation] {
            // The inner panel is rotated a quarter turn relative to the cover.
            // Try both physical and logical orientations; validate actual pixels.
            switch (self, orientation) {
            case (.outer, .portrait): return [.portrait, .landscapeLeft, .landscapeRight]
            case (.outer, .landscape): return [.landscapeLeft, .landscapeRight, .portrait]
            case (.inner, .portrait): return [.landscapeLeft, .landscapeRight, .portrait]
            case (.inner, .landscape): return [.portrait, .portraitUpsideDown, .landscapeLeft, .landscapeRight]
            }
        }
    }

    private enum CaptureOrientation: String, CaseIterable {
        case portrait, landscape

        func matches(width: Int, height: Int) -> Bool {
            self == .portrait ? width < height : width > height
        }
    }

    private struct ImageMetrics {
        let width: Int
        let height: Int
        let maximum: CGFloat
        let mean: CGFloat

        init?(_ data: Data) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
            width = image.width
            height = image.height

            // Downsample for a cheap black-screen and appearance check.
            let side = 32
            var pixels = [UInt8](repeating: 0, count: side * side * 4)
            let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
                guard let context = CGContext(
                    data: raw.baseAddress, width: side, height: side,
                    bitsPerComponent: 8, bytesPerRow: side * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) else { return false }
                context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(side), height: CGFloat(side)))
                return true
            }
            guard drawn else { return nil }
            var peak: CGFloat = 0
            var sum: CGFloat = 0
            for index in stride(from: 0, to: pixels.count, by: 4) {
                let r = CGFloat(pixels[index]) / 255
                let g = CGFloat(pixels[index + 1]) / 255
                let b = CGFloat(pixels[index + 2]) / 255
                peak = max(peak, max(r, max(g, b)))
                sum += (r + g + b) / 3
            }
            maximum = peak
            mean = sum / CGFloat(side * side)
        }
    }

    private struct Capture {
        let data: Data
        let metrics: ImageMetrics
    }

    @MainActor
    func testCapture() throws {
        // Keep collecting the other captures after a failed orientation.
        continueAfterFailure = true
        executionTimeAllowance = 1200

        let device = XCUIDevice.shared
        let app = XCUIApplication(bundleIdentifier: "jp.twa.TokoBus")
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        let originalAppearance = device.appearance
        defer { device.appearance = originalAppearance }
        device.appearance = .light
        app.launch()

        let hinge = try XCTUnwrap(device.hinge, "XCUIAutomation did not expose a Duo hinge")

        for panel in Panel.allCases {
            print("Requesting Duo \(panel.rawValue), hinge angle \(panel.angle)")
            device.appearance = .light
            hinge.angle = panel.angle
            Thread.sleep(forTimeInterval: 8)
            print("Reported hinge angle: \(hinge.angle)")
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
            Thread.sleep(forTimeInterval: 12)

            for orientation in CaptureOrientation.allCases {
                device.appearance = .light
                Thread.sleep(forTimeInterval: 4)
                guard let light = selectOrientation(panel, orientation) else {
                    XCTFail("No active \(panel.rawValue) \(orientation.rawValue) image after public rotation requests")
                    continue
                }
                try save(light, panel, orientation, "light")

                device.appearance = .dark
                Thread.sleep(forTimeInterval: 4)
                guard let dark = waitForCapture(panel, orientation, darkerThan: light.metrics.mean, timeout: 15) else {
                    XCTFail("Dark appearance did not reach \(panel.rawValue) \(orientation.rawValue)")
                    continue
                }
                try save(dark, panel, orientation, "dark")
            }
        }
    }

    @MainActor
    private func selectOrientation(_ panel: Panel, _ orientation: CaptureOrientation) -> Capture? {
        if let capture = waitForCapture(panel, orientation, timeout: 4) { return capture }
        for candidate in panel.candidates(for: orientation) {
            print("Requesting \(panel.rawValue) \(orientation.rawValue) with XCUIDevice orientation \(candidate.rawValue)")
            XCUIDevice.shared.orientation = candidate
            Thread.sleep(forTimeInterval: 5)
            if let capture = waitForCapture(panel, orientation, timeout: 8) { return capture }
        }
        return nil
    }

    @MainActor
    private func waitForCapture(
        _ panel: Panel,
        _ orientation: CaptureOrientation,
        darkerThan lightMean: CGFloat? = nil,
        timeout: TimeInterval
    ) -> Capture? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let screens = XCUIScreen.screens
            print("XCUIAutomation reports \(screens.count) active screen(s)")
            for (index, screen) in screens.enumerated() {
                let data = screen.screenshot().pngRepresentation
                guard let metrics = ImageMetrics(data) else { continue }
                print("Screen \(index): \(metrics.width)x\(metrics.height), peak \(metrics.maximum), mean \(metrics.mean)")
                guard [metrics.width, metrics.height].sorted() == panel.size,
                      orientation.matches(width: metrics.width, height: metrics.height),
                      metrics.maximum > 0.08 else { continue }
                if let lightMean, lightMean <= metrics.mean + 0.1 { continue }
                return Capture(data: data, metrics: metrics)
            }
            Thread.sleep(forTimeInterval: 2)
        } while Date() < deadline
        return nil
    }

    @MainActor
    private func save(
        _ capture: Capture,
        _ panel: Panel,
        _ orientation: CaptureOrientation,
        _ appearance: String
    ) throws {
        let name = "tokobus-shot-\(panel.rawValue)-\(orientation.rawValue)-\(appearance)"
        let directory = try FileManager.default.url(
            for: .documentDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        ).appendingPathComponent("screenshots/\(orientation.rawValue)/iphone-duo/\(panel.rawValue)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try capture.data.write(to: directory.appendingPathComponent("\(orientation.rawValue)-\(appearance).png"), options: .atomic)

        // Standard XCTest attachment; also keep a file for partial results when
        // test result collection itself fails.
        let attachment = XCTAttachment(data: capture.data, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        print("Saved \(name): \(capture.metrics.width)x\(capture.metrics.height)")
    }
}
