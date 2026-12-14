import Foundation

/// Camera-shake reduction made for motion extraction: the background is locked in place with
/// whole-pixel corrections, and nothing at all is changed where the camera stood still.
/// (ffmpeg's `deshake` was replaced because it made calm shots flicker.)
enum Stabilizer {
    /// Where the camera was in each frame, in pixels of the analysed picture.
    struct Path: Sendable, Equatable {
        var offsets: [(x: Double, y: Double)]
        var analysisWidth: Int
        var fps: Double

        static func == (a: Path, b: Path) -> Bool {
            a.analysisWidth == b.analysisWidth && a.fps == b.fps && a.offsets.count == b.offsets.count
                && zip(a.offsets, b.offsets).allSatisfy { $0.0.x == $0.1.x && $0.0.y == $0.1.y }
        }
    }

    /// Turns a path into the filter stages for a picture of the given size. Empty if the camera
    /// never moved by as much as a pixel there.
    static func filter(_ path: Path, width: Int, height: Int, commandFile: URL) throws -> String {
        guard path.analysisWidth > 0, path.fps > 0 else { return "" }
        let scale = Double(width) / Double(path.analysisWidth)
        let shifts = path.offsets.map { (x: Int(($0.x * scale).rounded()), y: Int(($0.y * scale).rounded())) }
        let largest = shifts.map { max(abs($0.x), abs($0.y)) }.max() ?? 0
        guard largest > 0 else { return "" }
        let margin = (largest + 1) / 2 * 2
        let commands = shifts.enumerated().map { index, shift in
            String(format: "%.4f crop@steady x %d, crop@steady y %d;",
                   max(0, (Double(index) - 0.5) / path.fps), margin + shift.x, margin + shift.y)
        }.joined(separator: "\n")
        try FileManager.default.createDirectory(at: commandFile.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try commands.write(to: commandFile, atomically: true, encoding: .utf8)
        return "fps=\(ffmpegNumber(path.fps)),sendcmd=f='\(commandFile.path)',"
            + "crop@steady=w=iw-\(2 * margin):h=ih-\(2 * margin):x=\(margin):y=\(margin):exact=1,scale=\(width):\(height),"
    }

    /// Reads the segment at a small size and follows the camera through it.
    static func analyse(_ input: URL, start: Double, duration: Double?, info: MediaInfo) async throws -> Path {
        guard let binary = FFmpegTool.executableURL else { throw FFmpegTool.Missing() }
        let width = PreviewQuality.width(shortSide: min(info.width, info.height) >= 1440 ? 540 : 360, sourceWidth: info.width, sourceHeight: info.height)
        let height = max(2, info.height * width / max(info.width, 1) / 2 * 2)
        let fps = info.fps > 0 ? info.fps : 30

        var arguments = ["-hide_banner", "-loglevel", "error", "-nostdin", "-hwaccel", "videotoolbox"]
        if start > 0 { arguments += ["-ss", ffmpegNumber(start)] }
        arguments += ["-i", input.path]
        if let duration, duration > 0 { arguments += ["-t", ffmpegNumber(duration)] }
        arguments += ["-vf", "fps=\(ffmpegNumber(fps)),scale=\(width):\(height),format=gray", "-f", "rawvideo", "-"]

        let process = Process()
        process.executableURL = binary
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let running = Running(process, pipe.fileHandleForReading)

        let path = await withTaskCancellationHandler {
            await Task.detached(priority: .userInitiated) {
                follow(running.output, width: width, height: height, fps: fps)
            }.value
        } onCancel: {
            running.stop()
        }
        running.stop()
        try Task.checkCancellation()
        return path
    }

    private static func follow(_ output: FileHandle, width: Int, height: Int, fps: Double) -> Path {
        let size = width * height
        var motion = CameraMotion(width: width, height: height)
        var offsets: [(x: Double, y: Double)] = []
        // Position of the current reference picture, and of the last frame against it.
        var base = (x: 0.0, y: 0.0), last = (x: 0.0, y: 0.0)
        // What gets corrected. It only changes when the camera clearly moved, otherwise the
        // noise of the measurement would make a still shot tremble.
        var applied = (x: 0.0, y: 0.0)
        // Never move further than this; a real pan is followed instead of fought.
        let limit = Double(width) * 0.04
        while let frame = read(output, count: size) {
            if offsets.isEmpty { motion.setReference(frame) }
            let offset = motion.offset(of: frame, around: (0, 0), radius: 14) ?? last
            last = offset
            var total = (x: base.x + offset.x, y: base.y + offset.y)
            let held = (x: min(limit, max(-limit, total.x)), y: min(limit, max(-limit, total.y)))
            base.x += held.x - total.x
            base.y += held.y - total.y
            total = held
            if abs(total.x - applied.x) > 0.6 { applied.x = total.x }
            if abs(total.y - applied.y) > 0.6 { applied.y = total.y }
            offsets.append(applied)
            if abs(offset.x) > 9 || abs(offset.y) > 9 {
                motion.setReference(frame)
                base = total
                last = (0, 0)
            }
        }
        return Path(offsets: offsets, analysisWidth: width, fps: fps)
    }

    private static func read(_ handle: FileHandle, count: Int) -> [UInt8]? {
        var data = Data(capacity: count)
        while data.count < count {
            guard let chunk = try? handle.read(upToCount: count - data.count), !chunk.isEmpty else { return nil }
            data.append(chunk)
        }
        return [UInt8](data)
    }

    private final class Running: @unchecked Sendable {
        private let process: Process
        let output: FileHandle
        init(_ process: Process, _ output: FileHandle) {
            self.process = process
            self.output = output
        }
        func stop() { if process.isRunning { process.terminate() } }
    }
}
