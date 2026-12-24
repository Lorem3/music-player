import AppKit
import CoreImage
import ImageIO
import MusicCore
import SwiftUI

@MainActor
private enum BlurredArtworkCache {
    private static let cache = NSCache<NSString, NSImage>()
    private static let context = CIContext()

    static func blurred(
        key: String,
        cgImage: CGImage?,
        maxPixel: CGFloat,
        radius: CGFloat
    ) -> NSImage? {
        if let cached = cache.object(forKey: key as NSString) {
            return cached
        }
        guard let cgImage else { return nil }

        let longest = CGFloat(max(cgImage.width, cgImage.height))
        let scale = min(1, maxPixel / max(longest, 1))
        let source = CIImage(cgImage: cgImage)
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let extent = source.extent.insetBy(dx: radius, dy: radius)
        guard extent.width > 1, extent.height > 1 else { return nil }

        let output = source
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
            .cropped(to: extent)
        guard let cgOutput = context.createCGImage(output, from: extent) else { return nil }

        let image = NSImage(cgImage: cgOutput, size: NSSize(width: extent.width, height: extent.height))
        cache.setObject(image, forKey: key as NSString)
        return image
    }

    static func remoteThumbnail(_ url: URL, maxPixel: Int) async -> CGImage? {
        let scaled = CoverArt.highRes(url) ?? url
        guard let (data, _) = try? await URLSession.shared.data(from: scaled) else { return nil }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

/// Renders a downscaled, pre-blurred artwork stretched to fill. Avoids the
/// full-window live Gaussian blur that forces large GPU render targets.
struct BlurredArtworkView: View {
    var artwork: NSImage?
    var coverURL: URL?
    var opacity: Double
    var saturation: Double
    var maxPixel: CGFloat = 72
    var radius: CGFloat = 9

    @State private var blurred: NSImage?

    private var sourceKey: String {
        if let artwork {
            return "art:\(ObjectIdentifier(artwork).hashValue)-\(Int(maxPixel))-\(Int(radius))"
        }
        if let coverURL {
            return "url:\(coverURL.absoluteString)-\(Int(maxPixel))-\(Int(radius))"
        }
        return "none"
    }

    var body: some View {
        GeometryReader { proxy in
            if let blurred {
                Image(nsImage: blurred)
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                    .opacity(opacity)
                    .saturation(saturation)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.5), value: blurred)
        .task(id: sourceKey) {
            await load()
        }
    }

    private func load() async {
        if let artwork {
            let cgImage = artwork.cgImage(forProposedRect: nil, context: nil, hints: nil)
            blurred = BlurredArtworkCache.blurred(
                key: sourceKey,
                cgImage: cgImage,
                maxPixel: maxPixel,
                radius: radius
            )
            return
        }
        guard let coverURL else {
            blurred = nil
            return
        }
        if let cached = BlurredArtworkCache.blurred(
            key: sourceKey,
            cgImage: nil,
            maxPixel: maxPixel,
            radius: radius
        ) {
            blurred = cached
            return
        }
        let thumbnail = await BlurredArtworkCache.remoteThumbnail(coverURL, maxPixel: Int(maxPixel))
        guard !Task.isCancelled else { return }
        blurred = BlurredArtworkCache.blurred(
            key: sourceKey,
            cgImage: thumbnail,
            maxPixel: maxPixel,
            radius: radius
        )
    }
}
