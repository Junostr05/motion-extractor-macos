import SwiftUI

/// The guided tour: two pages in a window of their own, then speech bubbles that point at the
/// real controls one after another. Return, Space or the button move on.
enum TourStep: Int, CaseIterable {
    case intro, effects                                   // pages in a sheet
    case helpButton, effectList, presets, settingsButton, open, viewSwitch, fullPreview, batch, export,
         inspectorButton, preview, timeline, effectSettings, fineTuning, cleanUp   // bubbles

    /// Raise this to show the tour again after an update that adds something worth explaining.
    static let version = 2

    var isPage: Bool { self == .intro || self == .effects }
    var next: TourStep? { TourStep(rawValue: rawValue + 1) }
    var previous: TourStep? { TourStep(rawValue: rawValue - 1) }
}

/// One line of an explanation: symbol, name, what it does.
struct TourItem {
    let symbol: String
    let name: LocalizedStringKey
    let text: LocalizedStringKey
}

extension TourStep {
    var title: LocalizedStringKey {
        switch self {
        case .intro:          return "A quick tour"
        case .effects:        return "The effects"
        case .helpButton:     return "Help, whenever you need it"
        case .effectList:     return "The effect list"
        case .presets:        return "Presets"
        case .settingsButton: return "Settings and version"
        case .open:           return "Open"
        case .viewSwitch:     return "What the preview shows"
        case .fullPreview:    return "Full-Quality Preview"
        case .batch:          return "Batch Export"
        case .export:         return "Export"
        case .inspectorButton: return "Inspector"
        case .preview:        return "The preview"
        case .timeline:       return "The timeline"
        case .effectSettings: return "Settings of the effect"
        case .fineTuning:     return "Fine Tuning"
        case .cleanUp:        return "Clean Up Original"
        }
    }

    var intro: LocalizedStringKey {
        switch self {
        case .intro:          return "Motion Extractor makes hidden movement visible. Three steps are all it takes."
        case .effects:        return "This is what each effect does. The ⓘ next to “Effects” shows it again."
        case .helpButton:     return "Click this button and point at anything: it is explained again. Click it once more to stop."
        case .effectList:     return "Pick an effect here, or with ⌃1 to ⌃8. The thumbnails show your own video, and ⓘ explains them."
        case .presets:        return "Save the current look under a name. Click to apply it, right-click to delete it."
        case .settingsButton: return "Language, preview resolution and length, updates and FFmpeg (⌘,). The installed version is next to it."
        case .open:           return "Loads a video (⌘O). You can also drop one onto the window."
        case .viewSwitch:     return "Effect shows the result (⌘1), Original plays your video (⌘2), Compare lays before and after side by side (⌘3)."
        case .fullPreview:    return "Renders 5 seconds in full resolution from the playhead (⌘R)."
        case .batch:          return "Applies one look to many videos (⌘B): add them, choose a folder, press Start."
        case .export:         return "Saves the result (⌘E). You choose the format first and then the place."
        case .inspectorButton: return "Shows or hides the settings on the right (⌥⌘I)."
        case .preview:        return "A short silent loop that renders again after every change."
        case .timeline:       return "Click to choose the previewed moment. Drag the ends to export only a part. Arrow keys move the moment."
        case .effectSettings: return "Only what the chosen effect can use is shown. An arrow appears to restore a default."
        case .fineTuning:     return "Changes how the result looks. Open it with the small triangle."
        case .cleanUp:        return "Works on your video before the effect, in preview and export."
        }
    }

