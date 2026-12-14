import Foundation

/// What the Export sheet produces.
enum ExportKind: String, CaseIterable, Identifiable {
    case video, gif, image
    var id: String { rawValue }
    var title: String {
        switch self {
        case .video: return L("Video")
        case .gif:   return L("GIF")
        case .image: return L("Still Image")
        }
    }
}

enum Encoder: String, CaseIterable, Identifiable {
    case softwareH264 = "H.264 (Software)"
    case hardwareH264 = "H.264 (Hardware)"
    case hardwareHEVC = "HEVC (Hardware)"
    case proRes       = "ProRes 422"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .softwareH264: return L("H.264 — plays everywhere")
        case .hardwareH264: return L("H.264 — fast (Media Engine)")
        case .hardwareHEVC: return L("HEVC — small files")
        case .proRes:       return L("ProRes 422 — for editing")
        }
    }

    var fileExtension: String { self == .proRes ? "mov" : "mp4" }

    func videoArgs(quality: Quality) -> [String] {
        switch self {
        case .softwareH264:
            return ["-c:v", "libx264", "-preset", quality.preset, "-crf", String(quality.crf),
                    "-pix_fmt", "yuv420p"]
        case .hardwareH264:
            return ["-c:v", "h264_videotoolbox", "-q:v", String(quality.videotoolboxQ),
                    "-pix_fmt", "yuv420p"]
        case .hardwareHEVC:
            return ["-c:v", "hevc_videotoolbox", "-q:v", String(quality.videotoolboxQ),
                    "-tag:v", "hvc1", "-pix_fmt", "yuv420p"]
        case .proRes:
            // Base M1 chips have no ProRes engine: let VideoToolbox encode in software there.
            return ["-c:v", "prores_videotoolbox", "-profile:v", "3", "-allow_sw", "1"]
        }
    }
}

enum Quality: String, CaseIterable, Identifiable {
    case high = "High Quality", standard = "Standard", small = "Smaller File", lossless = "Lossless"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .high:     return L("High")
        case .standard: return L("Standard")
        case .small:    return L("Small")
        case .lossless: return L("Lossless")
        }
    }
    var crf: Int {
        switch self {
        case .high: return 16
        case .standard: return 18
        case .small: return 23
        case .lossless: return 0
        }
    }
    var videotoolboxQ: Int {
        switch self {
        case .high: return 70
        case .standard: return 58
        case .small: return 45
        case .lossless: return 100
        }
    }
    var preset: String { self == .high ? "slow" : "medium" }
}

enum AudioMode: String, CaseIterable, Identifiable {
    case aac = "AAC", copy = "Copy", none = "None"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .aac:  return L("AAC")
        case .copy: return L("Original")
        case .none: return L("Off")
        }
    }
}

struct ExportOptions: Equatable {
    var kind: ExportKind = .video
    var encoder: Encoder = .softwareH264
    var quality: Quality = .standard
    var audio: AudioMode = .aac
    var scale: Double = 1
    /// 0 = keep the source frame rate.
    var fps: Double = 0

    var fileExtension: String {
        switch kind {
        case .video: return encoder.fileExtension
        case .gif:   return "gif"
        case .image: return "png"
        }
    }
}
