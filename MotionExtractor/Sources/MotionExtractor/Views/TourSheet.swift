import SwiftUI

/// The guided tour: every effect, button and setting, shown once and available in the Help menu.
struct TourSheet: View {
    /// Raise this to show the tour again after an update that adds something worth explaining.
    static let version = 1

    let model: AppModel
    @State private var page = 0

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(Page.all[page].title).font(.title2.bold())
                    Text(Page.all[page].intro)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                content
                Spacer(minLength: 0)
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()
            footer
        }
        .frame(width: 720, height: 560)
        .interactiveDismissDisabled()
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button("Skip Tour") { model.finishTour() }
                .keyboardShortcut(.cancelAction)
                .help("You can open the tour again any time from the Help menu")
            Spacer()
            HStack(spacing: 6) {
                ForEach(Page.all.indices, id: \.self) { index in
                    Circle()
                        .fill(index == page ? Color.accentColor : Color.secondary.opacity(0.35))
                        .frame(width: 7, height: 7)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(Text("Page \(page + 1) of \(Page.all.count)"))
            Spacer()
            Button("Back") { page -= 1 }
                .disabled(page == 0)
            Button(page == Page.all.count - 1 ? "Done" : "Next") {
                if page == Page.all.count - 1 { model.finishTour() } else { page += 1 }
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(16)
    }

    @ViewBuilder
    private var content: some View {
        switch page {
        case 0: start
        case 1: effects
        default: items(Page.all[page].items)
        }
    }

    private var start: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                figure("original", caption: "Your video")
                Image(systemName: "arrow.right").font(.title2).foregroundStyle(.secondary)
                figure("grey", caption: "What the app shows: only movement stands out")
            }
            .frame(maxWidth: .infinity)
            items(Page.all[0].items)
        }
    }

    private func figure(_ name: String, caption: LocalizedStringKey) -> some View {
        VStack(spacing: 6) {
            TourImage(name: name).frame(width: 260, height: 146)
            Text(caption).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var effects: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 14, alignment: .top), GridItem(.flexible(), alignment: .top)],
                  alignment: .leading, spacing: 10) {
            ForEach(EffectMode.allCases) { effect in
                HStack(alignment: .top, spacing: 10) {
                    TourImage(name: effect.fileToken).frame(width: 128, height: 72)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(effect.title).fontWeight(.semibold)
                        Text(effect.tourText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func items(_ items: [Item]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 18, alignment: .top), GridItem(.flexible(), alignment: .top)],
                  alignment: .leading, spacing: 12) {
            ForEach(items.indices, id: \.self) { index in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: items[index].symbol)
                        .font(.body)
                        .foregroundStyle(.tint)
                        .frame(width: 22)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(items[index].name).fontWeight(.semibold)
                        Text(items[index].text)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct TourImage: View {
    let name: String

    var body: some View {
        Group {
            if let url = Bundle.main.url(forResource: "tour-\(name)", withExtension: "png"),
               let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Rectangle().fill(.quaternary)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
    }
}

private extension EffectMode {
    /// What it does and when to pick it.
    var tourText: LocalizedStringKey {
        switch self {
        case .rawBlack:      return "Only what changed stays bright, everything else is black. To find any movement."
        case .neutralGrey:   return "Still areas turn grey; light and dark edges show the direction. The classic look."
        case .glowingMotion: return "Movement is lit up on top of the normal picture. When the scene should stay visible."
        case .lightTrails:   return "Bright things leave streaks like a long exposure. For lights at night."
        case .decayTrails:   return "Movement draws tails that fade out. To see the path something took."
        case .motionHeatmap: return "Colours show how strong the movement is. To compare busy and calm areas."
        case .edgeDetect:    return "A line drawing of the outlines. A style, not a motion effect."
        case .customBlend:   return "You choose how two frames are combined. For experiments."
        }
    }
}

private struct Item {
    let symbol: String
    let name: LocalizedStringKey
    let text: LocalizedStringKey
}

private struct Page {
    let title: LocalizedStringKey
    let intro: LocalizedStringKey
    var items: [Item] = []

    @MainActor static let all: [Page] = [
        Page(title: "A quick tour", intro: "Motion Extractor makes hidden movement visible. Three steps are all it takes.", items: [
            Item(symbol: "1.circle", name: "Open a video", text: "Drop it onto the window or press ⌘O."),
            Item(symbol: "2.circle", name: "Pick an effect", text: "On the left. The preview follows every change."),
            Item(symbol: "3.circle", name: "Export", text: "Save the result as a video, GIF or picture."),
        ]),
        Page(title: "The effects", intro: "Choose one in the list on the left, or with ⌃1 to ⌃8."),
        Page(title: "The bar at the top", intro: "From left to right.", items: [
            Item(symbol: "sidebar.leading", name: "Sidebar", text: "Shows or hides the list of effects."),
            Item(symbol: "folder", name: "Open", text: "Loads a video (⌘O)."),
            Item(symbol: "square.on.square", name: "Effect", text: "Shows the result (⌘1)."),
            Item(symbol: "film", name: "Original", text: "Plays your video unchanged, with controls (⌘2)."),
            Item(symbol: "rectangle.split.2x1", name: "Compare", text: "Before and after; drag the divider (⌘3)."),
            Item(symbol: "sparkles.tv", name: "Full-Quality Preview", text: "Renders 5 seconds in full resolution (⌘R)."),
            Item(symbol: "square.stack.3d.up", name: "Batch Export", text: "One look for many videos (⌘B)."),
            Item(symbol: "square.and.arrow.up", name: "Export", text: "Saves the current video (⌘E)."),
            Item(symbol: "sidebar.trailing", name: "Inspector", text: "Shows or hides the settings on the right (⌥⌘I)."),
        ]),
        Page(title: "Preview and timeline", intro: "The large picture is a short silent loop. The strip below controls time.", items: [
            Item(symbol: "play.rectangle", name: "Live Preview", text: "Renders again after each change. It can be turned off in the settings."),
            Item(symbol: "hand.point.up.left", name: "Click the timeline", text: "Chooses the moment the preview and thumbnails show."),
            Item(symbol: "arrow.left.and.line.vertical.and.arrow.right", name: "Handles at both ends", text: "Drag them to export only a part; they turn yellow."),
            Item(symbol: "arrow.uturn.backward", name: "Reset Trim", text: "Exports the whole video again."),
            Item(symbol: "clock", name: "Times", text: "Left the previewed moment, right the length of the video."),
            Item(symbol: "keyboard", name: "Arrow keys", text: "Move the preview moment or the compare divider."),
        ]),
        Page(title: "Settings of the effect", intro: "On the right. Only what the chosen effect can use is shown; an arrow appears to restore the default.", items: [
            Item(symbol: "arrow.left.and.right", name: "Frame Distance", text: "How far apart the compared frames are. Higher for slow movement."),
            Item(symbol: "circle.lefthalf.filled", name: "Strength", text: "How much of the effect covers the picture."),
            Item(symbol: "sun.max", name: "Glow Size", text: "How wide the glow spreads."),
            Item(symbol: "drop", name: "Glow Smoothness", text: "Softer glow, or faster but blockier."),
            Item(symbol: "wind", name: "Trail Length", text: "How slowly trails fade."),
            Item(symbol: "infinity", name: "Never Fade", text: "Trails stay until the end."),
            Item(symbol: "paintpalette", name: "Palette", text: "The colours of the heatmap; they can be inverted."),
            Item(symbol: "scribble", name: "Edge Style", text: "Colour, white lines or thin outlines."),
            Item(symbol: "line.3.horizontal", name: "Fine and Strong Edges", text: "Which lines of the drawing are kept."),
            Item(symbol: "square.on.square.intersection.dashed", name: "Blend Mode", text: "How Custom Blend combines two frames."),
            Item(symbol: "photo", name: "Show Original", text: "Lays the dimmed video behind the movement."),
        ]),
        Page(title: "Fine tuning and original", intro: "Fine Tuning changes the result. Clean Up Original works on your video before the effect.", items: [
            Item(symbol: "waveform.path.ecg", name: "Motion Boost", text: "Makes weak movement visible."),
            Item(symbol: "speaker.slash", name: "Ignore Below", text: "Hides faint changes such as flicker."),
            Item(symbol: "circle.righthalf.filled", name: "Gamma", text: "Brightens or darkens the mid-tones."),
            Item(symbol: "circle.lefthalf.striped.horizontal", name: "Contrast", text: "Makes faint results stand out."),
            Item(symbol: "drop.halffull", name: "Saturation", text: "Colour intensity, down to black and white."),
            Item(symbol: "rainbow", name: "Hue", text: "Tints the movement in another colour."),
            Item(symbol: "video.badge.waveform", name: "Reduce Camera Shake", text: "Holds the background still in hand-held videos."),
            Item(symbol: "sparkles", name: "Smooth Image Noise", text: "Calms grain in dark videos."),
            Item(symbol: "arrow.counterclockwise", name: "Reset All Adjustments", text: "Puts every setting back to its default."),
        ]),
        Page(title: "Exporting", intro: "Export asks for the format first and then for the place.", items: [
            Item(symbol: "film", name: "Video, GIF or Still Image", text: "The whole clip, a short loop or the frame at the playhead."),
            Item(symbol: "cpu", name: "Codec", text: "H.264 plays everywhere, HEVC is smaller, ProRes is for editing."),
            Item(symbol: "dial.medium", name: "Quality", text: "Higher means larger files."),
            Item(symbol: "arrow.down.right.and.arrow.up.left", name: "Size and Frame Rate", text: "Smaller picture or other frames per second."),
            Item(symbol: "speaker.wave.2", name: "Audio", text: "Re-encode, keep or remove the sound."),
            Item(symbol: "terminal", name: "FFmpeg Command", text: "Shows what is run, to copy into Terminal."),
            Item(symbol: "square.stack.3d.up", name: "Batch Export", text: "Add videos, choose a folder, press Start. Nothing is overwritten."),
            Item(symbol: "xmark.circle", name: "Cancel", text: "A running export can be stopped; no half file remains."),
        ]),
        Page(title: "The rest", intro: "At the bottom left and in the menus.", items: [
            Item(symbol: "bookmark", name: "Presets", text: "Save the current look; click to apply, right-click to delete."),
            Item(symbol: "gearshape", name: "Settings", text: "Preview size and length, updates and FFmpeg (⌘,)."),
            Item(symbol: "number", name: "Version", text: "Next to Settings: what is installed."),
            Item(symbol: "arrow.uturn.backward", name: "Undo", text: "Every adjustment can be undone (⌘Z)."),
            Item(symbol: "arrow.down.circle", name: "Updates", text: "A banner appears at the top when something is new."),
            Item(symbol: "questionmark.circle", name: "Help Menu", text: "Opens this tour again."),
        ]),
    ]
}
