import SwiftUI
import UIKit

final class ImageCacheManager: @unchecked Sendable {
    static let shared = ImageCacheManager()

    private let imageCache = NSCache<NSURL, UIImage>()
    private let colorCache = NSCache<NSURL, UIColor>()

    private init() {
        imageCache.countLimit = 220
        imageCache.totalCostLimit = 180 * 1024 * 1024
    }

    func image(for url: URL) -> UIImage? {
        imageCache.object(forKey: url as NSURL)
    }

    func store(_ image: UIImage, for url: URL) {
        let cost = Int(image.size.width * image.size.height * 4)
        imageCache.setObject(image, forKey: url as NSURL, cost: cost)
    }

    func dominantColor(for url: URL) -> Color? {
        colorCache.object(forKey: url as NSURL).map(Color.init(uiColor:))
    }

    func extractAndStoreDominantColor(from image: UIImage, for url: URL) -> Color {
        if let cached = colorCache.object(forKey: url as NSURL) {
            return Color(uiColor: cached)
        }
        let uiColor = computeAverageColor(image) ?? UIColor(red: 0.16, green: 0.24, blue: 0.45, alpha: 1)
        colorCache.setObject(uiColor, forKey: url as NSURL)
        return Color(uiColor: uiColor)
    }

    func clearAll() {
        imageCache.removeAllObjects()
        colorCache.removeAllObjects()
    }

    private func computeAverageColor(_ image: UIImage) -> UIColor? {
        guard let cgImage = image.cgImage else { return nil }
        let width = 8
        let height = 8
        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * width
        var pixelData = [UInt8](repeating: 0, count: width * height * bytesPerPixel)

        guard let context = CGContext(
            data: &pixelData,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        var rTotal = 0.0
        var gTotal = 0.0
        var bTotal = 0.0
        let count = Double(width * height)

        for i in stride(from: 0, to: pixelData.count, by: 4) {
            rTotal += Double(pixelData[i]) / 255.0
            gTotal += Double(pixelData[i + 1]) / 255.0
            bTotal += Double(pixelData[i + 2]) / 255.0
        }

        // Boost saturation slightly so ambient backlight feels rich on OLED TVs
        var hue: CGFloat = 0
        var sat: CGFloat = 0
        var bri: CGFloat = 0
        var alpha: CGFloat = 1
        let avg = UIColor(red: rTotal / count, green: gTotal / count, blue: bTotal / count, alpha: 1)
        avg.getHue(&hue, saturation: &sat, brightness: &bri, alpha: &alpha)
        return UIColor(hue: hue, saturation: min(max(sat * 1.35, 0.35), 0.85), brightness: min(max(bri * 1.15, 0.35), 0.72), alpha: 1)
    }
}

struct AsyncCachedImage<Placeholder: View>: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    var onDominantColor: ((Color) -> Void)? = nil
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var loadedImage: UIImage?

    var body: some View {
        Group {
            if let image = loadedImage {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            await load()
        }
    }

    private func load() async {
        guard let url else {
            loadedImage = nil
            return
        }

        if let cached = ImageCacheManager.shared.image(for: url) {
            loadedImage = cached
            if let onDominantColor {
                let color = ImageCacheManager.shared.extractAndStoreDominantColor(from: cached, for: url)
                onDominantColor(color)
            }
            return
        }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            guard !Task.isCancelled, let uiImage = UIImage(data: data) else { return }
            ImageCacheManager.shared.store(uiImage, for: url)
            loadedImage = uiImage
            if let onDominantColor {
                let color = ImageCacheManager.shared.extractAndStoreDominantColor(from: uiImage, for: url)
                onDominantColor(color)
            }
        } catch {
            // Leave placeholder visible on transient image error
        }
    }
}
