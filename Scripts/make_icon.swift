// Usage: swift Scripts/make_icon.swift <Assets.xcassets>  — draws Lumina's aperture-bloom icon.
import AppKit
let out = URL(fileURLWithPath: CommandLine.arguments[1])
let fm = FileManager.default
let set = out.appendingPathComponent("AppIcon.appiconset")
try fm.createDirectory(at: set, withIntermediateDirectories: true)
func color(_ hex: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255)/255, green: CGFloat(hex >> 8 & 255)/255, blue: CGFloat(hex & 255)/255, alpha: a)
}
func render(_ px: Int, mac: Bool, name: String) throws {
    let s = CGFloat(px), space = CGColorSpace(name: CGColorSpace.sRGB)!
    let info = mac ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)!
    var rect = CGRect(x: 0, y: 0, width: s, height: s)
    if mac { rect = rect.insetBy(dx: s*0.098, dy: s*0.098)
        c.addPath(CGPath(roundedRect: rect, cornerWidth: rect.width*0.225, cornerHeight: rect.width*0.225, transform: nil)); c.clip() }
    let bg = CGGradient(colorsSpace: space, colors: [color(0x3984FF), color(0x6957F5), color(0x2B1B73)] as CFArray, locations: [0, 0.5, 1])!
    c.drawLinearGradient(bg, start: CGPoint(x: rect.minX, y: rect.maxY), end: CGPoint(x: rect.maxX, y: rect.minY), options: [])
    let mid = CGPoint(x: s/2, y: s/2), w = rect.width
    let glow = CGGradient(colorsSpace: space, colors: [color(0xFFFFFF, 0.45), color(0xFFFFFF, 0)] as CFArray, locations: nil)!
    c.drawRadialGradient(glow, startCenter: mid, startRadius: 0, endCenter: mid, endRadius: w*0.48, options: [])
    for i in 0..<6 {
        c.saveGState(); c.translateBy(x: mid.x, y: mid.y); c.rotate(by: CGFloat(i) * .pi / 3)
        c.setFillColor(color(0xFFFFFF, 0.34))
        c.fillEllipse(in: CGRect(x: -w*0.105, y: w*0.045, width: w*0.21, height: w*0.33)); c.restoreGState()
    }
    c.setFillColor(color(0xFFFFFF))
    c.fillEllipse(in: CGRect(x: mid.x - w*0.085, y: mid.y - w*0.085, width: w*0.17, height: w*0.17))
    let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
    try rep.representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent(name))
}
var images: [[String: String]] = [["filename": "ios.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"]]
try render(1024, mac: false, name: "ios.png")
for pt in [16, 32, 128, 256, 512] { for scale in [1, 2] {
    let n = "mac\(pt)@\(scale)x.png"
    try render(pt*scale, mac: true, name: n)
    images.append(["filename": n, "idiom": "mac", "scale": "\(scale)x", "size": "\(pt)x\(pt)"])
}}
let info: [String: Any] = ["author": "xcode", "version": 1]
try JSONSerialization.data(withJSONObject: ["images": images, "info": info], options: .prettyPrinted).write(to: set.appendingPathComponent("Contents.json"))
let acc = out.appendingPathComponent("AccentColor.colorset")
try fm.createDirectory(at: acc, withIntermediateDirectories: true)
try #"{"colors":[{"idiom":"universal","color":{"color-space":"srgb","components":{"red":"0x69","green":"0x57","blue":"0xF5","alpha":"1.0"}}}],"info":{"author":"xcode","version":1}}"#.write(to: acc.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
try #"{"info":{"author":"xcode","version":1}}"#.write(to: out.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
