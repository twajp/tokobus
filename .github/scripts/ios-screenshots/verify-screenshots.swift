import AppKit
import Foundation

let slug = CommandLine.arguments[1]
let folders = slug == "iphone-duo" ? ["iphone-duo/outer", "iphone-duo/inner"] : [slug]
var count = 0
for folder in folders {
    var portraitSize: [Int]?
    for orientation in ["portrait", "landscape"] {
        var lightMean: CGFloat?
        for appearance in ["light", "dark"] {
            let path = "screenshots/\(orientation)/\(folder)/\(orientation)-\(appearance).png"
            guard let data = FileManager.default.contents(atPath: path),
                  let image = NSBitmapImageRep(data: data) else {
                fatalError("Missing or unreadable screenshot: " + path)
            }
            let w = image.pixelsWide, h = image.pixelsHigh
            guard orientation == "portrait" ? w < h : w > h else {
                fatalError("Incorrect screenshot orientation: \(path) (\(w)x\(h))")
            }
            let size = [w, h].sorted()
            if let previous = portraitSize {
                guard size == previous else { fatalError("Inconsistent screenshot dimensions: " + path) }
            } else { portraitSize = size }
            if folder == "iphone-duo/outer" {
                guard size == [1398, 2034] else { fatalError("Incorrect outer display: " + path) }
            } else if folder == "iphone-duo/inner" {
                guard size == [2007, 2853] else { fatalError("Incorrect inner display: " + path) }
            }
            var maxBrightness: CGFloat = 0, sum: CGFloat = 0
            var samples = 0
            for y in stride(from: 0, to: h, by: max(h / 80, 1)) {
                for x in stride(from: 0, to: w, by: max(w / 80, 1)) {
                    if let color = image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) {
                        maxBrightness = max(maxBrightness, max(color.redComponent, max(color.greenComponent, color.blueComponent)))
                        sum += (color.redComponent + color.greenComponent + color.blueComponent) / 3
                        samples += 1
                    }
                }
            }
            guard samples > 0, maxBrightness > 0.08 else { fatalError("Inactive display: " + path) }
            let mean = sum / CGFloat(samples)
            if appearance == "light" { lightMean = mean }
            else {
                guard let lightMean, lightMean > mean + 0.1 else { fatalError("Appearance did not change: " + path) }
            }
            count += 1
            print("\(path): \(w)x\(h), mean brightness \(mean)")
        }
    }
}
guard count == folders.count * 4 else { fatalError("Missing images: \(count)") }
