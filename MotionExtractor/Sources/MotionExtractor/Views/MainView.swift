import SwiftUI
import UniformTypeIdentifiers

struct MainView: View {
    @Bindable var model: AppModel
    @Environment(\.undoManager) private var undoManager
    @State private var dropTargeted = false
    @State private var columns = NavigationSplitViewVisibility.automatic

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 320)
        } detail: {
            detail
                .inspector(isPresented: $model.showInspector) {
                    InspectorView(model: model)
                        .inspectorColumnWidth(min: 260, ideal: 290, max: 360)
                }
                .toolbar { toolbar }
        }
        .navigationTitle(model.input?.lastPathComponent ?? "Motion Extractor")
        .navigationSubtitle(subtitle)
        .dropDestination(for: URL.self) { urls, _ in
            model.receive(urls)
            return true
        } isTargeted: { dropTargeted = $0 }
        .overlay {
            if dropTargeted {
                ContainerRelativeShape()
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .padding(2)
                    .allowsHitTesting(false)
            }
        }
        .sheet(isPresented: $model.showWelcome, onDismiss: model.offerTour) { WelcomeSheet(model: model) }
        .sheet(isPresented: $model.showTourPages) { TourSheet(model: model) }
        .sheet(isPresented: $model.showLanguage, onDismiss: model.continueFirstStart) { LanguageSheet(model: model) }
        .task { model.offerTour() }
        .environment(model)
        .onChange(of: model.tourStep) { _, step in
            if step != nil { columns = .all }
        }
        .sheet(isPresented: $model.showExportSheet) { ExportSheet(model: model) }
        .sheet(isPresented: $model.showBatch) { BatchSheet(model: model) }
        .alert("Something went wrong", isPresented: Binding(get: { model.alertMessage != nil },
                                                             set: { if !$0 { model.alertMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.alertMessage ?? "")
        }
        .onChange(of: undoManager, initial: true) { model.undoManager = undoManager }
    }

    private var subtitle: String {
        guard let info = model.info else { return "" }
        var parts = ["\(info.width) × \(info.height)"]
        if info.fps > 0 { parts.append("\(info.fps.formatted(.number.precision(.fractionLength(0...2)))) fps") }
        parts.append(timecode(info.duration))
        return parts.joined(separator: " · ")
    }

    private var detail: some View {
        VStack(spacing: 0) {
            UpdateBanner(model: model)
            if model.helpMode { HelpModeBar(model: model) }
            CanvasView(model: model)
                .coachMark(.preview, model, arrow: .bottom, anchor: .point(.center))
            if model.export != nil { ExportStatusBar(model: model) }
            if model.input != nil {
                Divider()
                TimelineBar(model: model)
                    .coachMark(.timeline, model, arrow: .bottom)
            }
        }
        .frame(minWidth: 380)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button { model.chooseInput() } label: { Label("Open", systemImage: "folder") }
                .help("Open a video (⌘O)")
                .coachMark(.open, model)
        }
        ToolbarItem(placement: .principal) {
            Picker("Preview Shows", selection: $model.viewMode) {
                Text("Effect").tag(AppModel.ViewMode.effect)
                Text("Original").tag(AppModel.ViewMode.original)
                Text("Compare").tag(AppModel.ViewMode.compare)
            }
            .pickerStyle(.segmented)
            .disabled(model.input == nil)
            .help("Switch between the result, the source and a before/after wipe (⌘1–3)")
            .coachMark(.viewSwitch, model)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                model.viewMode = .effect
                model.refresh(fullQuality: true)
            } label: {
                Label("Full-Quality Preview", systemImage: "sparkles.tv")
            }
            .disabled(model.input == nil)
            .help("Render 5 s in full resolution from the playhead (⌘R)")
            .coachMark(.fullPreview, model)

            Button { model.showBatch = true } label: { Label("Batch Export", systemImage: "square.stack.3d.up") }
                .help("Apply this look to many videos at once (⌘B)")
                .coachMark(.batch, model)
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button { model.showExportSheet = true } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.glassProminent)
            .disabled(!model.canExport)
            .help("Save as video, GIF or still image (⌘E)")
            .coachMark(.export, model)
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button { model.showInspector.toggle() } label: { Label("Inspector", systemImage: "sidebar.trailing") }
                .help("Show or hide the effect settings (⌥⌘I)")
                .coachMark(.inspectorButton, model)
        }
    }
}

/// "1:05" or "0:03.4" below one minute.
func timecode(_ seconds: Double, precise: Bool = false) -> String {
    let value = max(0, seconds)
    let minutes = Int(value) / 60
    if precise {
        return "\(minutes):" + String(format: "%04.1f", value.truncatingRemainder(dividingBy: 60))
    }
    return String(format: "%d:%02d", minutes, Int(value.rounded()) % 60)
}
