import Foundation

/// What the app needs to know about a video, read from `ffmpeg -i`.
struct MediaInfo: Equatable, Sendable {
    var duration: Double = 0
    var width = 0
    var height = 0
    var fps: Double = 0
    var hasAudio = false
    /// True for 8-bit 4:2:0 pictures that are not rotated, which the GPU path can handle.
    var isPlain = false

    static func probe(_ url: URL) async throws -> MediaInfo {
        let result = try await FFmpeg.execute(["-hide_banner", "-nostdin", "-i", url.path])
        guard let info = parse(result.log) else { throw Unreadable(name: url.lastPathComponent) }
        return info
    }

    struct Unreadable: LocalizedError {
        let name: String
        var errorDescription: String? { L("“\(name)” has no video track that FFmpeg can read.") }
    }

    static func parse(_ log: String) -> MediaInfo? {
        var info = MediaInfo()
        var hasVideo = false
        var rotated = false
        for line in log.split(separator: "\n").map(String.init) {
            if let m = line.firstMatch(of: /Duration: (\d+):(\d\d):(\d\d(?:\.\d+)?)/) {
                info.duration = (Double(m.1) ?? 0) * 3600 + (Double(m.2) ?? 0) * 60 + (Double(m.3) ?? 0)
            } else if !hasVideo, line.contains("Stream #"), line.contains("Video:"),
                      !line.contains("attached pic") {
                guard let size = line.firstMatch(of: /, (\d{2,5})x(\d{2,5})/) else { continue }
                hasVideo = true
                info.isPlain = line.firstMatch(of: /\b(yuv420p|nv12|yuvj420p)\b/) != nil
                info.width = Int(size.1) ?? 0
                info.height = Int(size.2) ?? 0
                if let m = line.firstMatch(of: /, ([\d.]+) fps/) { info.fps = Double(m.1) ?? 0 }
                else if let m = line.firstMatch(of: /, ([\d.]+) tbr/) { info.fps = Double(m.1) ?? 0 }
            } else if line.contains("Stream #"), line.contains("Audio:") {
                info.hasAudio = true
            } else if line.firstMatch(of: /rotation of -?(90|270)/) != nil {
                rotated = true
            } else if line.firstMatch(of: /rotation of -?180/) != nil {
                info.isPlain = false
            }
        }
        // ffmpeg applies the display rotation while filtering, so report the upright size.
        if rotated {
            (info.width, info.height) = (info.height, info.width)
            info.isPlain = false
        }
        return hasVideo ? info : nil
    }
}
