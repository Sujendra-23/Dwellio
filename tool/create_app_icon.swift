// Dwellio's geometric floor-plan mark. No retailer artwork is used.
import AppKit
import Foundation
let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
func icon(_ size: Int, at url: URL) throws {
  let canvas = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size*4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(cgContext: canvas, flipped: false)
  NSColor(red: 104/255, green: 85/255, blue: 133/255, alpha: 1).setFill()
  NSRect(x: 0, y: 0, width: size, height: size).fill()
  let transform = NSAffineTransform(); transform.scale(by: CGFloat(size)/1024); transform.concat()
  NSColor(red: 250/255, green: 248/255, blue: 245/255, alpha: 1).setStroke()
  let walls = NSBezierPath(); walls.lineWidth = 64; walls.lineJoinStyle = .round; walls.lineCapStyle = .square
  walls.move(to: NSPoint(x: 424,y: 280)); walls.line(to: NSPoint(x: 244,y: 280)); walls.line(to: NSPoint(x: 244,y: 744)); walls.line(to: NSPoint(x: 780,y: 744)); walls.line(to: NSPoint(x: 780,y: 280)); walls.line(to: NSPoint(x: 600,y: 280))
  walls.move(to: NSPoint(x: 510,y: 744)); walls.line(to: NSPoint(x: 510,y: 520)); walls.line(to: NSPoint(x: 780,y: 520))
  walls.move(to: NSPoint(x: 244,y: 490)); walls.line(to: NSPoint(x: 402,y: 490)); walls.stroke()
  NSColor(red: 222/255, green: 184/255, blue: 165/255, alpha: 1).setFill()
  NSBezierPath(roundedRect: NSRect(x: 332,y: 590,width: 90,height: 72),xRadius: 12,yRadius: 12).fill()
  NSGraphicsContext.restoreGraphicsState()
  try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
  let bitmap = NSBitmapImageRep(cgImage: canvas.makeImage()!)
  try bitmap.representation(using: .png, properties: [:])!.write(to: url)
}
let appIcon = root.appendingPathComponent("ios/Runner/Assets.xcassets/AppIcon.appiconset")
let contents = try JSONSerialization.jsonObject(with: Data(contentsOf: appIcon.appendingPathComponent("Contents.json"))) as! [String: Any]
for image in contents["images"] as! [[String: String]] {
  if let filename = image["filename"], let sizeText = image["size"], let scaleText = image["scale"], let points = Double(sizeText.components(separatedBy:"x")[0]), let scale = Double(scaleText.replacingOccurrences(of:"x",with:"")) {
    try icon(Int(points*scale),at:appIcon.appendingPathComponent(filename))
  }
}
for (density,size) in [("mdpi",48),("hdpi",72),("xhdpi",96),("xxhdpi",144),("xxxhdpi",192)] {
  try icon(size,at:root.appendingPathComponent("android/app/src/main/res/mipmap-\(density)/ic_launcher.png"))
}
try icon(1024,at:root.appendingPathComponent("assets/brand/dwellio-icon.png"))
print("Generated Dwellio app icons")
