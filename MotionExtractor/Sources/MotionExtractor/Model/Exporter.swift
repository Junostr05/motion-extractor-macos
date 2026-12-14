import Foundation

/// Renders one file. Writes to a temporary file first and moves it into place only when the
/// render succeeded, so a cancelled or failed job never leaves a half-written or lost file.
enum Exporter {
    struct Job: Sendable {
        let input: URL
        let output: URL
        var spec: EffectMode.FilterSpec
        let options: ExportOptions
        var start: Double = 0
        /// `nil` renders to the end of the clip.
        var duration: Double?
        /// Position used for still images.
        var time: Double = 0
        var sourceFPS: Double = 0
        var windowFrames = 3
        /// Set to reduce camera shake: the source's properties, needed for the analysis.
        var steady: MediaInfo?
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

        var job = job
        if let info = job.steady {
            // Stills render only the last few frames, so only those need to be followed.
            var start = job.start, duration = job.duration
            if job.options.kind == .image {
                let frame = 1 / (info.fps > 0 ? info.fps : 30)
                start = max(0, job.time - Double(job.windowFrames + 2) * frame)
                duration = job.time - start + frame
            } else if job.options.kind == .gif {
                duration = min(6, job.duration ?? 6)
            }
            let path = try await Stabilizer.analyse(job.input, start: start, duration: duration, info: info)
            let commands = Scratch.file("cmd")
            defer { Scratch.remove(commands) }
            job.spec = job.spec.prefixed(try Stabilizer.filter(path, width: info.width, height: info.height,
                                                               commandFile: commands))
            try await FFmpeg.run(arguments(job, output: partial), onProgress: onProgress)
        } else {
            try await FFmpeg.run(arguments(job, output: partial), onProgress: onProgress)
        }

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
                                   start: job.start, duration: job.duration,
                                   // The Media Engine reads the source; FFmpeg decodes in software
                                   // for formats it does not handle.
                                   decoding: .hardware)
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
