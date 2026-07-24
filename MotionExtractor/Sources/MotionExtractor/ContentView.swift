import SwiftUI
import Combine
import UniformTypeIdentifiers

/// App version info, read from the bundle's Info.plist (the single source of truth).
enum AppInfo {
    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }
    static var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
    }
}

struct ContentView: View {
    @ObservedObject var model: ProcessingViewModel
    @StateObject private var batch = BatchProcessor()
    @State private var dropTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                SidebarView(model: model)
                    .frame(minWidth: 288, idealWidth: 312, maxWidth: 400)

                PreviewCanvasView(model: model)
                    .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
                    .padding(12)
            }
            .frame(maxHeight: .infinity)

            Divider()
            ActionBar(model: model)
        }
        .frame(minWidth: 940, minHeight: 600)
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            handleDrop(providers)
        }
        .alert("Processing Error", isPresented: $model.showError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "Unknown error.")
        }
        .sheet(isPresented: $model.showBatch) {
            BatchView(model: model, batch: batch)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            model.cleanupOnQuit()
        }
        .navigationTitle("Motion Extractor")
        .navigationSubtitle("v\(AppInfo.version)")
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            Task { @MainActor in model.acceptInput(url) }
        }
        return true
    }
}
