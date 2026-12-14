import Foundation

/// Assembles the ffmpeg command lines.
enum Arguments {
    private static let common = ["-hide_banner", "-nostdin", "-y"]

    private static func input(_ url: URL, start: Double, duration: Double?) -> [String] {
        var args: [String] = []
        if start > 0 { args += ["-ss", ffmpegNumber(start)] }   // fast seek, before -i
        args += ["-i", url.path]
        if let duration, duration > 0 { args += ["-t", ffmpegNumber(duration)] }
        return args
    }

    private static func filter(_ spec: EffectMode.FilterSpec) -> [String] {
        spec.usesFilterComplex ? ["-filter_complex", spec.graph, "-map", "[out]"] : ["-vf", spec.graph]
    }

    /// How the source is read. `gpu` keeps the frames in video memory until the graph fetches them.
    enum Decoding {
        case standard, hardware, gpu
        var flags: [String] {
            switch self {
            case .standard: return []
            case .hardware: return ["-hwaccel", "videotoolbox"]
            case .gpu:      return ["-hwaccel", "videotoolbox", "-hwaccel_output_format", "videotoolbox_vld"]
            }
        }
    }

    static func video(input url: URL, output: URL, spec: EffectMode.FilterSpec,
                      options: ExportOptions, start: Double = 0, duration: Double? = nil,
                      decoding: Decoding = .standard) -> [String] {
        var spec = spec
        // ProRes 422 keeps more colour resolution than the 4:2:0 the H.264/HEVC graphs end in.
        if options.encoder == .proRes, spec.graph.contains("format=yuv420p") {
            spec = spec.replacingFinalFormat(with: "yuv422p10le")
        }
        var args = common + decoding.flags + self.input(url, start: start, duration: duration) + filter(spec)
        if spec.usesFilterComplex, options.audio != .none { args += ["-map", "0:a?"] }
        args += options.encoder.videoArgs(quality: options.quality)
        switch options.audio {
        case .aac:  args += ["-c:a", "aac"]
        case .copy: args += ["-c:a", "copy"]
        case .none: args += ["-an"]
        }
        if options.fps > 0 { args += ["-r", ffmpegNumber(options.fps)] }
        args += ["-progress", "pipe:1", "-nostats", output.path]
        return args
    }

    static func gif(input url: URL, output: URL, spec: EffectMode.FilterSpec,
                    start: Double, duration: Double) -> [String] {
        let tail = "fps=15,scale='min(640,iw)':-1:flags=lanczos,split[ga][gb];[gb]palettegen[gp];[ga][gp]paletteuse"
        // One graph: the effect feeds straight into the two-pass GIF palette.
        let graph = spec.usesFilterComplex
            ? String(spec.graph.dropLast("[out]".count)) + ",\(tail)"
            : "\(spec.graph),\(tail)"
        return common + self.input(url, start: start, duration: duration)
            + ["-filter_complex", graph, "-progress", "pipe:1", "-nostats", "-loglevel", "error", output.path]
    }

    /// Renders ONE warmed-up frame at `time`. Temporal effects need a run-up, so the render
    /// starts a little earlier and `-update 1` keeps only the last frame.
    static func still(input url: URL, output: URL, spec: EffectMode.FilterSpec,
                      time: Double, fps: Double, lead: Int) -> [String] {
        let frame = 1 / (fps > 0 ? fps : 30)
        let start = max(0, time - Double(max(lead, 1) + 2) * frame)
        var args = common + ["-loglevel", "error"]
        args += self.input(url, start: start > 0.02 ? start : 0, duration: max(time - start + frame, frame))
        args += filter(spec)
        args += ["-update", "1", output.path]
        return args
    }

    /// The untouched source frame at `time`.
    static func frame(input url: URL, output: URL, time: Double, width: Int) -> [String] {
        common + ["-loglevel", "error"] + input(url, start: time > 0.02 ? time : 0, duration: nil)
            + ["-vf", "scale=\(width):-2", "-frames:v", "1", output.path]
    }

    static func commandLine(_ binary: URL?, _ arguments: [String]) -> String {
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-/:"))
        return ([binary?.path ?? "ffmpeg"] + arguments).map { part in
            !part.isEmpty && part.unicodeScalars.allSatisfy(safe.contains)
                ? part : "'" + part.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }.joined(separator: " ")
    }
}

extension EffectMode.FilterSpec {
    func replacingFinalFormat(with pixelFormat: String) -> EffectMode.FilterSpec {
        guard let range = graph.range(of: "format=yuv420p", options: .backwards) else { return self }
        return .init(graph: graph.replacingCharacters(in: range, with: "format=\(pixelFormat)"),
                     usesFilterComplex: usesFilterComplex)
    }
}
