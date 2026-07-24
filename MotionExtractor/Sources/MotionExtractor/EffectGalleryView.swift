import SwiftUI

/// A grid of selectable effect tiles. Each tile shows a real low-res thumbnail of the effect
/// (rendered by `ThumbnailGenerator` once an input is loaded), falling back to an SF Symbol.
struct EffectGalleryView: View {
    @ObservedObject var model: ProcessingViewModel

    private let columns = [GridItem(.adaptive(minimum: 74), spacing: 8)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(EffectMode.allCases) { effect in
                tile(effect)
            }
        }
    }

    private func tile(_ effect: EffectMode) -> some View {
        let selected = model.effect == effect
        return Button {
            model.effect = effect
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    Rectangle().fill(Color(nsColor: .textBackgroundColor))
                    if let image = model.thumbnails[effect] {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                        // Keep the effect's icon visible as a small badge over the thumbnail.
                        Image(systemName: effect.symbolName)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(3)
                            .background(.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 4))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .padding(3)
                    } else {
                        Image(systemName: effect.symbolName)
                            .font(.system(size: 19))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.25),
                                      lineWidth: selected ? 2 : 1)
                )

                Text(effect.shortName)
                    .font(.caption2)
                    .lineLimit(1)
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.isRunning)
        .help(effect.rawValue + " — " + effect.summary)
    }
}
