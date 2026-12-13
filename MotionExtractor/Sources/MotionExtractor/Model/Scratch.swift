import Foundation

/// Temporary files of this run. One folder, removed on quit; leftovers of crashed runs are
/// removed on the next launch.
enum Scratch {
    private static let root = FileManager.default.temporaryDirectory
        .appending(path: "MotionExtractor", directoryHint: .isDirectory)
    static let directory = root.appending(path: String(ProcessInfo.processInfo.processIdentifier),
                                          directoryHint: .isDirectory)

    static func prepare() {
        let fm = FileManager.default
        for old in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
            if let pid = pid_t(old.lastPathComponent), kill(pid, 0) != 0 { try? fm.removeItem(at: old) }
        }
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    static func file(_ ext: String) -> URL {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: "\(UUID().uuidString).\(ext)")
    }

    static func remove(_ url: URL?) {
        if let url, url.path.hasPrefix(directory.path) { try? FileManager.default.removeItem(at: url) }
    }

    static func removeAll() { try? FileManager.default.removeItem(at: directory) }
}
