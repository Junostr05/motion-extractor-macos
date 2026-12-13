import Foundation

/// Renders one file. Writes to a temporary file first and moves it into place only when the
/// render succeeded, so a cancelled or failed job never leaves a half-written or lost file.
enum Exporter {
    struct Job: Sendable {
        let input: URL
        let output: URL
        let spec: EffectMode.FilterSpec
        let options: ExportOptions
        var start: Double = 0
        /// `nil` renders to the end of the clip.
        var duration: Double?
        /// Position used for still images.
        var time: Double = 0
        var sourceFPS: Double = 0
        var windowFrames = 3
    }

    struct SameFile: LocalizedError {
        var errorDescription: String? { L("Choose another name: the result cannot replace the source video.") }
    }

    static func run(_ job: Job, onProgress: @escaping @Sendable (FFmpeg.Progress) -> Void) async throws {
        guard job.output.standardizedFileURL.resolvingSymlinksInPath()
                != job.input.standardizedFileURL.resolvingSymlinksInPath() else { throw SameFile() }

        let fm = FileManager.default
        let staging = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                 appropriateFor: job.output, create: true)
        defer { try? fm.removeItem(at: staging) }
        let partial = staging.appending(path: job.output.lastPathComponent)

        try await FFmpeg.run(arguments(job, output: partial), onProgress: onProgress)

        if fm.fileExists(atPath: job.output.path) {
            _ = try fm.replaceItemAt(job.output, withItemAt: partial)
        } else {
            try fm.moveItem(at: partial, to: job.output)
        }
    }

    static func arguments(_ job: Job, output: URL) -> [String] {
        switch job.options.kind {
        case .video:
            return Arguments.video(input: job.input, output: output, spec: job.spec, options: job.options,
                                   start: job.start, duration: job.duration)
        case .gif:
            return Arguments.gif(input: job.input, output: output, spec: job.spec,
                                 start: job.start, duration: min(6, job.duration ?? 6))
        case .image:
            return Arguments.still(input: job.input, output: output, spec: job.spec,
                                   time: job.time, fps: job.sourceFPS, lead: job.windowFrames)
        }
    }

    /// `name-token.ext` in `directory`, numbered if that file already exists.
    static func freeURL(in directory: URL, base: String, token: String, ext: String,
                        taken: Set<String> = []) -> URL {
        var candidate = directory.appending(path: "\(base)-\(token).\(ext)")
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) || taken.contains(candidate.path) {
            candidate = directory.appending(path: "\(base)-\(token) \(n).\(ext)")
            n += 1
        }
        return candidate
    }
}
