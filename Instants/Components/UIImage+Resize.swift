import UIKit

extension UIImage {
    /// Downscales to fit within `maxDimension` on the longer side,
    /// preserving aspect ratio; never upscales a smaller image.
    func resized(maxDimension: CGFloat) -> UIImage {
        let longerSide = max(size.width, size.height)
        guard longerSide > maxDimension else { return self }
        let scale = maxDimension / longerSide
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }

    /// Center-crops to a square, matching the aspect ratio the widget
    /// actually renders at. Applied once, right when a photo is captured
    /// or picked (`CaptureView`), rather than left as a display-only crop
    /// — a real, uncropped rectangular source image would otherwise make
    /// `CaptureView`'s draggable stickers land in the wrong place once
    /// composited, since the square preview and the full source image
    /// wouldn't share the same coordinate space.
    func squareCropped() -> UIImage {
        let side = min(size.width, size.height)
        guard side < max(size.width, size.height) else { return self }
        // Drawing via `UIGraphicsImageRenderer` (rather than cropping
        // `cgImage` directly) correctly respects `imageOrientation` —
        // camera captures are frequently not `.up` at the raw pixel
        // level, and cropping the backing `CGImage` by `size`-based
        // coordinates would silently crop the wrong region in that case.
        let origin = CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        return renderer.image { _ in
            draw(in: CGRect(origin: origin, size: size))
        }
    }
}
