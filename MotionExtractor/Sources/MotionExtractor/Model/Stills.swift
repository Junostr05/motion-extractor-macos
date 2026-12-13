import AppKit

/// Single frames for thumbnails, the filmstrip and the compare view.
enum Stills {
    static func source(_ input: URL, time: Double, width: Int) async -> NSImage? {
        await render { Arguments.frame(input: input, output: $0, time: time, width: width) }
    }

    static func effect(_ input: URL, spec: EffectMode.FilterSpec, time: Double, fps: Double, lead: Int) async -> NSImage? {
        await render { Arguments.still(input: input, output: $0, spec: spec, time: time, fps: fps, lead: lead) }
    }

    private static func render(_ arguments: (URL) -> [String]) async -> NSImage? {
        let file = Scratch.file("png")
        defer { Scratch.remove(file) }
        guard (try? await FFmpeg.run(arguments(file))) != nil, let data = try? Data(contentsOf: file) else { return nil }
        return NSImage(data: data)
    }
}
