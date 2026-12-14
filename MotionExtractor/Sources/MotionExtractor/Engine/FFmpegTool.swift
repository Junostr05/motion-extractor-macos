import Foundation
import CryptoKit

/// Finds the ffmpeg to use and keeps it current. A usable installation that is already on the
/// Mac wins; only without one does the app download its own copy into Application Support
/// (static Apple-Silicon build from ffmpeg.martin-riedl.de, checksum and signature verified).
enum FFmpegTool {
    static let host = "https://ffmpeg.martin-riedl.de"
    static let latestURL = URL(string: "\(host)/redirect/latest/macos/arm64/release/ffmpeg.zip")!

    static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "MotionExtractor/tools", directoryHint: .isDirectory)
    }
    static var managedURL: URL { directory.appending(path: "ffmpeg") }

    /// Where package managers put ffmpeg on an Apple-Silicon Mac.
    /// `MOTION_NO_SYSTEM_FFMPEG` behaves like a Mac without any, to try the download path.
    static var systemPaths: [String] {
        ProcessInfo.processInfo.environment["MOTION_NO_SYSTEM_FFMPEG"] != nil
            ? [] : ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/opt/local/bin/ffmpeg"]
    }

    enum Source: Equatable, Sendable {
        /// Downloaded and owned by this app.
        case managed
        /// Installed with Homebrew; `brew upgrade` can update it.
        case homebrew(formula: String, keg: String)
        /// Installed some other way; the app uses it but cannot update it.
        case other
    }

    struct Installation: Equatable, Sendable {
        let url: URL
        let version: String
        let source: Source
        /// Whether decoded frames can be shrunk on the GPU (`scale_vt`).
        var scalesOnGPU = false
    }

    private static let cache = Cache()

    /// The installation in use, looked up once. `MOTION_FFMPEG` overrides it for tests.
    static var installation: Installation? { cache.value { locate() } }

    static var executableURL: URL? { installation?.url }

    /// Looks again, after something was installed, updated or removed.
    @discardableResult
    static func rescan() -> Installation? {
        cache.clear()
        return installation
    }

    private static func locate() -> Installation? {
        if let override = ProcessInfo.processInfo.environment["MOTION_FFMPEG"] {
            return inspect(URL(fileURLWithPath: override))
        }
        for path in systemPaths {
            if let found = inspect(URL(fileURLWithPath: path)) {
                // Never keep a second copy that nothing uses.
                try? FileManager.default.removeItem(at: directory.deletingLastPathComponent())
                return found
            }
        }
        return inspect(managedURL)
    }

    /// Encoders and filters the effects and export formats rely on.
    static let requiredEncoders = ["libx264", "h264_videotoolbox", "hevc_videotoolbox", "prores_videotoolbox", "aac", "png", "gif"]
    static let requiredFilters = ["tmix", "blend", "lagfun", "pseudocolor", "edgedetect", "sendcmd", "crop", "hqdn3d", "gblur",
                                  "colorchannelmixer", "lutyuv", "eq", "hue", "negate", "palettegen", "paletteuse"]

    /// The installation at `url`, or nil if it is missing, too old or lacks something needed.
    static func inspect(_ url: URL) -> Installation? {
        guard FileManager.default.isExecutableFile(atPath: url.path),
              let banner = run(url, ["-hide_banner", "-version"]), let version = parseVersion(banner),
              (Int(version.prefix(while: \.isNumber)) ?? 0) >= 6,
              let encoders = run(url, ["-hide_banner", "-encoders"]),
              let filters = run(url, ["-hide_banner", "-filters"]),
              names(in: encoders).isSuperset(of: requiredEncoders),
              names(in: filters).isSuperset(of: requiredFilters) else { return nil }
        return Installation(url: url, version: version, source: source(of: url),
                            scalesOnGPU: names(in: filters).contains("scale_vt"))
    }

    /// The second column of ffmpeg's `-encoders` / `-filters` tables.
    static func names(in table: String) -> Set<String> {
        Set(table.split(separator: "\n").compactMap { line in
            let columns = line.split(separator: " ", maxSplits: 2)
            return columns.count > 1 ? String(columns[1]) : nil
        })
    }

    static func source(of url: URL) -> Source {
        if url.standardizedFileURL == managedURL.standardizedFileURL { return .managed }
        // Homebrew links bin/ffmpeg to Cellar/<formula>/<version>/bin/ffmpeg.
        let parts = url.resolvingSymlinksInPath().pathComponents
        if let cellar = parts.firstIndex(of: "Cellar"), parts.count > cellar + 2 {
            return .homebrew(formula: parts[cellar + 1], keg: parts[cellar + 2])
        }
        return .other
    }

    static func parseVersion(_ text: String) -> String? {
        guard let match = text.firstMatch(of: /ffmpeg version n?([0-9][0-9.]*)/) else { return nil }
        return String(match.1)
    }

    private static func run(_ executable: URL, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }

    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Installation??
        func value(_ make: () -> Installation?) -> Installation? {
            lock.lock(); defer { lock.unlock() }
            if let stored { return stored }
            let new = make()
            stored = .some(new)
            return new
        }
        func clear() {
            lock.lock(); defer { lock.unlock() }
            stored = nil
        }
    }

    // MARK: - Versions

    struct Missing: LocalizedError {
        var errorDescription: String? { L("FFmpeg is not installed yet.") }
    }

    struct Release: Equatable, Sendable {
        let version: String
        /// Download for the managed copy; nil when Homebrew does the installing.
        var url: URL?
        /// Without Homebrew's packaging revision ("9.1_1" → "9.1").
        var displayVersion: String { String(version.prefix { $0 != "_" }) }
    }

    enum InstallError: LocalizedError {
        case unavailable, checksum, signature, broken, homebrew(String)
        var errorDescription: String? {
            switch self {
            case .unavailable: return L("The FFmpeg download server could not be reached.")
            case .checksum:    return L("The downloaded FFmpeg did not match its checksum and was discarded.")
            case .signature:   return L("The downloaded FFmpeg has no valid code signature and was discarded.")
            case .broken:      return L("The downloaded FFmpeg does not run on this Mac.")
            case .homebrew(let log): return L("Homebrew could not update FFmpeg.") + "\n" + log
            }
        }
    }

    /// The newest version available for this installation; nil if the app cannot tell.
    static func latestRelease(for source: Source?) async throws -> Release? {
        switch source {
        case nil, .managed: return try await latestBuild()
        case .homebrew(let formula, _): return try await latestFormula(formula)
        case .other: return nil
        }
    }

    /// Whether `release` is newer than what is installed.
    static func isUpdate(_ release: Release, for installation: Installation) -> Bool {
        if case .homebrew(_, let keg) = installation.source { return AppUpdate.isNewer(release.version, than: keg) }
        return AppUpdate.isNewer(release.version, than: installation.version)
    }

    /// Asks the build server which release is current: follows the redirect, fetches a single byte.
    static func latestBuild() async throws -> Release {
        var request = URLRequest(url: latestURL, timeoutInterval: 20)
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        let (_, response) = try await Network.session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let url = http.url, url.scheme == "https",
              let version = version(inPath: url.path) else { throw InstallError.unavailable }
        return Release(version: version, url: url)
    }

    /// Homebrew's public formula list. Formulae from third-party taps are not in it.
    static func latestFormula(_ formula: String) async throws -> Release? {
        guard let url = URL(string: "https://formulae.brew.sh/api/formula/\(formula).json") else { return nil }
        do {
            let (data, _) = try await Network.get(url)
            return try parseFormula(data)
        } catch let error as Network.HTTPError where error.status == 404 {
            return nil
        }
    }

    static func parseFormula(_ data: Data) throws -> Release {
        struct Formula: Decodable {
            struct Versions: Decodable { let stable: String }
            let versions: Versions
            let revision: Int?
        }
        let formula = try JSONDecoder().decode(Formula.self, from: data)
        let revision = formula.revision ?? 0
        return Release(version: formula.versions.stable + (revision > 0 ? "_\(revision)" : ""))
    }

    /// ".../macos/arm64/1795207104_9.1/ffmpeg.zip" → "9.1"
    static func version(inPath path: String) -> String? {
        let parts = path.split(separator: "/")
        guard parts.count >= 2, let underscore = parts[parts.count - 2].firstIndex(of: "_") else { return nil }
        let version = parts[parts.count - 2][parts[parts.count - 2].index(after: underscore)...]
        return version.isEmpty ? nil : String(version)
    }

    // MARK: - Installing

    /// `brew upgrade` for the formula, then removes the superseded version.
    static func upgradeWithHomebrew(_ formula: String, output: @escaping @Sendable (String) -> Void) async throws {
        guard let brew = installation?.url.deletingLastPathComponent().appending(path: "brew"),
              FileManager.default.isExecutableFile(atPath: brew.path) else {
            throw InstallError.homebrew(L("The brew command was not found."))
        }
        @Sendable func runBrew(_ arguments: [String]) async throws -> (status: Int32, log: [String]) {
            let process = Process()
            process.executableURL = brew
            process.arguments = arguments
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = "\(brew.deletingLastPathComponent().path):/usr/bin:/bin:/usr/sbin:/sbin"
            environment["HOMEBREW_NO_ENV_HINTS"] = "1"
            environment["HOMEBREW_NO_ASK"] = "1"
            process.environment = environment
            process.standardInput = FileHandle.nullDevice
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            let (exit, finished) = AsyncStream.makeStream(of: Int32.self)
            process.terminationHandler = {
                finished.yield($0.terminationStatus)
                finished.finish()
            }
            try process.run()
            var log: [String] = []
            for try await line in pipe.fileHandleForReading.bytes.lines {
                log.append(line)
                output(line)
            }
            var status: Int32 = -1
            for await value in exit { status = value }
            return (status, log)
        }

        let upgrade = try await runBrew(["upgrade", formula])
        guard upgrade.status == 0 else { throw InstallError.homebrew(upgrade.log.suffix(4).joined(separator: "\n")) }
        // Remove the superseded versions of exactly what this upgrade replaced.
        _ = try await runBrew(["cleanup"] + upgradedFormulae(in: upgrade.log, requested: formula))
        rescan()
    }

    /// The requested formula plus every "name 1.0 -> 1.1" line Homebrew printed.
    static func upgradedFormulae(in log: [String], requested: String) -> [String] {
        let others = log.compactMap { line in
            line.firstMatch(of: /^\s*([a-z0-9][a-z0-9@+._\/-]*)\s+\S+\s+->\s+\S+/).map { String($0.1) }
        }
        return Set(others + [requested]).sorted()
    }

    /// Downloads the managed copy, or replaces it with `release`.
    static func install(_ release: Release, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard let source = release.url else { throw InstallError.unavailable }
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appending(path: "ffmpeg-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        let zip = work.appending(path: "ffmpeg.zip")
        try await Network.download(source, to: zip, progress: progress)
        let (sumData, _) = try await Network.get(source.appendingPathExtension("sha256"))
        let expected = String(decoding: sumData, as: UTF8.self).split(separator: " ").first.map(String.init)
        guard let expected, try sha256(of: zip) == expected.lowercased() else { throw InstallError.checksum }

        let unzipped = work.appending(path: "unzipped", directoryHint: .isDirectory)
        _ = try await capture(URL(fileURLWithPath: "/usr/bin/ditto"), ["-x", "-k", zip.path, unzipped.path])
        let binary = unzipped.appending(path: "ffmpeg")
        let signature = try await capture(URL(fileURLWithPath: "/usr/bin/codesign"), ["--verify", "--strict", binary.path])
        guard signature.status == 0 else { throw InstallError.signature }
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
        guard inspect(binary) != nil else { throw InstallError.broken }

        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        if fm.fileExists(atPath: managedURL.path) {
            _ = try fm.replaceItemAt(managedURL, withItemAt: binary)
        } else {
            try fm.moveItem(at: binary, to: managedURL)
        }
        rescan()
    }

    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func capture(_ executable: URL, _ arguments: [String]) async throws -> (status: Int32, text: String) {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        // Not `waitUntilExit`: on a pool thread it can miss the exit and never return.
        let (exit, finished) = AsyncStream.makeStream(of: Int32.self)
        process.terminationHandler = {
            finished.yield($0.terminationStatus)
            finished.finish()
        }
        try process.run()
        let data = await Task.detached { pipe.fileHandleForReading.readDataToEndOfFile() }.value
        var status: Int32 = -1
        for await value in exit { status = value }
        return (status, String(decoding: data, as: UTF8.self))
    }
}
