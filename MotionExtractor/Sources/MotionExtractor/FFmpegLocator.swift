import Foundation

/// Resolves the paths to the `ffmpeg` and `ffprobe` binaries the app should use.
///
/// Resolution order (first hit wins):
///   1. Bundled static binaries in `MotionExtractor.app/Contents/Resources` (preferred,
///      fully self-contained — what `build.sh` ships).
///   2. Homebrew on Apple Silicon (`/opt/homebrew/bin`) or Intel (`/usr/local/bin`).
///   3. A `PATH` lookup via `/usr/bin/env`.
enum FFmpegLocator {
    enum LocatorError: LocalizedError {
        case notFound(tool: String)
        var errorDescription: String? {
            switch self {
            case .notFound(let tool):
                return "Could not find a usable \"\(tool)\" binary. Build the app with "
                    + "build.sh to bundle a static copy, or install it via `brew install ffmpeg`."
            }
        }
    }

    static let ffmpegURL: URL? = locate("ffmpeg")
    static let ffprobeURL: URL? = locate("ffprobe")

    static func require(_ tool: String) throws -> URL {
        if let url = locate(tool) { return url }
        throw LocatorError.notFound(tool: tool)
    }

    private static func locate(_ tool: String) -> URL? {
        // 1. Bundled in Resources.
        if let resourceURL = Bundle.main.resourceURL {
            let candidate = resourceURL.appendingPathComponent(tool)
            if FileManager.default.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }

        // 2. Common Homebrew locations.
        for prefix in ["/opt/homebrew/bin", "/usr/local/bin"] {
            let candidate = URL(fileURLWithPath: prefix).appendingPathComponent(tool)
            if FileManager.default.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }

        // 3. PATH lookup.
        if let path = which(tool) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    private static func which(_ tool: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["which", tool]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let path = String(decoding: data, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return path.isEmpty ? nil : path
        } catch {
            return nil
        }
    }
}
