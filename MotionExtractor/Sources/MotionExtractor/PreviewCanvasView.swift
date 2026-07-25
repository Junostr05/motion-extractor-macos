import SwiftUI
import AVKit

/// The always-visible right pane: plays the current result (or loops the live preview), shows a
/// before/after wipe in compare mode, or an empty drop-state when nothing is loaded.
struct PreviewCanvasView: View {
    @ObservedObject var model: ProcessingViewModel
    @State private var fill = false

    var body: some View {
        VStack(spacing: 8) {
            canvas
            if model.inputURL != nil && model.probedDuration > 0 {
                scrubber
            }
        }
    }

    private var scrubber: some View {
        HStack(spacing: 8) {
            Image(systemName: "scope").foregroundStyle(.secondary)
            Slider(value: $model.previewTime, in: 0...max(model.probedDuration, 0.1))
            Text("Preview at \(timecode(model.previewTime))")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .frame(minWidth: 96, alignment: .trailing)
        }
        .help("Choose which moment of the clip the live preview and thumbnails render from")
    }

    private func timecode(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private var canvas: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .windowBackgroundColor))

            content

            VStack {
                HStack(alignment: .top) {
                    if model.isPreviewing || (model.resultIsPreview && model.resultURL != nil) {
                        badge
                    }
                    Spacer()
                    controls
                }
                Spacer()
                if let url = model.resultURL, !model.compareMode {
                    HStack { Spacer(); dragChip(url) }
                }
            }
            .padding(10)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var content: some View {
        if model.compareMode {
            if let before = model.compareBefore, let after = model.compareAfter {
                CompareWipeView(before: before, after: after)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Rendering comparison…").font(.caption).foregroundStyle(.secondary)
                }
            }
        } else if let url = model.resultURL {
            LoopingPlayerView(url: url, loop: model.resultIsPreview, fill: fill)
                .id(url)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            emptyState
        }
    }

    private var controls: some View {
        HStack(spacing: 6) {
            if model.inputURL != nil {
                iconToggle(on: model.compareMode, systemImage: "rectangle.righthalf.inset.filled",
                           help: "Before / after compare") {
                    model.compareMode.toggle()
                }
            }
            if model.resultURL != nil && !model.compareMode {
                iconToggle(on: fill, systemImage: fill ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                           help: fill ? "Fit" : "Fill") {
                    fill.toggle()
                }
            }
        }
    }

    private func iconToggle(on: Bool, systemImage: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 22)
        }
        .buttonStyle(.plain)
        .background(on ? Color.accentColor.opacity(0.9) : Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
        .foregroundStyle(.white)
        .help(help)
    }

    private func dragChip(_ url: URL) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "square.and.arrow.up")
            Text("Drag out").font(.caption)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.ultraThinMaterial, in: Capsule())
        .onDrag { NSItemProvider(object: url as NSURL) }
        .help("Drag the result to Finder or another app")
    }

    private var badge: some View {
        HStack(spacing: 6) {
            if model.isPreviewing {
                ProgressView().controlSize(.small).scaleEffect(0.7)
            } else {
                Circle().fill(Color.green).frame(width: 7, height: 7)
            }
            Text(model.isPreviewing ? "Rendering preview…" : "Live preview")
                .font(.caption)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: model.inputURL == nil ? "film.stack" : "play.circle")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            if let input = model.inputURL {
                Text(input.lastPathComponent).font(.callout).foregroundStyle(.secondary)
                Text(model.autoPreviewEnabled
                     ? "Adjust a setting to render a live preview."
                     : "Turn on Auto-preview, or click Quick Preview.")
                    .font(.caption).foregroundStyle(.tertiary)
            } else {
                Text("Drag a video here, or click Choose…").font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

/// A draggable wipe between the original (before) and processed (after) stills.
struct CompareWipeView: View {
    let before: NSImage
    let after: NSImage
    @State private var fraction: CGFloat = 0.5

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Image(nsImage: after).resizable().scaledToFit().frame(width: w, height: h)
                Image(nsImage: before).resizable().scaledToFit().frame(width: w, height: h)
                    .mask(HStack(spacing: 0) {
                        Rectangle().frame(width: max(0, w * fraction))
                        Spacer(minLength: 0)
                    })
                Rectangle().fill(.white).frame(width: 2, height: h)
                    .position(x: w * fraction, y: h / 2)
                Circle().fill(.white).frame(width: 24, height: 24)
                    .overlay(Image(systemName: "arrow.left.and.right")
                        .font(.system(size: 11, weight: .bold)).foregroundColor(.black))
                    .position(x: w * fraction, y: h / 2)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { fraction = min(1, max(0, $0.location.x / w)) })
            .overlay(alignment: .topLeading) { tag("Before") }
            .overlay(alignment: .topTrailing) { tag("After") }
        }
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(8)
    }
}

/// AppKit `AVPlayerView` wrapped for SwiftUI, with optional gapless looping for live previews.
/// (Avoids SwiftUI's `VideoPlayer`, which crashes in SwiftPM-built apps.)
struct LoopingPlayerView: NSViewRepresentable {
    let url: URL
    let loop: Bool
    var fill: Bool = false

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        context.coordinator.configure(view, url: url, loop: loop)
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        nsView.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        context.coordinator.configure(nsView, url: url, loop: loop)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        private var looper: AVPlayerLooper?
        private var currentURL: URL?

        func configure(_ view: AVPlayerView, url: URL, loop: Bool) {
            guard currentURL != url else { return }
            currentURL = url
            let item = AVPlayerItem(url: url)
            if loop {
                let queue = AVQueuePlayer()
                looper = AVPlayerLooper(player: queue, templateItem: item)
                view.player = queue
                queue.play()
            } else {
                looper = nil
                let player = AVPlayer(playerItem: item)
                view.player = player
                player.play()
            }
        }
    }
}