    var items: [TourItem] {
        switch self {
        case .intro:
            return [TourItem(symbol: "1.circle", name: "Open a video", text: "Drop it onto the window or press ⌘O."),
                    TourItem(symbol: "2.circle", name: "Pick an effect", text: "On the left. The preview follows every change."),
                    TourItem(symbol: "3.circle", name: "Export", text: "Save the result as a video, GIF or picture.")]
        case .export:
            return [TourItem(symbol: "film", name: "Video, GIF or Still Image", text: "The whole clip, a short loop or the frame at the playhead."),
                    TourItem(symbol: "cpu", name: "Codec", text: "H.264 plays everywhere, HEVC is smaller, ProRes is for editing."),
                    TourItem(symbol: "dial.medium", name: "Quality", text: "Higher means larger files."),
                    TourItem(symbol: "arrow.down.right.and.arrow.up.left", name: "Size and Frame Rate", text: "Smaller picture or other frames per second."),
                    TourItem(symbol: "speaker.wave.2", name: "Audio", text: "Re-encode, keep or remove the sound."),
                    TourItem(symbol: "terminal", name: "FFmpeg Command", text: "Shows what is run, to copy into Terminal.")]
        case .effectSettings:
            return [TourItem(symbol: "arrow.left.and.right", name: "Frame Distance", text: "How far apart the compared frames are. Higher for slow movement."),
                    TourItem(symbol: "circle.lefthalf.filled", name: "Strength", text: "How much of the effect covers the picture."),
                    TourItem(symbol: "sun.max", name: "Glow Size", text: "How wide the glow spreads."),
                    TourItem(symbol: "drop", name: "Glow Smoothness", text: "Softer glow, or faster but blockier."),
                    TourItem(symbol: "wind", name: "Trail Length", text: "How slowly trails fade."),
                    TourItem(symbol: "infinity", name: "Never Fade", text: "Trails stay until the end."),
                    TourItem(symbol: "paintpalette", name: "Palette", text: "The colours of the heatmap; they can be inverted."),
                    TourItem(symbol: "scribble", name: "Edge Style", text: "Colour, white lines or thin outlines."),
                    TourItem(symbol: "line.3.horizontal", name: "Fine and Strong Edges", text: "Which lines of the drawing are kept."),
                    TourItem(symbol: "square.on.square.intersection.dashed", name: "Blend Mode", text: "How Custom Blend combines two frames."),
                    TourItem(symbol: "photo", name: "Show Original", text: "Lays the dimmed video behind the movement.")]
        case .fineTuning:
            return [TourItem(symbol: "waveform.path.ecg", name: "Motion Boost", text: "Makes weak movement visible."),
                    TourItem(symbol: "speaker.slash", name: "Ignore Below", text: "Hides faint changes such as flicker."),
                    TourItem(symbol: "circle.righthalf.filled", name: "Gamma", text: "Brightens or darkens the mid-tones."),
                    TourItem(symbol: "circle.lefthalf.striped.horizontal", name: "Contrast", text: "Makes faint results stand out."),
                    TourItem(symbol: "drop.halffull", name: "Saturation", text: "Colour intensity, down to black and white."),
                    TourItem(symbol: "rainbow", name: "Hue", text: "Tints the movement in another colour.")]
        case .cleanUp:
            return [TourItem(symbol: "video.badge.waveform", name: "Reduce Camera Shake", text: "Holds the background still in hand-held videos."),
                    TourItem(symbol: "sparkles", name: "Smooth Image Noise", text: "Calms grain in dark videos."),
                    TourItem(symbol: "arrow.counterclockwise", name: "Reset All Adjustments", text: "Puts every setting back to its default."),
                    TourItem(symbol: "arrow.uturn.backward", name: "Undo", text: "Every adjustment can be undone (⌘Z).")]
        default:
            return []
        }
    }
}

extension View {
    /// Attaches the tour's speech bubble for `step` to this control. In help mode the same
    /// bubble appears while the pointer is over it.
    func coachMark(_ step: TourStep, _ model: AppModel, arrow: Edge = .top,
                   anchor: PopoverAttachmentAnchor = .rect(.bounds)) -> some View {
        modifier(CoachMark(model: model, step: step, arrow: arrow, anchor: anchor))
    }

    /// In help mode, explains this control in a bubble while the pointer is over it.
    func helpCard(_ title: LocalizedStringKey, _ text: LocalizedStringKey, arrow: Edge = .leading) -> some View {
        modifier(ControlCard(title: title, text: text, arrow: arrow))
    }
}

private struct CoachMark: ViewModifier {
    let model: AppModel
    let step: TourStep
    let arrow: Edge
    let anchor: PopoverAttachmentAnchor
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onHover { model.hoverHelp(id, inside: $0) }
            .popover(isPresented: Binding(get: { model.tourStep == step || model.helpCard == id },
                                          set: { if !$0 { model.dismissHelp(id) } }),
                     attachmentAnchor: anchor, arrowEdge: arrow) {
                CoachCard(model: model, step: step)
                    .onHover { model.hoverHelp(id, inside: $0) }
            }
    }
}

