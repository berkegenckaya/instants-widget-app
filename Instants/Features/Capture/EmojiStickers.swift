import SwiftUI
import UIKit

/// One emoji sticker on the review photo. Instagram-Story-style: drag
/// anywhere, pinch to resize, twist to rotate — all baked into the photo
/// at send time (`StickerCompositor`). Text captions are *not* stickers
/// any more: they're structured, see `CaptionStyle`/`CaptionSheet`.
struct PlacedSticker: Identifiable, Equatable {
    let id = UUID()
    var emoji: String
    /// Normalized 0...1 within the (always-square, see `UIImage.
    /// squareCropped()`) photo — (0.5, 0.5) is the center. The same value
    /// drives the on-screen preview (× preview side) and compositing
    /// (× image pixel side), which keeps the two in agreement.
    var position: CGPoint
    var scale: CGFloat = 1
    var rotation: Angle = .zero

    /// Emoji font size as a fraction of the photo's side, at scale 1 —
    /// shared by the preview and the compositor so they always match.
    /// (They used to use unrelated constants: 52pt on screen vs 13% of the
    /// image width when drawn, so the sent sticker was a different size.)
    static let baseSizeFraction: CGFloat = 0.15
    static let scaleRange: ClosedRange<CGFloat> = 0.4...4
}

/// Which center guide a sticker is currently snapped to, if any.
struct StickerSnap: Equatable {
    var vertical = false
    var horizontal = false
}

/// A draggable, pinchable, rotatable emoji. Its gestures are attached to
/// the sticker plus generous transparent padding, so a small emoji is
/// still easy to grab and to pinch with two fingers — the old version's
/// hit area was the bare glyph, and a single tap deleted it, which is
/// what made placing stickers feel clumsy.
struct EmojiStickerView: View {
    @Binding var sticker: PlacedSticker
    let side: CGFloat
    let deleteTargetCenter: CGPoint
    var onBegin: () -> Void
    var onDraggingChanged: (Bool) -> Void
    var onSnapChanged: (StickerSnap) -> Void
    var onDelete: () -> Void

    @State private var drag: CGSize = .zero
    @State private var pinch: CGFloat = 1
    @State private var twist: Angle = .zero
    @State private var isInteracting = false
    @State private var snap = StickerSnap()

    /// How close (pt) to a center line counts as "on" it.
    private let snapDistance: CGFloat = 8

    private var rawPoint: CGPoint {
        CGPoint(x: sticker.position.x * side + drag.width, y: sticker.position.y * side + drag.height)
    }

    private var currentPoint: CGPoint {
        var point = rawPoint
        if snap.vertical { point.x = side / 2 }
        if snap.horizontal { point.y = side / 2 }
        return point
    }

    private var isNearDeleteTarget: Bool {
        guard drag != .zero else { return false }
        let dx = rawPoint.x - deleteTargetCenter.x
        let dy = rawPoint.y - deleteTargetCenter.y
        return (dx * dx + dy * dy).squareRoot() < 48
    }

    var body: some View {
        Text(sticker.emoji)
            .font(.system(size: side * PlacedSticker.baseSizeFraction))
            .padding(24)
            .contentShape(Rectangle())
            .scaleEffect(clampedScale(sticker.scale * pinch) * (isNearDeleteTarget ? 0.45 : 1))
            .rotationEffect(sticker.rotation + twist)
            .position(currentPoint)
            .animation(.snappy(duration: 0.15), value: isNearDeleteTarget)
            .gesture(
                dragGesture
                    .simultaneously(with: MagnifyGesture()
                        .onChanged { value in
                            begin()
                            pinch = value.magnification
                        }
                        .onEnded { value in
                            sticker.scale = clampedScale(sticker.scale * value.magnification)
                            pinch = 1
                            end()
                        })
                    .simultaneously(with: RotateGesture()
                        .onChanged { value in
                            begin()
                            twist = value.rotation
                        }
                        .onEnded { value in
                            sticker.rotation += value.rotation
                            twist = .zero
                            end()
                        })
            )
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                begin()
                drag = value.translation
                onDraggingChanged(true)
                updateSnap()
            }
            .onEnded { _ in
                onDraggingChanged(false)
                if isNearDeleteTarget {
                    onDelete()
                } else {
                    let final = currentPoint
                    sticker.position = CGPoint(
                        x: min(max(final.x, 0), side) / side,
                        y: min(max(final.y, 0), side) / side
                    )
                }
                drag = .zero
                setSnap(StickerSnap())
                end()
            }
    }

    private func begin() {
        guard !isInteracting else { return }
        isInteracting = true
        onBegin()
    }

    private func end() {
        isInteracting = false
    }

    private func updateSnap() {
        let point = rawPoint
        setSnap(StickerSnap(
            vertical: abs(point.x - side / 2) < snapDistance,
            horizontal: abs(point.y - side / 2) < snapDistance
        ))
    }

    /// A light tick when a sticker lands on a center line — Instagram's cue.
    private func setSnap(_ new: StickerSnap) {
        guard new != snap else { return }
        if (new.vertical && !snap.vertical) || (new.horizontal && !snap.horizontal) {
            UISelectionFeedbackGenerator().selectionChanged()
        }
        snap = new
        onSnapChanged(new)
    }

    private func clampedScale(_ value: CGFloat) -> CGFloat {
        min(max(value, PlacedSticker.scaleRange.lowerBound), PlacedSticker.scaleRange.upperBound)
    }
}

/// Draws emoji stickers onto the photo's pixels at send time, mirroring
/// `EmojiStickerView`'s position/size/rotation exactly.
enum StickerCompositor {
    static func composite(_ stickers: [PlacedSticker], onto image: UIImage) -> UIImage {
        guard !stickers.isEmpty else { return image }
        let side = image.size.width
        // Scale-1 format: `image.size` is pixels (see
        // `UIImage.pixelRendererFormat` for the 3x bug this avoids).
        let renderer = UIGraphicsImageRenderer(size: image.size, format: UIImage.pixelRendererFormat)
        return renderer.image { context in
            image.draw(at: .zero)
            let cg = context.cgContext
            for sticker in stickers {
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: side * PlacedSticker.baseSizeFraction)
                ]
                let text = sticker.emoji as NSString
                let size = text.size(withAttributes: attributes)
                cg.saveGState()
                cg.translateBy(x: sticker.position.x * side, y: sticker.position.y * side)
                cg.rotate(by: sticker.rotation.radians)
                cg.scaleBy(x: sticker.scale, y: sticker.scale)
                text.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2), withAttributes: attributes)
                cg.restoreGState()
            }
        }
    }
}
