import Foundation

/// One async wrapper for every ffmpeg call: renders, stills, thumbnails and probing.
/// Cancelling the surrounding Task terminates the process.
enum FFmpeg {
    struct Progress: Sendable {
        var frame = 0
        /// Seconds of output written so far.
        var time: Double = 0
        /// Frames encoded per second.
        var fps: Double = 0
    }

    struct Failure: LocalizedError {
        let status: Int32
        let log: String
        var errorDescription: String? {
            let tail = log.split(separator: "\n").suffix(6).joined(separator: "\n")
            return L("FFmpeg stopped with code \(status).") + (tail.isEmpty ? "" : "\n\n" + tail)
        }
    }

    struct Output: Sendable {
        let status: Int32
        let log: String
    }

    /// Runs ffmpeg and returns its exit status together with the tail of stderr.
    static func execute(_ arguments: [String],
                        binary: URL? = nil,
                        onProgress: (@Sendable (Progress) -> Void)? = nil) async throws -> Output {
        guard let binary = binary ?? FFmpegTool.executableURL else { throw FFmpegTool.Missing() }
        try Task.checkCancellation()

        let process = Process()
        process.executableURL = binary
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err

        let (exit, finished) = AsyncStream.makeStream(of: Int32.self)
        process.terminationHandler = {
            finished.yield($0.terminationStatus)
            finished.finish()
        }
        try process.run()
        let handle = ProcessHandle(process)

        return try await withTaskCancellationHandler {
            async let log = tail(of: err.fileHandleForReading)
            var progress = Progress()
            for try await line in out.fileHandleForReading.bytes.lines {
                guard let onProgress else { continue }
                if parse(line, into: &progress) { onProgress(progress) }
            }
            var status: Int32 = -1
            for await value in exit { status = value }
            let text = try await log
            try Task.checkCancellation()
            return Output(status: status, log: text)
        } onCancel: {
            handle.terminate()
        }
    }

    /// Like `execute`, but any non-zero exit status is an error.
    static func run(_ arguments: [String],
                    onProgress: (@Sendable (Progress) -> Void)? = nil) async throws {
        let result = try await execute(arguments, onProgress: onProgress)
        guard result.status == 0 else { throw Failure(status: result.status, log: result.log) }
    }

    /// Reads one `key=value` line of `-progress pipe:1`. Returns true at the end of a block.
    static func parse(_ line: String, into progress: inout Progress) -> Bool {
        let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2 else { return false }
        switch parts[0] {
        case "frame": progress.frame = Int(parts[1]) ?? progress.frame
        case "fps": progress.fps = Double(parts[1]) ?? progress.fps
        case "out_time_us": if let us = Double(parts[1]) { progress.time = max(0, us / 1_000_000) }
        case "progress": return true
        default: break
        }
        return false
    }

    private static func tail(of handle: FileHandle) async throws -> String {
        var buffer: [String] = []
        for try await line in handle.bytes.lines {
            buffer.append(line)
            if buffer.count > 80 { buffer.removeFirst() }
        }
        return buffer.joined(separator: "\n")
    }

    private final class ProcessHandle: @unchecked Sendable {
        private let process: Process
        init(_ process: Process) { self.process = process }
        func terminate() { if process.isRunning { process.terminate() } }
    }
}
