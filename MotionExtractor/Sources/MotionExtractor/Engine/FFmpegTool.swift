import Foundation
import CryptoKit

/// The single copy of ffmpeg the app uses, kept in Application Support and updated in place.
/// Builds come from ffmpeg.martin-riedl.de (static, Apple Silicon); every download is checked
/// against the published SHA-256 and its code signature before it replaces the old one.
enum FFmpegTool {
    static let host = "https://ffmpeg.martin-riedl.de"
    static let latestURL = URL(string: "\(host)/redirect/latest/macos/arm64/release/ffmpeg.zip")!

    static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "MotionExtractor/tools", directoryHint: .isDirectory)
    }
    static var installedURL: URL { directory.appending(path: "ffmpeg") }

    /// `MOTION_FFMPEG` lets development builds and tests use another binary.
    static var executableURL: URL? {
        let override = ProcessInfo.processInfo.environment["MOTION_FFMPEG"].map { URL(fileURLWithPath: $0) }
        let url = override ?? installedURL
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    struct Missing: LocalizedError {
        var errorDescription: String? { L("FFmpeg is not installed yet.") }
    }

    struct Release: Equatable, Sendable {
        let version: String
        let url: URL
    }

    enum InstallError: LocalizedError {
        case unavailable, checksum, signature, broken
        var errorDescription: String? {
            switch self {
            case .unavailable: return L("The FFmpeg download server could not be reached.")
            case .checksum:    return L("The downloaded FFmpeg did not match its checksum and was discarded.")
            case .signature:   return L("The downloaded FFmpeg has no valid code signature and was discarded.")
            case .broken:      return L("The downloaded FFmpeg does not run on this Mac.")
            }
        }
    }

    /// Asks the server which release is current: follows the redirect and fetches a single byte.
    static func latestRelease() async throws -> Release {
        var request = URLRequest(url: latestURL, timeoutInterval: 20)
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        let (_, response) = try await Network.session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let url = http.url, url.scheme == "https",
              let version = version(inPath: url.path) else { throw InstallError.unavailable }
        return Release(version: version, url: url)
    }

    /// ".../macos/arm64/1795207104_9.1/ffmpeg.zip" → "9.1"
    static func version(inPath path: String) -> String? {
        let parts = path.split(separator: "/")
        guard parts.count >= 2, let underscore = parts[parts.count - 2].firstIndex(of: "_") else { return nil }
        let version = parts[parts.count - 2][parts[parts.count - 2].index(after: underscore)...]
        return version.isEmpty ? nil : String(version)
    }

    static func installedVersion() async -> String? {
        guard let binary = executableURL, let result = try? await capture(binary, ["-version"]), result.status == 0 else { return nil }
        return parseVersion(result.text)
    }

    static func parseVersion(_ text: String) -> String? {
        guard let match = text.firstMatch(of: /ffmpeg version n?([0-9][0-9.]*)/) else { return nil }
        return String(match.1)
    }

    static func install(_ release: Release, progress: @escaping @Sendable (Double) -> Void) async throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appending(path: "ffmpeg-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        let zip = work.appending(path: "ffmpeg.zip")
        try await Network.download(release.url, to: zip, progress: progress)
        let (sumData, _) = try await Network.get(release.url.appendingPathExtension("sha256"))
        let expected = String(decoding: sumData, as: UTF8.self).split(separator: " ").first.map(String.init)
        guard let expected, try sha256(of: zip) == expected.lowercased() else { throw InstallError.checksum }

        let unzipped = work.appending(path: "unzipped", directoryHint: .isDirectory)
        _ = try await capture(URL(fileURLWithPath: "/usr/bin/ditto"), ["-x", "-k", zip.path, unzipped.path])
        let binary = unzipped.appending(path: "ffmpeg")
        let signature = try await capture(URL(fileURLWithPath: "/usr/bin/codesign"), ["--verify", "--strict", binary.path])
        guard signature.status == 0 else { throw InstallError.signature }
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
        guard try await capture(binary, ["-version"]).status == 0 else { throw InstallError.broken }

        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        if fm.fileExists(atPath: installedURL.path) {
            _ = try fm.replaceItemAt(installedURL, withItemAt: binary)
        } else {
            try fm.moveItem(at: binary, to: installedURL)
        }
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
        try process.run()
        return await Task.detached {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: data, as: UTF8.self))
        }.value
    }
}
