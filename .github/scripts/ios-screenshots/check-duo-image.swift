import AppKit
import Foundation

let path = CommandLine.arguments[1]
let orientation = CommandLine.arguments[2]
let display = CommandLine.arguments[3]

func inspect(_ path: String) -> (width: Int, height: Int, maximum: CGFloat, mean: CGFloat)? {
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
    return (w, h, peak, sum / CGFloat(count))
}

guard let image = inspect(path) else {
    print("Unreadable screenshot: \(path)")
    exit(1)
}
let expected = display == "1" ? [1398, 2034] : [2007, 2853]
let correctSize = [image.width, image.height].sorted() == expected
let correctOrientation = orientation == "portrait" ? image.width < image.height : image.width > image.height
print("Display \(display): \(image.width)x\(image.height), requested \(orientation), peak \(image.maximum), mean \(image.mean)")
guard correctSize, correctOrientation, image.maximum > 0.08 else { exit(1) }

if CommandLine.arguments.count == 5 {
    guard let light = inspect(CommandLine.arguments[4]), light.mean > image.mean + 0.1 else {
        print("Dark screenshot has not changed from the light screenshot")
        exit(1)
    }
}
