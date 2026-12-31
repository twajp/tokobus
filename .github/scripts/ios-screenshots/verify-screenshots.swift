import AppKit
import Foundation

// Physical display sizes, independent of orientation.
let displaySizes: [String: [Int]] = [
    "iphone-18-pro": [1206, 2622],
    "iphone-18-pro-max": [1320, 2868],
    "ipad-pro-13-inch-m5": [2064, 2752],
    "iphone-duo/outer": [1398, 2034],
    "iphone-duo/inner": [2007, 2853]
]

struct ImageMetrics {
    let width: Int
    let height: Int
    let maximum: CGFloat
    let mean: CGFloat

    init?(_ path: String) {
        guard let data = FileManager.default.contents(atPath: path),
              let image = NSBitmapImageRep(data: data) else { return nil }
        let w = image.pixelsWide, h = image.pixelsHigh
        var peak: CGFloat = 0, sum: CGFloat = 0
        var count = 0
        for y in stride(from: 0, to: h, by: max(h / 80, 1)) {
            for x in stride(from: 0, to: w, by: max(w / 80, 1)) {
                if let color = image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) {
                    peak = max(peak, max(color.redComponent, max(color.greenComponent, color.blueComponent)))
                    sum += (color.redComponent + color.greenComponent + color.blueComponent) / 3
                    count += 1
                }
            }
        }
        guard count > 0 else { return nil }
        width = w
        height = h
        maximum = peak
        mean = sum / CGFloat(count)
    }
}

// Used both during capture (for retries) and for final device verification.
func check(_ path: String, folder: String, orientation: String, lightPath: String? = nil) -> Bool {
    guard let expected = displaySizes[folder],
          ["portrait", "landscape"].contains(orientation) else {
        print("Unknown display or orientation: \(folder) \(orientation)")
        return false
    }
    guard let image = ImageMetrics(path) else {
        print("Missing or unreadable screenshot: \(path)")
        return false
    }
    let size = [image.width, image.height]
    print("\(path): \(image.width)x\(image.height), peak \(image.maximum), mean brightness \(image.mean)")
    guard size.sorted() == expected else {
        print("Incorrect display size: \(folder)")
        return false
    }
    guard orientation == "portrait" ? image.width < image.height : image.width > image.height else {
        print("Incorrect screenshot orientation: \(orientation)")
        return false
    }
    guard image.maximum > 0.08 else {
        print("Inactive display: \(folder)")
        return false
    }
    if let lightPath {
        guard let light = ImageMetrics(lightPath), light.mean > image.mean + 0.1 else {
            print("Dark screenshot did not change from the light screenshot")
            return false
        }
    }
    return true
}

func verify(_ slug: String) -> Bool {
    let folders = slug == "iphone-duo" ? ["iphone-duo/outer", "iphone-duo/inner"] : [slug]
    var valid = true
    for folder in folders {
        for orientation in ["portrait", "landscape"] {
            let base = "screenshots/\(folder)/\(orientation)"
            let light = "\(base)-light.png"
            let dark = "\(base)-dark.png"
            if !check(light, folder: folder, orientation: orientation) { valid = false }
            if !check(dark, folder: folder, orientation: orientation, lightPath: light) { valid = false }
        }
    }
    return valid
}

let args = Array(CommandLine.arguments.dropFirst())
switch args.first ?? "" {
case "check" where args.count == 4 || args.count == 5:
    exit(check(args[1], folder: args[2], orientation: args[3], lightPath: args.count == 5 ? args[4] : nil) ? 0 : 1)
case "verify" where args.count == 2:
    exit(verify(args[1]) ? 0 : 1)
default:
    print("Usage: screenshot-validator check <path> <display> <orientation> [light-path] | verify <device>")
    exit(2)
}
