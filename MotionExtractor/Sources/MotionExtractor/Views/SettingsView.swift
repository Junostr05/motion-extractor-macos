import SwiftUI

struct SettingsView: View {
    let model: AppModel
    @AppStorage("settingsTab") private var tab = "preview"

    var body: some View {
        TabView(selection: $tab) {
            Tab("Preview", systemImage: "eye", value: "preview") { PreviewSettings(model: model) }
            Tab("Updates", systemImage: "arrow.triangle.2.circlepath", value: "updates") { UpdateSettings(model: model) }
        }
        .frame(width: 520)
    }
}

private struct PreviewSettings: View {
    @Bindable var model: AppModel
    @AppStorage(Pref.previewWidth) private var width = 640
    @AppStorage(Pref.previewSeconds) private var seconds = 3.0

    var body: some View {
        Form {
            Toggle("Live preview", isOn: $model.livePreview)
                .help("Renders a new preview after every change. Turn off to save energy")
            Picker("Preview size", selection: $width) {
                Text("Small").tag(480)
                Text("Medium").tag(640)
                Text("Large").tag(960)
            }
            .pickerStyle(.segmented)
            .help("Larger is sharper and takes longer. Exports are not affected")
            Picker("Preview length", selection: $seconds) {
                Text("2 s").tag(2.0)
                Text("3 s").tag(3.0)
                Text("5 s").tag(5.0)
            }
            .pickerStyle(.segmented)
            .help("Length of the looping preview. Trails need longer previews to build up")
        }
        .formStyle(.grouped)
        .frame(height: 190)
        .onChange(of: width) { model.refresh() }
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
