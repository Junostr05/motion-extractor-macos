import SwiftUI

/// One timeline for everything about time: the playhead picks the previewed moment, the
/// yellow handles trim what gets exported.
struct TimelineBar: View {
    let model: AppModel
    private let handle: CGFloat = 12

    var body: some View {
        VStack(spacing: 6) {
            strip
                .frame(height: 46)
            HStack(spacing: 8) {
                Text(timecode(model.playhead, precise: true)).monospacedDigit()
                    .help("Previews, thumbnails and still images are taken from this moment")
                Spacer()
                if model.isTrimmed {
                    Text("Export: \(timecode(model.trimStart, precise: true)) – \(timecode(model.trimEnd, precise: true))")
                        .monospacedDigit()
                    Button("Reset Trim") { model.resetTrim() }
                        .controlSize(.small)
                } else {
                    Text("Drag the ends to trim the export").foregroundStyle(.secondary)
                }
                Spacer()
                Text(timecode(model.duration, precise: true)).monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.caption)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var strip: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width - 2 * handle)
            let x = { (time: Double) -> CGFloat in handle + width * CGFloat(time / max(model.duration, 0.001)) }
            let time = { (location: CGFloat) -> Double in
                Double(min(1, max(0, (location - handle) / width))) * model.duration
            }
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    ForEach(Array(model.filmstrip.enumerated()), id: \.offset) { _, image in
                        Color.clear
                            .overlay(Image(nsImage: image).resizable().scaledToFill())
                            .clipped()
                    }
                }
                .frame(width: width)
                .frame(maxHeight: .infinity)
                .background(.quaternary)
                .offset(x: handle)
                .contentShape(Rectangle())

                // Dim what will not be exported.
                Rectangle().fill(.black.opacity(0.6))
                    .frame(width: max(0, x(model.trimStart) - handle)).offset(x: handle)
                Rectangle().fill(.black.opacity(0.6))
                    .frame(width: max(0, handle + width - x(model.trimEnd))).offset(x: x(model.trimEnd))

                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(model.isTrimmed ? Color.yellow : Color.primary.opacity(0.2), lineWidth: 2)
                    .frame(width: x(model.trimEnd) - x(model.trimStart) + 2 * handle)
                    .offset(x: x(model.trimStart) - handle)
                    .allowsHitTesting(false)

                // Playhead
                Capsule().fill(.white)
                    .frame(width: 3)
                    .shadow(color: .black.opacity(0.6), radius: 2)
                    .offset(x: x(model.playhead) - 1.5)
                    .allowsHitTesting(false)

                trimHandle(symbol: "chevron.compact.left")
                    .offset(x: x(model.trimStart) - handle)
                    .gesture(DragGesture(coordinateSpace: .named("strip")).onChanged { model.setTrimStart(time($0.location.x + handle / 2)) })
                    .help("Start of the export")
                    .accessibilityLabel(Text("Trim start"))
                    .accessibilityValue(Text(timecode(model.trimStart, precise: true)))
                    .accessibilityAdjustableAction { model.setTrimStart(model.trimStart + ($0 == .increment ? 0.5 : -0.5)) }

                trimHandle(symbol: "chevron.compact.right")
                    .offset(x: x(model.trimEnd))
                    .gesture(DragGesture(coordinateSpace: .named("strip")).onChanged { model.setTrimEnd(time($0.location.x - handle / 2)) })
                    .help("End of the export")
                    .accessibilityLabel(Text("Trim end"))
                    .accessibilityValue(Text(timecode(model.trimEnd, precise: true)))
                    .accessibilityAdjustableAction { model.setTrimEnd(model.trimEnd + ($0 == .increment ? 0.5 : -0.5)) }
            }
            .coordinateSpace(.named("strip"))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { model.playhead = time($0.location.x) })
        }
        .focusable()
        .focusEffectDisabled()
        .onMoveCommand { direction in
            let step = model.duration / 100
            if direction == .left { model.playhead = max(0, model.playhead - step) }
            if direction == .right { model.playhead = min(model.duration, model.playhead + step) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Timeline"))
    }

    private func trimHandle(symbol: String) -> some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(model.isTrimmed ? Color.yellow : Color.secondary.opacity(0.55))
            .overlay(Image(systemName: symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(.black))
            .frame(width: handle)
            .contentShape(Rectangle())
    }
}
