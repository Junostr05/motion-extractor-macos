#!/usr/bin/env swift
// Generates AppIcon.icns by drawing a motion-extraction-themed icon with AppKit (no deps).
//
// Design: the same silhouette as before — a rounded square holding three offset "frames"
// (the temporal shift) and a play glyph — rendered in a grainy red→pink colorway.
//
// Usage:  swift Tools/make-icon.swift [output.icns]
// Env:    PREVIEW_PATH=/tmp/preview.png   also writes a 512px PNG for inspection
import AppKit
import Foundation

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.icns"

// Version badge text — kept in sync with the bundle so a version bump updates the icon.
// Order: ICON_VERSION env → CFBundleShortVersionString in Info.plist.in → fallback.
let iconVersion: String = {
    if let v = ProcessInfo.processInfo.environment["ICON_VERSION"], !v.isEmpty { return v }
    for path in ["Info.plist.in", "../Info.plist.in"] {
        if let dict = NSDictionary(contentsOfFile: path),
           let v = dict["CFBundleShortVersionString"] as? String { return v }
    }
    return "1.2"
}()

// Deterministic pseudo-random so rebuilds produce an identical icon.
struct Noise {
    var state: UInt64 = 0x9E3779B97F4A7C15
    mutating func next() -> Double {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return Double(state % 10_000) / 10_000.0   // 0..<1
    }
}

func drawIcon(_ size: CGFloat) -> Data {
    let px = Int(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                              bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                              isPlanar: false, colorSpaceName: .calibratedRGB,
                              bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)!

    // Rounded-square background filled with a deep-red → hot-pink diagonal gradient.
    let inset = size * 0.055
    let rect = CGRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
    let bgPath = NSBezierPath(roundedRect: rect, xRadius: size * 0.225, yRadius: size * 0.225)
    // Intense orange (top) → red (middle) → pink (bottom).
    let orange = NSColor(calibratedRed: 1.00, green: 0.48, blue: 0.02, alpha: 1)
    let red    = NSColor(calibratedRed: 0.91, green: 0.11, blue: 0.20, alpha: 1)
    let pink   = NSColor(calibratedRed: 0.76, green: 0.11, blue: 0.44, alpha: 1)   // deep rose
    let gradient = NSGradient(colors: [pink, red, orange],
                              atLocations: [0.0, 0.52, 1.0],
                              colorSpace: .deviceRGB)!
    gradient.draw(in: bgPath, angle: 62)

    // Three offset frames suggesting a temporal shift / motion trail.
    let frames: [(CGFloat, CGFloat)] = [(-0.085, 0.55), (0.0, 0.8), (0.085, 1.0)]  // (offset, alpha)
    let fSize = size * 0.40
    let center = CGPoint(x: size / 2, y: size / 2)
    for (off, alpha) in frames {
        let dx = off * size
        let r = CGRect(x: center.x - fSize / 2 + dx,
                       y: center.y - fSize / 2 - dx,
                       width: fSize, height: fSize)
        let p = NSBezierPath(roundedRect: r, xRadius: size * 0.05, yRadius: size * 0.05)
        p.lineWidth = max(1, size * 0.022)
        NSColor(calibratedWhite: 1, alpha: alpha).setStroke()
        p.stroke()
    }

    // Play glyph in the center for "video".
    let tri = NSBezierPath()
    let t = size * 0.085
    tri.move(to: CGPoint(x: center.x - t * 0.7, y: center.y - t))
    tri.line(to: CGPoint(x: center.x - t * 0.7, y: center.y + t))
    tri.line(to: CGPoint(x: center.x + t, y: center.y))
    tri.close()
    NSColor.white.setFill()
    tri.fill()

    // Small version mark near the bottom. Skipped on tiny icons where it would be mush.
    if size >= 128 {
        let label = "v\(iconVersion)"
        let fontSize = size * 0.068
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
            .foregroundColor: NSColor(calibratedWhite: 1, alpha: 0.88),
            .kern: fontSize * 0.04,
        ]
        let str = NSAttributedString(string: label, attributes: attrs)
        let sz = str.size()
        str.draw(at: CGPoint(x: center.x - sz.width / 2, y: size * 0.098))
    }

    NSGraphicsContext.current?.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()

    // Film-grain pass: per-pixel luminance jitter, only where the icon is opaque.
    // Grain amplitude scales with size so small icons stay legible.
    if let data = rep.bitmapData {
        var noise = Noise()
        let amplitude = max(4.0, min(20.0, size / 40.0))
        let rowBytes = rep.bytesPerRow
        for y in 0..<px {
            for x in 0..<px {
                let o = y * rowBytes + x * 4
                let a = data[o + 3]
                if a < 8 { _ = noise.next(); continue }
                let jitter = (noise.next() - 0.5) * 2.0 * amplitude
                for c in 0..<3 {
                    let v = Double(data[o + c]) + jitter
                    data[o + c] = UInt8(max(0, min(255, v)))
                }
            }
        }
    }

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

if let preview = ProcessInfo.processInfo.environment["PREVIEW_PATH"] {
    try? drawIcon(512).write(to: URL(fileURLWithPath: preview))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconset, "-o", outPath]
try! proc.run()
proc.waitUntilExit()
try? fm.removeItem(atPath: iconset)
print(proc.terminationStatus == 0 ? "Wrote \(outPath)" : "iconutil failed")
exit(proc.terminationStatus)
