#!/usr/bin/env swift
// Draws the app icon at every size macOS wants and packs it into Resources/AppIcon.icns.
//   swift scripts/make-icon.swift
// Vector-drawn per size (not downscaled) so the 16 px version stays crisp.
import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments.first!).deletingLastPathComponent().deletingLastPathComponent()
let iconset = root.appendingPathComponent("build/AppIcon.iconset")
let output = root.appendingPathComponent("Resources/AppIcon.icns")

/// Draws the icon into a `pixels`×`pixels` bitmap. Coordinates below are on a 1024-point canvas.
func render(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let k = CGFloat(pixels) / 1024
    func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x * k, y: y * k) }

    // macOS icon shape: 824-pt rounded square centred on a 1024 canvas.
    let plate = NSBezierPath(roundedRect: NSRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k),
                             xRadius: 186 * k, yRadius: 186 * k)
    NSGradient(starting: NSColor(red: 0.20, green: 0.55, blue: 0.45, alpha: 1),
               ending: NSColor(red: 0.05, green: 0.25, blue: 0.21, alpha: 1))!
        .draw(in: plate, angle: -90)

    // Faint sleepers under the trunk, so it reads as track and not as an arrow.
    NSColor(white: 1, alpha: 0.18).setStroke()
    let sleepers = NSBezierPath()
    sleepers.lineWidth = 26 * k
    sleepers.lineCapStyle = .round
    for y: CGFloat in stride(from: 250, through: 430, by: 60) {
        sleepers.move(to: p(430, y))
        sleepers.line(to: p(594, y))
    }
    sleepers.stroke()

    // The rails: one trunk from the bottom, splitting into two.
    NSColor(red: 0.97, green: 0.95, blue: 0.90, alpha: 1).setStroke()
    let rails = NSBezierPath()
    rails.lineWidth = 70 * k
    rails.lineCapStyle = .round
    rails.lineJoinStyle = .round
    rails.move(to: p(512, 210))
    rails.line(to: p(512, 480))
    rails.move(to: p(512, 480))
    rails.curve(to: p(318, 812), controlPoint1: p(512, 640), controlPoint2: p(318, 650))
    rails.move(to: p(512, 480))
    rails.curve(to: p(706, 812), controlPoint1: p(512, 640), controlPoint2: p(706, 650))
    rails.stroke()

    // Amber signal lamp at the switch.
    let lamp = NSBezierPath(ovalIn: NSRect(x: (512 - 58) * k, y: (480 - 58) * k, width: 116 * k, height: 116 * k))
    NSColor(red: 0.05, green: 0.25, blue: 0.21, alpha: 1).setFill()
    lamp.fill()
    let glow = NSBezierPath(ovalIn: NSRect(x: (512 - 38) * k, y: (480 - 38) * k, width: 76 * k, height: 76 * k))
    NSColor(red: 0.97, green: 0.70, blue: 0.20, alpha: 1).setFill()
    glow.fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    try render(pixels: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try render(pixels: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { exit(iconutil.terminationStatus) }
print("wrote \(output.path)")
