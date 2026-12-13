import SwiftUI

/// First start: explains what gets downloaded and asks before anything goes online.
struct WelcomeSheet: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var policy: UpdatePolicy
    @State private var previewHeight: Int

    init(model: AppModel) {
        self.model = model
        _policy = State(initialValue: UserDefaults.standard.bool(forKey: Pref.welcomed) ? model.updates.policy : .notify)
        _previewHeight = State(initialValue: model.previewHeight)
    }

    private var updates: UpdateCenter { model.updates }
    private var installing: Bool { if case .installingFFmpeg = updates.activity { true } else { false } }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Welcome to Motion Extractor").font(.title2.bold())
                Text("A few things to set before you start.").foregroundStyle(.secondary)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Video engine FFmpeg", systemImage: "film").font(.headline)
                    if let ffmpeg = updates.ffmpeg {
                        Label("Found FFmpeg \(ffmpeg.version) – it will be used, nothing is downloaded.", systemImage: "checkmark.circle.fill")
                            .fixedSize(horizontal: false, vertical: true)
                        Text(updates.ffmpegOrigin).font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Reading and rendering videos needs FFmpeg (about 30 MB). It is downloaded once from ffmpeg.martin-riedl.de, checked, and kept in your Library. Without it no video can be opened.")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Updates", systemImage: "arrow.triangle.2.circlepath").font(.headline)
                    UpdatePolicyPicker(policy: $policy)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Live Preview", systemImage: "play.rectangle").font(.headline)
                    PreviewQualityPicker(height: $previewHeight)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
            }

            if case .installingFFmpeg(let fraction) = updates.activity {
                ProgressView(value: fraction) { Text("Downloading FFmpeg…") }
            }
            if let error = updates.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button("Not Now") {
                    // Someone who already chose keeps that choice.
                    finish(policy: UserDefaults.standard.bool(forKey: Pref.welcomed) ? updates.policy : .off)
                }
                    .help("Nothing is downloaded. You can set this up later")
                    .disabled(installing)
                Spacer()
                Button(updates.isFFmpegReady ? "Continue" : "Download and Continue") {
                    Task {
                        save(policy)
                        if !updates.isFFmpegReady, await !updates.installFFmpeg() { return }
                        finish(policy: policy)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(updates.isBusy)
            }
        }
        .padding(22)
        .frame(width: 500)
        .interactiveDismissDisabled()
    }

    private func save(_ policy: UpdatePolicy) {
        UserDefaults.standard.set(policy.rawValue, forKey: Pref.updatePolicy)
    }

    private func finish(policy: UpdatePolicy) {
        save(policy)
        UserDefaults.standard.set(previewHeight, forKey: Pref.previewHeight)
        UserDefaults.standard.set(true, forKey: Pref.welcomed)
        model.refresh()
        dismiss()
        if policy != .off { Task { await updates.check(quietly: true) } }
    }
}

struct UpdatePolicyPicker: View {
    @Binding var policy: UpdatePolicy

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("At startup", selection: $policy) {
                Text("Check and tell me").tag(UpdatePolicy.notify)
                Text("Check and install automatically").tag(UpdatePolicy.automatic)
                Text("Don’t check").tag(UpdatePolicy.off)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            Text(explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var explanation: LocalizedStringKey {
        switch policy {
        case .notify:
            return "At each start the app asks GitHub and the FFmpeg server for the newest versions. You decide whether to install. No personal data is sent."
        case .automatic:
            return "New versions are installed at startup, without asking again. FFmpeg from Homebrew is updated with “brew upgrade”. An app update takes effect after a restart."
        case .off:
            return "Nothing goes online at startup. You will not learn about fixes unless you choose “Check for Updates…” in the app menu."
        }
    }
}

/// Used by the first-start sheet and the settings.
struct PreviewQualityPicker: View {
    @Binding var height: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Preview resolution", selection: $height) {
                ForEach(PreviewQuality.choices, id: \.self) { Text(verbatim: "\($0)p").tag($0) }
            }
            .pickerStyle(.segmented)
            .help("Resolution of the looping preview. Exports always use full quality")
            Text("Recommended for your \(PreviewQuality.chip): \(String(PreviewQuality.recommended))p. Higher is sharper but takes longer after each change; exports are not affected.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
