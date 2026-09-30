import UIKit
import CoreGraphics

/// Lock-screen widgets are drawn in the system's "vibrant" mode: the
/// rendered content is used as a single-colour mask (its alpha channel),
/// so an opaque JPEG comes out as a flat solid shape. Converting the
/// photo to white pixels whose alpha is the photo's luminance makes the
/// system tint reproduce the picture as a light-on-dark monochrome image.
enum LockScreenImage {
    static func vibrantMask(from image: UIImage) -> UIImage? {
        guard let source = image.cgImage else { return nil }
        let width = source.width
        let height = source.height
        guard width > 0, height > 0 else { return nil }

        var luminance = [UInt8](repeating: 0, count: width * height)
        let drew: Bool = luminance.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drew else { return nil }

        // Premultiplied white: every colour channel equals alpha. The
        // gamma lift keeps darker photos from vanishing against the
        // wallpaper.
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for index in 0..<(width * height) {
            let value = pow(Double(luminance[index]) / 255, 0.75)
            let byte = UInt8(max(0, min(1, value)) * 255)
            let offset = index * 4
            pixels[offset] = byte
            pixels[offset + 1] = byte
            pixels[offset + 2] = byte
            pixels[offset + 3] = byte
        }

        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let output = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ) else { return nil }
        return UIImage(cgImage: output)
    }
}
