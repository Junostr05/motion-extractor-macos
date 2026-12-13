import SwiftUI

/// Knows which versions are installed and available, for the app and for FFmpeg.
@MainActor @Observable
final class UpdateCenter {
    enum Activity: Equatable {
        case idle, checking
        case installingFFmpeg(Double)
        case installingApp(Double)
    }

    private(set) var activity: Activity = .idle
    private(set) var ffmpegVersion: String?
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
        guard let latest = latestFFmpeg, let installed = ffmpegVersion,
              AppUpdate.isNewer(latest.version, than: installed) else { return nil }
        return latest
    }
    var isFFmpegReady: Bool { FFmpegTool.executableURL != nil }
    var isBusy: Bool { activity != .idle }

    var policy: UpdatePolicy {
        UserDefaults.standard.string(forKey: Pref.updatePolicy).flatMap(UpdatePolicy.init) ?? .off
    }

    func readInstalledVersion() async {
        ffmpegVersion = await FFmpegTool.installedVersion()
    }

    /// Startup: does nothing at all unless the user opted in.
    func checkAtLaunch() async {
        await readInstalledVersion()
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
        await readInstalledVersion()
        var failures: [String] = []
        do { appRelease = try await AppUpdate.latestRelease() }
        catch let error as Network.HTTPError where error.status == 404 { appRelease = nil }
        catch { failures.append(error.localizedDescription) }
        do { latestFFmpeg = try await FFmpegTool.latestRelease() }
        catch { failures.append(error.localizedDescription) }
        if failures.isEmpty { lastCheck = .now } else if !quietly { errorMessage = failures.joined(separator: "\n") }
        activity = .idle
    }

    /// Installs FFmpeg for the first time or replaces it with the newest release.
    @discardableResult
    func installFFmpeg() async -> Bool {
        guard activity == .idle else { return false }
        activity = .installingFFmpeg(0)
        errorMessage = nil
        defer { activity = .idle }
        do {
            let release = try await FFmpegTool.latestRelease()
            latestFFmpeg = release
            try await FFmpegTool.install(release) { [weak self] fraction in
                Task { @MainActor in
                    if case .installingFFmpeg = self?.activity { self?.activity = .installingFFmpeg(fraction) }
                }
            }
            ffmpegVersion = await FFmpegTool.installedVersion()
            return true
        } catch {
            errorMessage = error.localizedDescription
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
