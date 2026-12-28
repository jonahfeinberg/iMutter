// Draws the app icon: the black shape sliding out of the right side, with sound bars in it.
// Run: swift logo/make-logo.swift logo/iMutter.icon/Assets/art.png
import AppKit

let size = 1024
let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: size, height: size))

let right = 1024.0, left = 176.0, top = 772.0, bottom = 252.0, flare = 92.0, round = 210.0, k = 0.36
func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
let shape = CGMutablePath()
shape.move(to: at(right, top + flare))
shape.addCurve(to: at(right - flare, top), control1: at(right, top + flare * k), control2: at(right - flare * k, top))
shape.addLine(to: at(left + round, top))
shape.addCurve(to: at(left, top - round), control1: at(left + round * k, top), control2: at(left, top - round * k))
shape.addLine(to: at(left, bottom + round))
shape.addCurve(to: at(left + round, bottom), control1: at(left, bottom + round * k), control2: at(left + round * k, bottom))
shape.addLine(to: at(right - flare, bottom))
shape.addCurve(to: at(right, bottom - flare), control1: at(right - flare * k, bottom), control2: at(right, bottom - flare * k))
shape.closeSubpath()
c.setFillColor(.black); c.addPath(shape); c.fillPath()

c.setFillColor(.white)
for (i, height) in [128.0, 304, 220, 100].enumerated() {
    let wide = 54.0, x = 600 + (Double(i) - 1.5) * 112
    c.addPath(CGPath(roundedRect: CGRect(x: x - wide / 2, y: 512 - height / 2, width: wide, height: height), cornerWidth: wide / 2, cornerHeight: wide / 2, transform: nil)); c.fillPath()
}
try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
