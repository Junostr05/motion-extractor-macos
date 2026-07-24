import Foundation

/// Probes a video file with `ffprobe` to estimate the total number of frames, which the
/// runner uses to drive a *determinate* progress bar.
enum VideoProbe {
    struct Info {
        /// Best estimate of the total frame count. `nil` if it could not be determined
        /// (the UI then falls back to an indeterminate progress indicator).
        let totalFrames: Int?
        let fps: Double?
        let duration: Double?
    }

    static func probe(_ url: URL) async -> Info {
        guard let ffprobe = FFmpegLocator.ffprobeURL else {
            return Info(totalFrames: nil, fps: nil, duration: nil)
        }

        let output = await runProbe(
            ffprobe,
            arguments: [
                "-v", "error",
                "-select_streams", "v:0",
                "-show_entries", "stream=nb_frames,avg_frame_rate,duration",
                "-show_entries", "format=duration",
                "-of", "default=noprint_wrappers=1",
                url.path,
            ]
        )

        var nbFrames: Int?
        var fps: Double?
        var duration: Double?

        for line in output.split(separator: "\n") {
            let pair = line.split(separator: "=", maxSplits: 1)
            guard pair.count == 2 else { continue }
            let key = pair[0].trimmingCharacters(in: .whitespaces)
            let value = pair[1].trimmingCharacters(in: .whitespaces)
            switch key {
            case "nb_frames":
                if value != "N/A", let n = Int(value) { nbFrames = n }
            case "avg_frame_rate":
                fps = parseRational(value)
            case "duration":
                if value != "N/A", let d = Double(value), d > 0 { duration = d }
            default:
                break
            }
        }

        var total = nbFrames
        if total == nil, let fps, let duration, fps > 0, duration > 0 {
            total = Int((fps * duration).rounded())
        }
        return Info(totalFrames: total, fps: fps, duration: duration)
    }

    /// Parses an ffprobe rational such as "30000/1001" or "25/1" into a Double.
    private static func parseRational(_ s: String) -> Double? {
        if s == "0/0" || s == "N/A" { return nil }
        let parts = s.split(separator: "/")
        if parts.count == 2, let num = Double(parts[0]), let den = Double(parts[1]), den != 0 {
            return num / den
        }
        return Double(s)
    }

    private static func runProbe(_ executable: URL, arguments: [String]) async -> String {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = Pipe()
            do {
                try process.run()
                process.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                continuation.resume(returning: String(decoding: data, as: UTF8.self))
            } catch {
                continuation.resume(returning: "")
            }
        }
    }
}
