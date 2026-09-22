import SwiftUI
import InstantsKit

/// Instagram-style stack of recent photos as organically-rotated squircle
/// cards fanned behind each other (see CLAUDE.md "Design" for the spec
/// this implements). Tapping a card selects that photo.
///
/// Rotation/offset/corner-radii are fixed, deterministic per stack
/// position — never `.random()` inline in `body`, which would re-roll on
/// every SwiftUI redraw and make the stack visibly jitter.
struct RecentPhotosStack: View {
    let photos: [RecentPhotosProvider.RecentPhoto]
    var onSelect: (RecentPhotosProvider.RecentPhoto) -> Void

    private let cardSize: CGFloat = 108
    private let rotations: [Double] = [-7, 5, -4, 8]
    private let offsets: [CGSize] = [
        CGSize(width: 0, height: 0),
        CGSize(width: 10, height: -8),
        CGSize(width: -12, height: 6),
        CGSize(width: 6, height: 12)
    ]
    private let cornerRadii: [CGFloat] = [40, 28, 46, 24]

    var body: some View {
        ZStack {
            ForEach(Array(stackedPhotos.enumerated().reversed()), id: \.element.id) { index, photo in
                Button {
                    onSelect(photo)
                } label: {
                    Image(uiImage: photo.thumbnail)
                        .resizable()
                        .scaledToFill()
                        .frame(width: cardSize, height: cardSize)
                        .clipShape(squircle(for: index))
                        .overlay(squircle(for: index).stroke(Theme.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .rotationEffect(.degrees(rotations[index % rotations.count]))
                .offset(offsets[index % offsets.count])
                .zIndex(Double(stackedPhotos.count - index))
            }
        }
        .frame(width: cardSize + 40, height: cardSize + 40)
    }

    private var stackedPhotos: [RecentPhotosProvider.RecentPhoto] {
        Array(photos.prefix(4))
    }

    private func squircle(for index: Int) -> UnevenRoundedRectangle {
        let radius = cornerRadii[index % cornerRadii.count]
        return UnevenRoundedRectangle(
            topLeadingRadius: radius,
            bottomLeadingRadius: radius * 0.65,
            bottomTrailingRadius: radius,
            topTrailingRadius: radius * 0.65,
            style: .continuous
        )
    }
}
