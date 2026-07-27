import Foundation

/// An asynchronous wrapper around the `ffmpeg` subprocess.
///
/// Per the article's architecture note, all temporal frame mixing is delegated to FFmpeg,
/// which streams frames with bounded memory — there is no in-process frame buffering. This
/// class launches `ffmpeg`, parses its `-progress pipe:1` output line-by-line to drive a
/// determinate progress bar, captures stderr for diagnostics, and supports cancellation.
final class FFmpegRunner: @unchecked Sendable {

    struct Progress: Sendable {
        var frame: Int
        var fraction: Double?      // 0...1 when total frame count is known
        var fps: Double?
        var speed: String?
        var outTimeSeconds: Double?
    }

    enum RunError: LocalizedError {
        case launchFailed(String)
        case ffmpegFailed(code: Int32, stderrTail: String)
        case cancelled

        var errorDescription: String? {
            switch self {
            case .launchFailed(let msg):
                return "Failed to launch ffmpeg: \(msg)"
            case .ffmpegFailed(let code, let tail):
                return "ffmpeg exited with code \(code).\n\n\(tail)"
            case .cancelled:
                return "Processing was cancelled."
            }
        }
    }

    private let lock = NSLock()
    private var process: Process?
    private var cancelledByUser = false

    // Synchronous, non-async helpers so NSLock is never touched from an async context.
    private func beginRun(_ process: Process) {
        lock.lock(); defer { lock.unlock() }
        self.process = process
        self.cancelledByUser = false
    }

    /// Clears the stored process and returns whether the user requested cancellation.
    private func finishRun() -> Bool {
        lock.lock(); defer { lock.unlock() }
        let wasCancelled = cancelledByUser
        self.process = nil
        return wasCancelled
    }

    // MARK: - Command assembly

    /// Builds the full ffmpeg argument vector for the given job. Used both to run the
    /// process and to render the human-readable command preview in the UI.
    static func arguments(input: URL,
                          output: URL,
                          spec: EffectMode.FilterSpec,
                          encoder: Encoder,
                          quality: Quality,
                          audio: AudioMode = .aac,
                          trimStart: Double = 0,
                          duration: Double? = nil,
                          fps: Double? = nil) -> [String] {
        var args = ["-hide_banner", "-nostdin", "-y"]

        // Fast input seek (before -i). Place duration after input.
        if trimStart > 0 {
            args += ["-ss", ffmpegNumber(trimStart)]
        }
        args += ["-i", input.path]
        if let duration, duration > 0 {
            args += ["-t", ffmpegNumber(duration)]
        }

        if spec.usesFilterComplex {
            args += ["-filter_complex", spec.graph, "-map", "[out]"]
            if audio != .none { args += ["-map", "0:a?"] }
        } else {
            args += ["-vf", spec.graph]
        }

        args += encoder.videoArgs(quality: quality)
        switch audio {
        case .aac:  args += ["-c:a", "aac"]
        case .copy: args += ["-c:a", "copy"]
        case .none: args += ["-an"]
        }
        if let fps, fps > 0 { args += ["-r", ffmpegNumber(fps)] }
        args += ["-progress", "pipe:1", "-nostats", output.path]
        return args
    }

    /// A copy-pasteable preview of the exact command that will run.
    static func commandPreview(ffmpeg: URL?,
                               input: URL,
                               output: URL,
                               spec: EffectMode.FilterSpec,
                               encoder: Encoder,
                               quality: Quality,
                               audio: AudioMode = .aac,
                               trimStart: Double = 0,
                               duration: Double? = nil) -> String {
        let bin = ffmpeg?.path ?? "ffmpeg"
        let parts = [bin] + arguments(input: input, output: output, spec: spec,
                                      encoder: encoder, quality: quality, audio: audio,
                                      trimStart: trimStart, duration: duration)
        return parts.map { shellQuote($0) }.joined(separator: " ")
    }

    private static func shellQuote(_ s: String) -> String {
        if s.isEmpty { return "''" }
        // Quote anything that isn't a safe bare token.
        let safe = CharacterSet(charactersIn:
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-/:")
        if s.unicodeScalars.allSatisfy({ safe.contains($0) }) {
            return s
        }
        return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    // MARK: - Execution

    /// Runs ffmpeg to completion. `onProgress` is invoked on a background queue for each
    /// progress block emitted by ffmpeg.
    func run(input: URL,
             output: URL,
             spec: EffectMode.FilterSpec,
             encoder: Encoder,
             quality: Quality,
             audio: AudioMode = .aac,
             trimStart: Double = 0,
             duration: Double? = nil,
             fps: Double? = nil,
             totalFrames: Int?,
             onProgress: @escaping @Sendable (Progress) -> Void) async throws {

        let ffmpeg = try FFmpegLocator.require("ffmpeg")

        let process = Process()
        process.executableURL = ffmpeg
        process.arguments = FFmpegRunner.arguments(input: input, output: output,
                                                   spec: spec, encoder: encoder,
                                                   quality: quality, audio: audio,
                                                   trimStart: trimStart, duration: duration, fps: fps)

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        // Accumulate a bounded tail of stderr for error reporting.
        let stderrTail = StderrTail()
        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty {
                stderrTail.append(String(decoding: data, as: UTF8.self))
            }
        }

        // Parse -progress key/value blocks from stdout.
        let parser = ProgressParser(totalFrames: totalFrames, onProgress: onProgress)
        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty {
                parser.feed(String(decoding: data, as: UTF8.self))
            }
        }

        beginRun(process)

        do {
            try process.run()
        } catch {
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            throw RunError.launchFailed(error.localizedDescription)
        }

        // Wait for completion without blocking the calling task's thread.
        await withTaskCancellationHandler {
            await waitForExit(process)
        } onCancel: {
            self.cancel()
        }

        stdoutPipe.fileHandleForReading.readabilityHandler = nil
        stderrPipe.fileHandleForReading.readabilityHandler = nil

        let wasCancelled = finishRun()

        let status = process.terminationStatus
        if wasCancelled || process.terminationReason == .uncaughtSignal {
            throw RunError.cancelled
        }
        if status != 0 {
            throw RunError.ffmpegFailed(code: status, stderrTail: stderrTail.value())
        }
    }

