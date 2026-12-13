import AppKit

/// Looks for a newer release of the app on GitHub and installs it.
enum AppUpdate {
    static let repository = "Junostr/JS-Motion-Extractor-inspired-by-Posy-"
    static let releasesPage = URL(string: "https://github.com/\(repository)/releases/latest")!

    struct Release: Equatable, Sendable {
        let version: String
        let notes: String
        let page: URL
        let dmg: URL?
        /// SHA-256 of the DMG as published by GitHub.
        let sha256: String?
    }

    static func latestRelease() async throws -> Release {
        let feed = ProcessInfo.processInfo.environment["MOTION_UPDATE_FEED"]
            ?? "https://api.github.com/repos/\(repository)/releases/latest"
        let (data, _) = try await Network.get(URL(string: feed)!)
        return try parse(data)
    }

    static func parse(_ data: Data) throws -> Release {
        struct Payload: Decodable {
            struct Asset: Decodable {
                let name: String
                let browser_download_url: URL
                let digest: String?
            }
            let tag_name: String
            let body: String?
            let html_url: URL
            let assets: [Asset]
        }
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        let dmg = payload.assets.first { $0.name.hasSuffix(".dmg") }
        return Release(version: payload.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV")),
                       notes: payload.body ?? "",
                       page: payload.html_url,
                       dmg: dmg?.browser_download_url,
                       sha256: dmg?.digest.flatMap { $0.hasPrefix("sha256:") ? String($0.dropFirst(7)) : nil })
    }

    /// Numeric comparison: "1.10" is newer than "1.9", "2.0" equals "2".
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ s: String) -> [Int] { s.split(whereSeparator: { $0 == "." || $0 == "_" }).map { Int($0.prefix(while: \.isNumber)) ?? 0 } }
        let a = parts(candidate), b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    struct InstallError: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
    }

    /// Downloads the DMG, verifies it and puts the new app where the running one is.
    static func install(_ release: Release, over target: URL = Bundle.main.bundleURL,
                        identifier: String? = Bundle.main.bundleIdentifier,
                        progress: @escaping @Sendable (Double) -> Void) async throws {
        guard target.pathExtension == "app",
              FileManager.default.isWritableFile(atPath: target.deletingLastPathComponent().path) else {
            throw InstallError(reason: L("This copy of the app cannot replace itself. Download the new version from GitHub."))
        }
        guard let dmg = release.dmg, let expected = release.sha256 else {
            throw InstallError(reason: L("This release has no verifiable download. Get it from GitHub."))
        }

        let fm = FileManager.default
        let work = fm.temporaryDirectory.appending(path: "update-\(UUID().uuidString)", directoryHint: .isDirectory)
        let mount = work.appending(path: "volume", directoryHint: .isDirectory)
        try fm.createDirectory(at: mount, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        let image = work.appending(path: "update.dmg")
        try await Network.download(dmg, to: image, progress: progress)
        guard try FFmpegTool.sha256(of: image) == expected.lowercased() else {
            throw InstallError(reason: L("The download did not match its checksum and was discarded."))
        }

        let hdiutil = URL(fileURLWithPath: "/usr/bin/hdiutil")
        let attach = try await FFmpegTool.capture(hdiutil, ["attach", "-nobrowse", "-readonly", "-mountpoint", mount.path, image.path])
        guard attach.status == 0 else { throw InstallError(reason: L("The disk image could not be opened.")) }

        do {
            let source = mount.appending(path: "MotionExtractor.app")
            let plist = NSDictionary(contentsOf: source.appending(path: "Contents/Info.plist"))
            guard let identifier, plist?["CFBundleIdentifier"] as? String == identifier else {
                throw InstallError(reason: L("The disk image does not contain Motion Extractor."))
            }
            let staged = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                    appropriateFor: target, create: true).appending(path: target.lastPathComponent)
            try fm.copyItem(at: source, to: staged)
            _ = try fm.replaceItemAt(target, withItemAt: staged)
            try? fm.removeItem(at: staged.deletingLastPathComponent())
        } catch {
            _ = try? await FFmpegTool.capture(hdiutil, ["detach", mount.path, "-force"])
            throw error
        }
        _ = try? await FFmpegTool.capture(hdiutil, ["detach", mount.path, "-force"])
    }

    /// Starts the freshly installed copy once this one has quit.
    @MainActor
    static func relaunch() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\"",
                             "sh", String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        try? process.run()
        NSApp.terminate(nil)
    }
}
