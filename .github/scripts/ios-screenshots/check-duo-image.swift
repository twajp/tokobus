import AppKit
import Foundation

let path = CommandLine.arguments[1]
let orientation = CommandLine.arguments[2]
let display = CommandLine.arguments[3]
guard let data = FileManager.default.contents(atPath: path),
    let image = NSBitmapImageRep(data: data) else {
  print("Unreadable screenshot: " + path)
  exit(1)
}
let w = image.pixelsWide, h = image.pixelsHigh
let expected = display == "1" ? [1398, 2034] : [2007, 2853]
let correctSize = [w, h].sorted() == expected
let correctOrientation = orientation == "portrait" ? w < h : w > h
var maxBrightness: CGFloat = 0
for y in stride(from: 0, to: h, by: max(h / 32, 1)) {
  for x in stride(from: 0, to: w, by: max(w / 32, 1)) {
      if let color = image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) {
          maxBrightness = max(maxBrightness, max(color.redComponent, max(color.greenComponent, color.blueComponent)))
      }
  }
}
print("Display \(display): \(w)x\(h), requested \(orientation), brightness \(maxBrightness)")
exit(correctSize && correctOrientation && maxBrightness > 0.08 ? 0 : 1)