    /// Builds args that render ONE fully warmed-up frame at `time`. Temporal effects (tmix/lagfun)
    /// need a run-up of frames before the target or the first output is blank/black, so we seek a
    /// little before `time`, process through with `-t`, and use `-update 1` so only the last frame
    /// (the one at `time`) survives. `framesLead` should be at least the effect's tmix window.
    static func stillArgs(input: URL,
                          output: URL,
                          spec: EffectMode.FilterSpec,
                          time: Double,
                          fps: Double,
                          framesLead: Int) -> [String] {
        let frameDur = fps > 0 ? 1.0 / fps : 1.0 / 30.0
        let lead = Double(max(framesLead, 1) + 2) * frameDur
        let start = max(0, time - lead)
        let dur = (time - start) + frameDur   // end just past `time` so its frame is written last

        var args = ["-hide_banner", "-loglevel", "error", "-nostdin", "-y"]
        if start > 0.02 { args += ["-ss", ffmpegNumber(start)] }
        args += ["-i", input.path]
        args += ["-t", ffmpegNumber(max(dur, frameDur))]
        if spec.usesFilterComplex {
            args += ["-filter_complex", spec.graph, "-map", "[out]"]
        } else {
            args += ["-vf", spec.graph]
        }
        args += ["-update", "1", output.path]
        return args
    }

    /// Runs ffmpeg with a caller-supplied argument list to completion (used for one-shot exports
    /// like a still PNG or a GIF, which don't fit the streaming video path).
    static func runRaw(_ args: [String]) async throws {
        let ffmpeg = try FFmpegLocator.require("ffmpeg")
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = ffmpeg
            process.arguments = args
            let errPipe = Pipe()
            process.standardError = errPipe
            process.standardOutput = Pipe()
            process.terminationHandler = { proc in
                if proc.terminationStatus == 0 {
                    cont.resume()
                } else {
                    let data = errPipe.fileHandleForReading.readDataToEndOfFile()
                    let tail = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    cont.resume(throwing: RunError.ffmpegFailed(code: proc.terminationStatus, stderrTail: tail))
                }
            }
            do { try process.run() }
            catch { cont.resume(throwing: RunError.launchFailed(error.localizedDescription)) }
        }
    }

    func cancel() {
        lock.lock()
        cancelledByUser = true
        let proc = process
        lock.unlock()
        proc?.terminate()
    }

    private func waitForExit(_ process: Process) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            process.terminationHandler = { _ in
                continuation.resume()
            }
            // Guard against a race where the process already exited before the handler
            // was installed.
            if !process.isRunning {
                process.terminationHandler = nil
                continuation.resume()
            }
        }
    }
}

/// Keeps the last few KB of stderr so error messages stay useful but bounded.
private final class StderrTail: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = ""
    private let maxChars = 4000

    func append(_ s: String) {
        lock.lock(); defer { lock.unlock() }
        buffer += s
        if buffer.count > maxChars {
            buffer = String(buffer.suffix(maxChars))
        }
    }

    func value() -> String {
        lock.lock(); defer { lock.unlock() }
        let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "(no ffmpeg diagnostics captured)" : trimmed
    }
}

/// Parses streamed `-progress` output. ffmpeg emits blocks of `key=value` lines terminated
/// by a `progress=continue` (or `progress=end`) line.
private final class ProgressParser: @unchecked Sendable {
    private let lock = NSLock()
    private var partial = ""
    private var current: [String: String] = [:]
    private let totalFrames: Int?
    private let onProgress: @Sendable (FFmpegRunner.Progress) -> Void

    init(totalFrames: Int?, onProgress: @escaping @Sendable (FFmpegRunner.Progress) -> Void) {
        self.totalFrames = totalFrames
        self.onProgress = onProgress
    }

    func feed(_ chunk: String) {
        lock.lock(); defer { lock.unlock() }
        partial += chunk
        while let newlineRange = partial.range(of: "\n") {
            let line = String(partial[partial.startIndex..<newlineRange.lowerBound])
            partial.removeSubrange(partial.startIndex..<newlineRange.upperBound)
            handle(line: line.trimmingCharacters(in: .whitespaces))
        }
    }

    private func handle(line: String) {
        guard let eq = line.firstIndex(of: "=") else { return }
        let key = String(line[line.startIndex..<eq])
        let value = String(line[line.index(after: eq)...])
        current[key] = value

        if key == "progress" {
            emit()
            current.removeAll(keepingCapacity: true)
        }
    }

    private func emit() {
        let frame = Int(current["frame"] ?? "") ?? 0
        var fraction: Double?
        if let total = totalFrames, total > 0 {
            fraction = min(1.0, max(0.0, Double(frame) / Double(total)))
        }
        var outTime: Double?
        if let us = Double(current["out_time_us"] ?? ""), us >= 0 {
            outTime = us / 1_000_000.0
        }
        let progress = FFmpegRunner.Progress(
            frame: frame,
            fraction: fraction,
            fps: Double(current["fps"] ?? ""),
            speed: current["speed"],
            outTimeSeconds: outTime
        )
        onProgress(progress)
    }
}
