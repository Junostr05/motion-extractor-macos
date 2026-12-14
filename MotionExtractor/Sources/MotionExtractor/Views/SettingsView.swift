import SwiftUI

struct SettingsView: View {
    let model: AppModel
    @AppStorage("settingsTab") private var tab = "preview"

    var body: some View {
        TabView(selection: $tab) {
            Tab("General", systemImage: "gearshape", value: "preview") { GeneralSettings(model: model) }
            Tab("Updates", systemImage: "arrow.triangle.2.circlepath", value: "updates") { UpdateSettings(model: model) }
        }
        .frame(width: 520)
    }
}

private struct GeneralSettings: View {
    @Bindable var model: AppModel
    @AppStorage(Pref.previewHeight) private var height = PreviewQuality.recommended
    @AppStorage(Pref.previewSeconds) private var seconds = 3.0
    @State private var language = AppLanguage.current

    var body: some View {
        Form {
            Picker("Language", selection: $language) {
                ForEach(AppLanguage.allCases) { Text(verbatim: $0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .help("Language of the whole app. Applies after a restart")
            .onChange(of: language) { language.store(in: .standard) }
            if language != AppLanguage.current {
                LabeledContent("Restart to change the language") {
                    Button("Restart Now") { AppUpdate.relaunch() }
                        .disabled(model.isExporting || model.batch.isRunning)
                }
            }
            Toggle("Live preview", isOn: $model.livePreview)
                .help("Renders a new preview after every change. Turn off to save energy")
            PreviewQualityPicker(height: $height)
            Picker("Preview length", selection: $seconds) {
                Text("2 s").tag(2.0)
                Text("3 s").tag(3.0)
                Text("5 s").tag(5.0)
            }
            .pickerStyle(.segmented)
            .help("Length of the looping preview. Trails need longer previews to build up")
        }
        .formStyle(.grouped)
        .frame(height: language == AppLanguage.current ? 270 : 320)
        .onChange(of: height) { model.refresh() }
        .onChange(of: seconds) { model.refresh() }
    }
}

private struct UpdateSettings: View {
    let model: AppModel
    @AppStorage(Pref.updatePolicy) private var policy = UpdatePolicy.off

    private var updates: UpdateCenter { model.updates }
    private var busy: Bool { model.isExporting || model.batch.isRunning }

    var body: some View {
        Form {
            Section("At Startup") {
                UpdatePolicyPicker(policy: $policy)
            }
            Section("Installed") {
                LabeledContent("Motion Extractor") {
                    HStack {
                        Text(updates.appVersion)
                        if updates.needsRelaunch {
                            Button("Restart Now") { AppUpdate.relaunch() }.disabled(busy)
                        } else if let release = updates.appUpdate {
                            Button("Install \(release.version)") { Task { await updates.installApp() } }
                                .disabled(updates.isBusy)
                        }
                    }
                }
                LabeledContent("FFmpeg") {
                    HStack {
                        Text(updates.ffmpeg?.version ?? L("Not installed"))
                        if !updates.isFFmpegReady {
                            Button("Download") { Task { await updates.installFFmpeg() } }.disabled(updates.isBusy)
                        } else if let release = updates.ffmpegUpdate {
                            Button("Update to \(release.displayVersion)") { Task { await updates.installFFmpeg() } }
                                .disabled(updates.isBusy || busy)
                                .help(updates.ffmpegHint)
                        }
                    }
                }
                if let ffmpeg = updates.ffmpeg {
                    LabeledContent("FFmpeg Comes From") {
                        Text(updates.ffmpegOrigin).foregroundStyle(.secondary)
                    }
                    .help(ffmpeg.url.path)
                }
                switch updates.activity {
                case .installingApp(let fraction), .installingFFmpeg(let fraction):
                    ProgressView(value: fraction) { Text("Downloading…") }
                case .upgradingFFmpeg(let line):
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(line.isEmpty ? L("Updating with Homebrew…") : line).font(.caption).lineLimit(2)
                    }
                default:
                    EmptyView()
                }
            }
            Section {
                HStack {
                    if updates.activity == .checking {
                        ProgressView().controlSize(.small)
                        Text("Checking…")
                    } else if let error = updates.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    } else if let date = updates.lastCheck {
                        let current = updates.appUpdate == nil && updates.ffmpegUpdate == nil
                        Text(current ? "Everything is up to date (checked \(date.formatted(date: .omitted, time: .shortened)))."
                                     : "Updates are available.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Check Now") { Task { await updates.check() } }
                        .disabled(updates.isBusy)
                        .help("Asks GitHub and the FFmpeg server for the newest versions")
                }
            }
        }
        .formStyle(.grouped)
        .frame(height: 480)
        .task { await updates.rescan() }
    }
}
