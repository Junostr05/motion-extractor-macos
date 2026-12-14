import Foundation

/// Finds how far the camera moved between a reference picture and another one.
/// Textured patches are matched one by one and the median is taken, so things that move
/// inside the picture do not count as camera movement.
struct CameraMotion {
    let width: Int, height: Int
    private let patch = 24
    private var reference: [UInt8] = []
    private var anchors: [(x: Int, y: Int)] = []

    init(width: Int, height: Int) { self.width = width; self.height = height }

    mutating func setReference(_ frame: [UInt8]) {
        reference = frame
        var scored: [(score: Int, x: Int, y: Int)] = []
        let columns = 8, rows = 5
        for row in 0..<rows {
            for column in 0..<columns {
                let x = (width - patch) * (column * 2 + 1) / (columns * 2), y = (height - patch) * (row * 2 + 1) / (rows * 2)
                var horizontal = 0, vertical = 0
                for j in 0..<patch - 1 {
                    for i in 0..<patch - 1 {
                        let p = (y + j) * width + x + i
                        horizontal += abs(Int(frame[p]) - Int(frame[p + 1]))
                        vertical += abs(Int(frame[p]) - Int(frame[p + width]))
                    }
                }
                // A patch needs structure in both directions to say where it went.
                scored.append((min(horizontal, vertical), x, y))
            }
        }
        anchors = scored.sorted { $0.score > $1.score }.prefix(24).filter { $0.score > patch * patch }.map { ($0.x, $0.y) }
    }

    /// Displacement of `frame` against the reference, searched around `guess`.
    func offset(of frame: [UInt8], around guess: (x: Int, y: Int), radius: Int = 6) -> (x: Double, y: Double)? {
        var matches = [(x: Double, y: Double)?](repeating: nil, count: anchors.count)
        frame.withUnsafeBufferPointer { now in
            reference.withUnsafeBufferPointer { ref in
                matches.withUnsafeMutableBufferPointer { results in
                    let shared = Shared(now: now, ref: ref, results: results)
                    let anchors = anchors, width = width, height = height, patch = patch
                    DispatchQueue.concurrentPerform(iterations: anchors.count) { index in
                        shared.results[index] = Self.match(anchors[index], now: shared.now, ref: shared.ref,
                                                           width: width, height: height, patch: patch,
                                                           guess: guess, radius: radius)
                    }
                }
            }
        }
        let xs = matches.compactMap { $0?.x }, ys = matches.compactMap { $0?.y }
        guard xs.count >= 4 else { return nil }
        // Enough patches that did not move at all: the camera stood still, whatever else moves.
        let still = zip(xs, ys).filter { abs($0.0) < 0.3 && abs($0.1) < 0.3 }.count
        if still >= max(3, xs.count / 4) { return (0, 0) }
        // Otherwise a good part of the patches has to agree on where the picture went.
        let x = Self.median(xs), y = Self.median(ys)
        let agreeing = zip(xs, ys).filter { abs($0.0 - x) < 1 && abs($0.1 - y) < 1 }.count
        return agreeing >= max(3, xs.count / 3) ? (x, y) : nil
    }

    /// Read-only pictures and one result slot per patch, shared between the workers.
    private struct Shared: @unchecked Sendable {
        let now: UnsafeBufferPointer<UInt8>
        let ref: UnsafeBufferPointer<UInt8>
        let results: UnsafeMutableBufferPointer<(x: Double, y: Double)?>
    }

    private static func match(_ a: (x: Int, y: Int), now: UnsafeBufferPointer<UInt8>, ref: UnsafeBufferPointer<UInt8>,
                              width: Int, height: Int, patch: Int,
                              guess: (x: Int, y: Int), radius: Int) -> (x: Double, y: Double)? {
        let side = 2 * radius + 1
        var cost = [Int](repeating: Int.max, count: side * side)
        var best = Int.max, bx = 0, by = 0, limit = Int.max
        for dy in -radius...radius {
            for dx in -radius...radius {
                let x = a.x + guess.x + dx, y = a.y + guess.y + dy
                guard x >= 0, y >= 0, x + patch <= width, y + patch <= height else { continue }
                var sum = 0
                for j in 0..<patch {
                    let r = (a.y + j) * width + a.x, n = (y + j) * width + x
                    for i in 0..<patch { sum &+= abs(Int(ref[r + i]) - Int(now[n + i])) }
                    if sum > limit { break }
                }
                cost[(dy + radius) * side + dx + radius] = sum
                if sum < best { best = sum; bx = dx; by = dy; limit = best + best / 2 }
            }
        }
        // A best match on the edge of the search area is no match.
        guard best != Int.max, abs(bx) < radius, abs(by) < radius else { return nil }
        let c = (by + radius) * side + bx + radius
        return (Double(guess.x + bx) + peak(cost[c - 1], cost[c], cost[c + 1]),
                Double(guess.y + by) + peak(cost[c - side], cost[c], cost[c + side]))
    }

    private static func peak(_ left: Int, _ mid: Int, _ right: Int) -> Double {
        guard left != Int.max, right != Int.max else { return 0 }
        let d = Double(left) - 2 * Double(mid) + Double(right)
        return d > 0 ? max(-0.5, min(0.5, 0.5 * Double(left - right) / d)) : 0
    }

    private static func median(_ values: [Double]) -> Double {
        let s = values.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}
