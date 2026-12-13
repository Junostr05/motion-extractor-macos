import Foundation

/// Resolution of the looping live preview, named by the picture's shorter side.
enum PreviewQuality {
    static let choices = [480, 720, 1080]

    /// The Mac's chip, for example "Apple M5 Pro".
    static let chip: String = {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0)
        return String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }()

    /// An estimate from the chip's generation and tier. Measured on an M5 Pro with a 4K clip,
    /// a 3 s preview took 1.4 s at 720p and 2.6 s at 1080p.
    static func recommended(for chip: String) -> Int {
        guard let match = chip.firstMatch(of: /M(\d+)\s*(Pro|Max|Ultra)?/), let generation = Int(match.1) else { return 480 }
        let tier = match.2.map(String.init)
        if generation >= 3, tier == "Max" || tier == "Ultra" { return 1080 }
        return generation >= 3 || tier != nil ? 720 : 480
    }

    static var recommended: Int { recommended(for: chip) }

    /// The width to render so that the shorter side matches `shortSide`, never enlarging.
    static func width(shortSide: Int, sourceWidth: Int, sourceHeight: Int) -> Int {
        let short = min(sourceWidth, sourceHeight)
        guard short > 0 else { return shortSide * 16 / 9 }
        let width = sourceWidth * min(shortSide, short) / short
        return max(2, width - width % 2)
    }
}