private struct ControlCard: ViewModifier {
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    let arrow: Edge
    @Environment(AppModel.self) private var model: AppModel?
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onHover { model?.hoverHelp(id, inside: $0) }
            .popover(isPresented: Binding(get: { model?.helpCard == id }, set: { if !$0 { model?.dismissHelp(id) } }),
                     arrowEdge: arrow) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.headline)
                    Text(text).fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
                .frame(width: 270, alignment: .leading)
                .onHover { model?.hoverHelp(id, inside: $0) }
            }
    }
}

private struct CoachCard: View {
    let model: AppModel
    let step: TourStep

    private var touring: Bool { model.tourStep == step }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(step.title).font(.headline)
            Text(step.intro).fixedSize(horizontal: false, vertical: true)
            if !step.items.isEmpty {
                Divider()
                TourItemGrid(items: step.items, columns: step.items.count > 4 ? 2 : 1)
            }
            if touring { TourButtons(model: model, step: step) }
        }
        .padding(16)
        .frame(width: step.items.count > 4 ? 500 : 320, alignment: .leading)
        .interactiveDismissDisabled(touring)
    }
}

/// The bar that says help mode is on and how to leave it.
struct HelpModeBar: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "questionmark.circle.fill").foregroundStyle(.tint)
            Text("Help is on: point at anything to have it explained.")
            Spacer()
            Button("Done") { model.helpMode = false }
                .keyboardShortcut(.cancelAction)
        }
        .font(.callout)
        .padding(10)
        .glassEffect(in: .rect(cornerRadius: 14))
        .padding(.horizontal, 8)
        .padding(.top, 8)
    }
}

/// Skip, position, back and next; used by the pages and the bubbles.
private struct TourButtons: View {
    let model: AppModel
    let step: TourStep

    var body: some View {
        VStack(spacing: 8) {
            // In a narrow bubble the position goes on its own line.
            Text("Step \(step.rawValue + 1) of \(TourStep.allCases.count)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            HStack(spacing: 8) {
                Button("Skip") { model.finishTour() }
                    .keyboardShortcut(.cancelAction)
                    .help("You can open the tour again any time from the Help menu")
                Spacer()
                Button("Back") { if let back = step.previous { model.goToTourStep(back) } }
                    .disabled(step.previous == nil)
                Button(step.next == nil ? "Done" : "Next") { advance() }
                    .keyboardShortcut(.defaultAction)
                    .help("Return or Space also moves on")
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .background {
            // Space does the same as Return.
            Button("Next", action: advance)
                .keyboardShortcut(.space, modifiers: [])
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    private func advance() {
        if let next = step.next { model.goToTourStep(next) } else { model.finishTour() }
    }
}

struct TourItemGrid: View {
    let items: [TourItem]
    var columns = 2

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18, alignment: .topLeading), count: columns),
                  alignment: .leading, spacing: 10) {
            ForEach(items.indices, id: \.self) { index in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: items[index].symbol)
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

/// Every effect with an example picture; part of the tour and behind the ⓘ in the sidebar.
struct EffectGuide: View {
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 14, alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)],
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
}

/// The two opening pages.
struct TourSheet: View {
    let model: AppModel

    private var step: TourStep { model.tourStep == .effects ? .effects : .intro }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(step.title).font(.title2.bold())
                    Text(step.intro)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if step == .intro {
                    HStack(spacing: 14) {
                        figure("original", caption: "Your video")
                        Image(systemName: "arrow.right").font(.title2).foregroundStyle(.secondary)
                        figure("grey", caption: "What the app shows: only movement stands out")
                    }
                    .frame(maxWidth: .infinity)
                    TourItemGrid(items: step.items)
                } else {
                    EffectGuide()
                }
                Spacer(minLength: 0)
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()
            TourButtons(model: model, step: step).padding(16)
        }
        .frame(width: 720, height: 540)
        .interactiveDismissDisabled()
    }

    private func figure(_ name: String, caption: LocalizedStringKey) -> some View {
        VStack(spacing: 6) {
            TourImage(name: name).frame(width: 260, height: 146)
            Text(caption).font(.caption).foregroundStyle(.secondary)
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

extension EffectMode {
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
