import SwiftUI
import AVKit

/// The large preview: result, source or before/after wipe.
struct CanvasView: View {
    @Bindable var model: AppModel

    var body: some View {
        ZStack {
            if model.input == nil {
                EmptyCanvas(model: model)
            } else {
                Color.black
                content
                VStack {
                    HStack {
                        statusBadge
                        Spacer()
                    }
                    Spacer()
                }
                .padding(12)
            }
            if model.input != nil, model.previewURL == nil, model.viewMode == .effect, model.livePreview {
                ProgressView().controlSize(.large).environment(\.colorScheme, .dark)
            }
            if model.isLoading { ProgressView("Reading video…").padding().glassEffect(in: .rect(cornerRadius: 14)) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var content: some View {
        switch model.viewMode {
        case .effect:
            if let url = model.previewURL {
                PlayerView(url: url, controls: model.previewIsFullQuality)
                    .accessibilityLabel(Text("Preview of the effect"))
            } else if !model.livePreview {
                ContentUnavailableView {
                    Label("Live preview is off", systemImage: "eye.slash")
                } actions: {
                    Button("Turn On") { model.livePreview = true }
                }
                .environment(\.colorScheme, .dark)
            }
        case .original:
            if model.originalPlayable, let url = model.input {
                PlayerView(url: url, controls: true, start: model.playhead)
            } else if let image = model.originalStill {
                Image(nsImage: image).resizable().scaledToFit()
            }
        case .compare:
            if let before = model.compareBefore, let after = model.compareAfter {
                CompareWipe(before: before, after: after)
            }
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch model.previewState {
        case .rendering:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Rendering…")
            }
            .badgeStyle()
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .lineLimit(4)
                .textSelection(.enabled)
                .badgeStyle()
        case .ready where model.viewMode == .effect:
            if model.previewIsFullQuality {
                Text("Full quality").badgeStyle()
            } else {
                Text("Preview · \(Int(model.previewSeconds)) s")
                    .badgeStyle()
                    .help("A short, reduced-size loop from the playhead. Export uses the full video.")
            }
        default:
            EmptyView()
        }
    }
}

private extension View {
    func badgeStyle() -> some View {
        font(.caption)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .glassEffect(in: .rect(cornerRadius: 12))
            .environment(\.colorScheme, .dark)
    }
}

/// What a new user sees: one obvious action, drag and drop, and the last videos.
private struct EmptyCanvas: View {
    let model: AppModel

    var body: some View {
        ContentUnavailableView {
            Label("Reveal hidden motion", systemImage: "figure.run.motion")
        } description: {
            Text("Drop a video here. Everything that stands still disappears — only movement remains.")
        } actions: {
            VStack(spacing: 10) {
            if model.updates.isFFmpegReady {
                Button("Open Video…") { model.chooseInput() }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                recents
            } else {
                Button("Set Up FFmpeg…") { model.showWelcome = true }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                Text("Motion Extractor needs FFmpeg to read videos.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            }
        }
    }

    @ViewBuilder
    private var recents: some View {
        let urls = NSDocumentController.shared.recentDocumentURLs
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .prefix(4)
        if !urls.isEmpty {
            VStack(spacing: 4) {
                Text("Recent").font(.caption).foregroundStyle(.secondary)
                ForEach(Array(urls), id: \.self) { url in
                    Button(url.lastPathComponent) { model.open(url) }
                        .buttonStyle(.link)
                        .lineLimit(1)
                }
            }
            .padding(.top, 12)
        }
    }
}

/// Before on the left, after on the right; drag or use the arrow keys to move the divider.
struct CompareWipe: View {
    let before: NSImage
    let after: NSImage
    @State private var fraction: CGFloat = 0.5

    var body: some View {
        GeometryReader { geo in
            let fitted = fit(after.size, in: geo.size)
            ZStack(alignment: .topLeading) {
                Image(nsImage: after).resizable()
                Image(nsImage: before).resizable()
                    .mask(alignment: .leading) { Rectangle().frame(width: fitted.width * fraction) }
                Rectangle().fill(.white)
                    .frame(width: 2)
                    .shadow(radius: 2)
                    .offset(x: fitted.width * fraction - 1)
                Image(systemName: "arrow.left.and.right")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 30, height: 30)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .position(x: fitted.width * fraction, y: fitted.height / 2)
                HStack {
                    Text("Before").tag()
                    Spacer()
                    Text("After").tag()
                }
                .padding(10)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .frame(width: fitted.width, height: fitted.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged {
                fraction = min(1, max(0, $0.location.x / fitted.width))
            })
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .environment(\.colorScheme, .dark)
        .focusable()
        .focusEffectDisabled()
        .onMoveCommand { direction in
            if direction == .left { fraction = max(0, fraction - 0.05) }
            if direction == .right { fraction = min(1, fraction + 0.05) }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Before and after comparison"))
        .accessibilityValue(Text("\(Int(fraction * 100)) percent"))
        .accessibilityAdjustableAction { fraction = min(1, max(0, fraction + ($0 == .increment ? 0.1 : -0.1))) }
    }

    private func fit(_ image: CGSize, in box: CGSize) -> CGSize {
        guard image.width > 0, image.height > 0 else { return box }
        let scale = min(box.width / image.width, box.height / image.height)
        return CGSize(width: image.width * scale, height: image.height * scale)
    }
}

private extension Text {
    func tag() -> some View {
        font(.caption.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .glassEffect(in: .capsule)
    }
}

/// AppKit's player, wrapped (SwiftUI's VideoPlayer crashes in SwiftPM-built apps).
/// Previews loop silently; the source plays with the normal controls.
struct PlayerView: NSViewRepresentable {
    let url: URL
    var controls = false
    var start: Double = 0

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.videoGravity = .resizeAspect
        context.coordinator.show(url, in: view, start: start)
        view.controlsStyle = controls ? .inline : .none
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        context.coordinator.show(url, in: view, start: start)
        view.controlsStyle = controls ? .inline : .none
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: Coordinator) {
        view.player?.pause()
        view.player = nil
    }

    @MainActor
    final class Coordinator {
        private var looper: AVPlayerLooper?
        private var url: URL?
        private var start: Double = -1

        func show(_ url: URL, in view: AVPlayerView, start: Double) {
            if url == self.url {
                if start != self.start { view.player?.seek(to: CMTime(seconds: start, preferredTimescale: 600)) }
                self.start = start
                return
            }
            self.url = url
            self.start = start
            let player = AVQueuePlayer()
            player.isMuted = true
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            view.player = player
            if start > 0 { player.seek(to: CMTime(seconds: start, preferredTimescale: 600)) }
            player.play()
        }
    }
}
