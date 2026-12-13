import SwiftUI

/// Appears at the top of the window when the app or FFmpeg has a newer version.
struct UpdateBanner: View {
    let model: AppModel
    @State private var hidden: Set<String> = []

    private var updates: UpdateCenter { model.updates }

    var body: some View {
        VStack(spacing: 6) {
            if updates.needsRelaunch {
                row(Text("The update is installed.")) {
                    Button("Restart Now") { AppUpdate.relaunch() }
                        .disabled(model.isExporting || model.batch.isRunning)
                }
            } else if let release = updates.appUpdate, !hidden.contains("app") {
                row(Text("Motion Extractor \(release.version) is available.")) {
                    if case .installingApp(let fraction) = updates.activity {
                        ProgressView(value: fraction).frame(width: 120)
                    } else {
                        Button("Install") { Task { await updates.installApp() } }
                        Button("What’s New") { NSWorkspace.shared.open(release.page) }
                        close("app")
                    }
                }
            }
            if let release = updates.ffmpegUpdate, !hidden.contains("ffmpeg") {
                row(Text("FFmpeg \(release.displayVersion) is available.")) {
                    if case .installingFFmpeg(let fraction) = updates.activity {
                        ProgressView(value: fraction).frame(width: 120)
                    } else if case .upgradingFFmpeg(let line) = updates.activity {
                        Text(line).font(.caption).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: 220)
                        ProgressView().controlSize(.small)
                    } else {
                        Button("Update") { Task { await updates.installFFmpeg() } }
                            .disabled(model.isExporting || model.batch.isRunning)
                            .help(updates.ffmpegHint)
                        close("ffmpeg")
                    }
                }
            }
        }
    }

    private func row(_ text: Text, @ViewBuilder actions: () -> some View) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill").foregroundStyle(.tint)
            text
            if let error = updates.errorMessage {
                Text(error).foregroundStyle(.red).lineLimit(2).help(error)
            }
            Spacer()
            actions()
        }
        .font(.callout)
        .padding(10)
        .glassEffect(in: .rect(cornerRadius: 14))
        .padding(.horizontal, 8)
        .padding(.top, 8)
    }

    private func close(_ key: String) -> some View {
        Button { hidden.insert(key) } label: { Image(systemName: "xmark") }
            .buttonStyle(.borderless)
            .help("Hide until the next start")
            .accessibilityLabel(Text("Hide until the next start"))
    }
}
