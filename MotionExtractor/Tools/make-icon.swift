#!/usr/bin/env swift
// Generates AppIcon.icns by drawing a motion-extraction-themed icon with AppKit (no deps).
// Usage: swift Tools/make-icon.swift [output.icns]
import AppKit
import Foundation

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.icns"

func drawIcon(_ size: CGFloat) -> Data {
    let px = Int(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                              bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                              isPlanar: false, colorSpaceName: .calibratedRGB,
                              bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)!

    // Rounded-square background (squircle-ish).
    let inset = size * 0.055
    let rect = CGRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
    let bgPath = NSBezierPath(roundedRect: rect, xRadius: size * 0.225, yRadius: size * 0.225)
    NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.14, alpha: 1).setFill()
    bgPath.fill()

    // Three offset "frames" suggesting a temporal shift / motion trail.
    let frames: [(CGFloat, NSColor)] = [
        (-0.085, NSColor(calibratedRed: 0.11, green: 0.78, blue: 0.66, alpha: 0.9)),  // teal
        (0.0,    NSColor(calibratedRed: 0.22, green: 0.54, blue: 0.87, alpha: 0.95)), // blue
        (0.085,  NSColor.white),
    ]
    let fSize = size * 0.40
    let center = CGPoint(x: size / 2, y: size / 2)
    for (off, color) in frames {
        let dx = off * size
        let r = CGRect(x: center.x - fSize / 2 + dx,
                       y: center.y - fSize / 2 - dx,
                       width: fSize, height: fSize)
        let p = NSBezierPath(roundedRect: r, xRadius: size * 0.05, yRadius: size * 0.05)
        p.lineWidth = max(1, size * 0.022)
        color.setStroke()
        p.stroke()
    }

    // A small play glyph in the center for "video".
    let tri = NSBezierPath()
    let t = size * 0.085
    tri.move(to: CGPoint(x: center.x - t * 0.7, y: center.y - t))
    tri.line(to: CGPoint(x: center.x - t * 0.7, y: center.y + t))
    tri.line(to: CGPoint(x: center.x + t, y: center.y))
    tri.close()
    NSColor.white.setFill()
    tri.fill()

    NSGraphicsContext.current?.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let iconset = NSTemporaryDirectory() + "AppIcon-\(getpid()).iconset"
try? fm.removeItem(atPath: iconset)
try! fm.createDirectory(atPath: iconset, withIntermediateDirectories: true)

let specs: [(Int, Int)] = [(16,1),(16,2),(32,1),(32,2),(128,1),(128,2),(256,1),(256,2),(512,1),(512,2)]
for (base, scale) in specs {
    let px = CGFloat(base * scale)
    let data = drawIcon(px)
    let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
    try! data.write(to: URL(fileURLWithPath: iconset + "/" + name))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconset, "-o", outPath]
try! proc.run()
proc.waitUntilExit()
try? fm.removeItem(atPath: iconset)
print(proc.terminationStatus == 0 ? "Wrote \(outPath)" : "iconutil failed")
exit(proc.terminationStatus)
