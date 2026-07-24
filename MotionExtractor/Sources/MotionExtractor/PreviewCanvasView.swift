import SwiftUI
import AVKit

/// The always-visible right pane: plays the current result (or loops the live preview), or shows
/// an empty drop-state when nothing is loaded. A "Live preview" badge + spinner indicate activity.
struct PreviewCanvasView: View {
    @ObservedObject var model: ProcessingViewModel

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

            if let url = model.resultURL {
                LoopingPlayerView(url: url, loop: model.resultIsPreview)
                    .id(url)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                emptyState
            }

            VStack {
                HStack {
                    if model.isPreviewing || (model.resultIsPreview && model.resultURL != nil) {
                        badge
                    }
                    Spacer()
                }
                Spacer()
            }
            .padding(10)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1)
        )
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
                Text(input.lastPathComponent)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text(model.autoPreviewEnabled
                     ? "Adjust a setting to render a live preview."
                     : "Turn on Auto-preview, or click Quick Preview.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                Text("Drag a video here, or click Choose…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// AppKit `AVPlayerView` wrapped for SwiftUI, with optional gapless looping for live previews.
/// (Avoids SwiftUI's `VideoPlayer`, which crashes in SwiftPM-built apps.)
struct LoopingPlayerView: NSViewRepresentable {
    let url: URL
    let loop: Bool

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.videoGravity = .resizeAspect
        context.coordinator.configure(view, url: url, loop: loop)
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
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
