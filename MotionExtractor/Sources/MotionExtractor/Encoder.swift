import Foundation

/// How to handle the source audio track in the output.
enum AudioMode: String, CaseIterable, Identifiable {
    case aac  = "AAC"
    case copy = "Copy"
    case none = "None"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .aac:  return "Re-encode (AAC)"
        case .copy: return "Copy original"
        case .none: return "No audio"
        }
    }
}

/// Video encoder choices. Software libx264 is the most compatible and supports true CRF /
/// lossless. The VideoToolbox encoders are hardware-accelerated on Apple Silicon — much faster,
/// using constant-quality `-q:v` instead of CRF. ProRes is an intermediate codec for editing.
enum Encoder: String, CaseIterable, Identifiable {
    case softwareH264 = "H.264 (Software)"
    case hardwareH264 = "H.264 (Hardware)"
    case hardwareHEVC = "HEVC (Hardware)"
    case proRes       = "ProRes 422"

    var id: String { rawValue }

    /// Menu label: the name plus a short tag on what sets it apart.
    var menuLabel: String {
        switch self {
        case .softwareH264: return "H.264 (Software) · compatible"
        case .hardwareH264: return "H.264 (Hardware) · very fast"
        case .hardwareHEVC: return "HEVC (Hardware) · smaller files"
        case .proRes:       return "ProRes 422 · for editing"
        }
    }

    var summary: String {
        switch self {
        case .softwareH264:
            return "libx264 — most compatible, honors the quality/CRF preset (incl. Lossless)."
        case .hardwareH264:
            return "h264_videotoolbox — hardware-accelerated, much faster. Quality preset maps to -q:v."
        case .hardwareHEVC:
            return "hevc_videotoolbox — hardware H.265, smaller files. Tagged hvc1 for Apple players."
        case .proRes:
            return "prores_videotoolbox 422 — editing-friendly intermediate. Large files; quality preset ignored."
        }
    }

    /// Whether this encoder honors the CRF-based quality presets (software only).
    var usesCRF: Bool { self == .softwareH264 }

    /// Preferred container extension for default output filenames.
    var fileExtension: String {
        self == .proRes ? "mov" : "mp4"
    }

    /// The `-c:v …` argument group for this encoder at the given quality.
    func videoArgs(quality: Quality) -> [String] {
        switch self {
        case .softwareH264:
            return ["-c:v", "libx264",
                    "-preset", quality.preset,
                    "-crf", String(quality.crf),
                    "-pix_fmt", "yuv420p"]
        case .hardwareH264:
            return ["-c:v", "h264_videotoolbox",
                    "-q:v", String(quality.videotoolboxQ),
                    "-pix_fmt", "yuv420p"]
        case .hardwareHEVC:
            return ["-c:v", "hevc_videotoolbox",
                    "-q:v", String(quality.videotoolboxQ),
                    "-tag:v", "hvc1",
                    "-pix_fmt", "yuv420p"]
        case .proRes:
            return ["-c:v", "prores_videotoolbox",
                    "-profile:v", "3"]   // 3 = ProRes 422; pixel format chosen by ffmpeg
        }
    }
}
