import UIKit

extension UIImage {
    /// A renderer format pinned to scale 1, so `size` means *pixels*.
    /// `UIGraphicsImageRenderer`'s default format uses the screen scale
    /// (3x on current iPhones) — without this, "1600" silently became a
    /// 4800×4800px image and a square crop of a 12MP capture became a
    /// ~9000×9000px (~330MB) bitmap. See CLAUDE.md's 2026-09-30
    /// performance-batch changelog entry.
    static var pixelRendererFormat: UIGraphicsImageRendererFormat {
        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale = 1
        return format
    }

    /// Pixel dimensions, independent of `scale`.
    private var pixelSize: CGSize {
        CGSize(width: size.width * scale, height: size.height * scale)
    }

    /// Downscales to fit within `maxDimension` pixels on the longer side,
    /// preserving aspect ratio; never upscales a smaller image.
    func resized(maxDimension: CGFloat) -> UIImage {
        let longerSide = max(pixelSize.width, pixelSize.height)
        guard longerSide > maxDimension else { return self }
        let factor = maxDimension / longerSide
        let newSize = CGSize(width: (pixelSize.width * factor).rounded(), height: (pixelSize.height * factor).rounded())
        let renderer = UIGraphicsImageRenderer(size: newSize, format: Self.pixelRendererFormat)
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
    ///
    /// `maxDimension` caps the output side in pixels, so crop + downscale
    /// happen in one draw — the full-resolution square is never
    /// materialized. Drawing via `UIGraphicsImageRenderer` (rather than
    /// cropping `cgImage` directly) correctly respects `imageOrientation`
    /// — camera captures are frequently not `.up` at the raw pixel level.
    func squareCropped(maxDimension: CGFloat = .greatestFiniteMagnitude) -> UIImage {
        let pixels = pixelSize
        let shortSide = min(pixels.width, pixels.height)
        let side = min(shortSide, maxDimension).rounded()
        guard shortSide < max(pixels.width, pixels.height) || side < shortSide else { return self }
        let factor = side / shortSide
        let drawSize = CGSize(width: pixels.width * factor, height: pixels.height * factor)
        let origin = CGPoint(x: (side - drawSize.width) / 2, y: (side - drawSize.height) / 2)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: Self.pixelRendererFormat)
        return renderer.image { _ in
            draw(in: CGRect(origin: origin, size: drawSize))
        }
    }

    /// The one entry point both capture paths (camera + recents) use:
    /// square crop capped at the upload size, done off the main thread so
    /// the shutter doesn't freeze the UI.
    func preparedForInstant() async -> UIImage {
        await Task.detached(priority: .userInitiated) {
            self.squareCropped(maxDimension: InstantImageSpec.maxDimension)
        }.value
    }
}

enum InstantImageSpec {
    /// Longest side of an uploaded instant, in pixels — plenty for a
    /// widget tile or a full-screen viewer, small enough to upload fast.
    static let maxDimension: CGFloat = 1600
}
