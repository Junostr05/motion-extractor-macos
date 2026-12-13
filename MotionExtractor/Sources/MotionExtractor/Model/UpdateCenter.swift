import SwiftUI

/// Knows which versions are installed and available, for the app and for FFmpeg.
@MainActor @Observable
final class UpdateCenter {
    enum Activity: Equatable {
        case idle, checking
        case installingFFmpeg(Double)
        /// The last line Homebrew printed.
        case upgradingFFmpeg(String)
        case installingApp(Double)
    }

    private(set) var activity: Activity = .idle
    private(set) var ffmpeg: FFmpegTool.Installation? = FFmpegTool.installation
    private(set) var latestFFmpeg: FFmpegTool.Release?
    private(set) var appRelease: AppUpdate.Release?
    /// The app was replaced on disk and only needs a restart.
    private(set) var needsRelaunch = false
    private(set) var lastCheck: Date?
    var errorMessage: String?

    let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    var appUpdate: AppUpdate.Release? {
        appRelease.flatMap { AppUpdate.isNewer($0.version, than: appVersion) ? $0 : nil }
    }
    var ffmpegUpdate: FFmpegTool.Release? {
        guard let latest = latestFFmpeg, let ffmpeg, FFmpegTool.isUpdate(latest, for: ffmpeg) else { return nil }
        return latest
    }
    var isFFmpegReady: Bool { ffmpeg != nil }
    var isBusy: Bool { activity != .idle }

    var policy: UpdatePolicy {
        UserDefaults.standard.string(forKey: Pref.updatePolicy).flatMap(UpdatePolicy.init) ?? .off
    }

    /// Where the FFmpeg in use comes from, in words.
    var ffmpegOrigin: String {
        switch ffmpeg?.source {
        case .managed:  return L("Downloaded by this app")
        case .homebrew: return L("Already installed (Homebrew)")
        case .other:    return L("Already installed; update it where you got it")
        case nil:       return L("Not installed")
        }
    }

    var ffmpegHint: String {
        if case .homebrew(let formula, _) = ffmpeg?.source { return L("Runs “brew upgrade \(formula)”. Homebrew may update related packages too") }
        return L("Downloads the new version and replaces the old one")
    }

    /// False if there is no FFmpeg, also when it was uninstalled while the app was running.
    func confirmFFmpeg() -> Bool {
        if let url = ffmpeg?.url, !FileManager.default.isExecutableFile(atPath: url.path) {
            ffmpeg = FFmpegTool.rescan()
        }
        return isFFmpegReady
    }

    /// Looks at what is on this Mac right now (no network).
    func rescan() async {
        ffmpeg = await Task.detached { FFmpegTool.rescan() }.value
    }

    /// Startup: nothing goes online unless the user opted in.
    func checkAtLaunch() async {
        guard UserDefaults.standard.bool(forKey: Pref.welcomed), policy != .off else { return }
        await check(quietly: true)
        guard policy == .automatic else { return }
        if ffmpegUpdate != nil { await installFFmpeg() }
        if appUpdate != nil { await installApp() }
    }

    func check(quietly: Bool = false) async {
        guard activity == .idle else { return }
        activity = .checking
        errorMessage = nil
        await rescan()
        var failures: [String] = []
        do { appRelease = try await AppUpdate.latestRelease() }
        catch let error as Network.HTTPError where error.status == 404 { appRelease = nil }
        catch { failures.append(error.localizedDescription) }
        do { latestFFmpeg = try await FFmpegTool.latestRelease(for: ffmpeg?.source) }
        catch { failures.append(error.localizedDescription) }
        if failures.isEmpty { lastCheck = .now } else if !quietly { errorMessage = failures.joined(separator: "\n") }
        activity = .idle
    }

    /// Downloads FFmpeg if there is none, otherwise updates the one in use the way it was installed.
    @discardableResult
    func installFFmpeg() async -> Bool {
        guard activity == .idle else { return false }
        activity = .installingFFmpeg(0)
        errorMessage = nil
        defer { activity = .idle }
        do {
            await rescan()
            if case .homebrew(let formula, _) = ffmpeg?.source {
                activity = .upgradingFFmpeg("")
                try await FFmpegTool.upgradeWithHomebrew(formula) { line in
                    Task { @MainActor in
                        if case .upgradingFFmpeg = self.activity { self.activity = .upgradingFFmpeg(line) }
                    }
                }
            } else {
                let release = try await FFmpegTool.latestBuild()
                latestFFmpeg = release
                try await FFmpegTool.install(release) { fraction in
                    Task { @MainActor in
                        if case .installingFFmpeg = self.activity { self.activity = .installingFFmpeg(fraction) }
                    }
                }
            }
            await rescan()
            return ffmpeg != nil
        } catch {
            errorMessage = error.localizedDescription
            await rescan()
            return false
        }
    }

    func installApp() async {
        guard activity == .idle, let release = appUpdate else { return }
        activity = .installingApp(0)
        errorMessage = nil
        defer { activity = .idle }
        do {
            try await AppUpdate.install(release) { [weak self] fraction in
                Task { @MainActor in
                    if case .installingApp = self?.activity { self?.activity = .installingApp(fraction) }
                }
            }
            needsRelaunch = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
