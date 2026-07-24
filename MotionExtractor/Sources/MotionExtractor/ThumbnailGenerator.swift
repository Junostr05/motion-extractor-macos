import Foundation

/// Renders a single low-resolution frame per effect so the effect gallery can show real
/// previews instead of generic icons. Each render is a one-frame ffmpeg call with default
/// effect options and a `scale=160:-2` prefix, so it's cheap. Results are delivered as PNG
/// `Data` (Sendable) — the view model builds `NSImage`s on the main actor.
enum ThumbnailGenerator {

    /// Generates thumbnails for every effect concurrently, invoking `onEach` as each completes.
    static func generate(input: URL,
                         at time: Double,
                         width: Int,
                         onEach: @escaping @Sendable (EffectMode, Data) -> Void) async {
        guard let ffmpeg = FFmpegLocator.ffmpegURL else { return }

        await withTaskGroup(of: Void.self) { group in
            for effect in EffectMode.allCases {
                group.addTask {
                    if let data = await renderOne(ffmpeg: ffmpeg,
                                                  input: input,
                                                  effect: effect,
                                                  at: time,
                                                  width: width) {
                        onEach(effect, data)
                    }
                }
            }
        }
    }

    private static func renderOne(ffmpeg: URL,
                                  input: URL,
                                  effect: EffectMode,
                                  at time: Double,
                                  width: Int) async -> Data? {
        let spec = effect.filterSpec(frames: 3, options: .default).scaled(width: width)
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("motion-thumb-\(effect.fileToken)-\(UInt32.random(in: 1...9_999_999)).png")

        var args = ["-hide_banner", "-loglevel", "error", "-nostdin", "-y"]
        if time > 0.05 { args += ["-ss", ffmpegNumber(time)] }
        args += ["-i", input.path]
        if spec.usesFilterComplex {
            args += ["-filter_complex", spec.graph, "-map", "[out]"]
        } else {
            args += ["-vf", spec.graph]
        }
        args += ["-frames:v", "1", tmp.path]

        let ok = await runProcess(ffmpeg, args: args)
        defer { try? FileManager.default.removeItem(at: tmp) }
        guard ok == 0 else { return nil }
        return try? Data(contentsOf: tmp)
    }

    /// Runs a process to completion without blocking a cooperative thread, returning its exit code.
    private static func runProcess(_ executable: URL, args: [String]) async -> Int32 {
        await withCheckedContinuation { (continuation: CheckedContinuation<Int32, Never>) in
            let process = Process()
            process.executableURL = executable
            process.arguments = args
            process.standardOutput = Pipe()
            process.standardError = Pipe()
            process.terminationHandler = { proc in
                continuation.resume(returning: proc.terminationStatus)
            }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: -1)
            }
        }
    }
}
