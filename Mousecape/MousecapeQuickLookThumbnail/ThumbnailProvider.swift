import AppKit
import CoreGraphics
import Foundation
import ImageIO
import OSLog
@preconcurrency import QuickLookThumbnailing
import UniformTypeIdentifiers

private struct HandlerBox: @unchecked Sendable {
    let handler: (QLThumbnailReply?, Error?) -> Void

    @MainActor func call(_ reply: QLThumbnailReply?, _ error: Error?) {
        if Task.isCancelled { handler(nil, CancellationError()) }
        else { handler(reply, error) }
    }
}

// QLThumbnailProvider has no cancellation callback. Supersede identical
// requests only, keeping different sizes and files independent.
private final class ThumbnailTasks: @unchecked Sendable {
    struct Key: Hashable, Sendable {
        let url: URL
        let maximum, minimum: CGSize
        let scale: CGFloat
    }

    private let lock = NSLock()
    private var tasks: [Key: (id: UUID, task: Task<Void, Never>)] = [:]

    func start(_ key: Key, work: @escaping @Sendable () async -> Void) {
        let id = UUID()
        let previous = lock.withLock {
            let task = Task.detached(priority: .userInitiated) { [weak self] in
                await work()
                self?.finish(key, id: id)
            }
            return tasks.updateValue((id, task), forKey: key)
        }
        previous?.task.cancel()
    }

    private func finish(_ key: Key, id: UUID) {
        lock.withLock {
            if tasks[key]?.id == id { tasks[key] = nil }
        }
    }

    deinit { for entry in tasks.values { entry.task.cancel() } }
}

final class ThumbnailProvider: QLThumbnailProvider {
    private let requests = ThumbnailTasks()

    override func provideThumbnail(for request: QLFileThumbnailRequest, _ handler: @escaping (QLThumbnailReply?, Error?) -> Void) {
        let handlerBox = HandlerBox(handler: handler)
        let url = request.fileURL
        let maximum = request.maximumSize
        let minimum = request.minimumSize
        let scale = request.scale
        requests.start(.init(url: url, maximum: maximum, minimum: minimum, scale: scale)) {
            guard !Task.isCancelled else { return await handlerBox.call(nil, nil) }
            if CapeArchiveQuickLookSupport.isCapeArchiveFile(url) {
                let side = min(maximum.width, maximum.height)
                guard side.isFinite, side > 0, scale.isFinite, scale > 0,
                      maximum.width >= minimum.width, maximum.height >= minimum.height else {
                    await MainActor.run { handlerBox.call(nil, nil) }
                    return
                }
                // Request a context in points and budget the source bitmap in pixels.
                let pixels = Int(min(1024, max(1, (side * scale).rounded(.up))))
                let collage = try? await CapeArchiveQuickLookSupport.shared.thumbnail(at: url, pixels: pixels)
                guard !Task.isCancelled else { return await handlerBox.call(nil, nil) }
                let size = CGSize(width: max(side, minimum.width), height: max(side, minimum.height))
                let icon: CGImage
                if let collage {
                    icon = collage
                } else {
                    icon = await Self.fallbackImage(for: url)
                }
                // Quick Look invokes this block on its own reply queue, outside MainActor.
                let draw: @Sendable (CGContext) -> Bool = { context in
                    CapeArchiveQuickLookSupport.drawThumbnail(icon, in: context)
                }
                await MainActor.run {
                    let reply = QLThumbnailReply(contextSize: size, drawing: draw)
                    let logger = Logger(subsystem: "com.sdmj76.Mousecape.QuickLookThumbnail", category: "Thumbnail")
                    logger.info("Archive thumbnail: \(pixels) px, fallback: \(collage == nil)")
                    handlerBox.call(reply, nil)
                }
                return
            }

            let image: CGImage
            if let firstFrame = try? WindowsCursorParser.parseFirstFrame(fileURL: url) {
                image = firstFrame
            } else {
                image = await Self.fallbackImage(for: url)
            }

            guard !Task.isCancelled else { return await handlerBox.call(nil, nil) }
            let finalImage = Self.trimForegroundBounds(from: image) ?? image

            // Write to temporary PNG and let the system render it natively
            let tempURL = URL(fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension("png")

            guard Self.writePNG(finalImage, to: tempURL) else {
                return await handlerBox.call(nil, nil)
            }

            await MainActor.run {
                handlerBox.call(QLThumbnailReply(imageFileURL: tempURL), nil)
            }

            DispatchQueue.global().asyncAfter(deadline: .now() + 30) {
                try? FileManager.default.removeItem(at: tempURL)
            }
        }
    }

    private static func writePNG(_ image: CGImage, to url: URL) -> Bool {
        guard let dest = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.png.identifier as CFString, 1, nil
        ) else {
            return false
        }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest)
    }

    @MainActor private static func fallbackImage(for fileURL: URL) -> CGImage {
        let icon = NSWorkspace.shared.icon(forFile: fileURL.path)
        icon.size = NSSize(width: 256, height: 256)
        if let cg = icon.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return cg
        }
        // 1x1 transparent pixel as absolute last resort
        let pixel = Data([0, 0, 0, 0])
        let p = CGDataProvider(data: pixel as CFData)!
        return CGImage(width: 1, height: 1, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: p, decode: nil, shouldInterpolate: false,
                       intent: .defaultIntent)!
    }

    private static func trimForegroundBounds(from image: CGImage) -> CGImage? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }

        // Skip trimming for unusually large images to stay within the system time budget.
        guard width * height <= 512 * 512 else { return nil }

        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }

        let pixels = data.bindMemory(to: UInt8.self, capacity: bytesPerRow * height)

        // Estimate background color from the 4 corners. This helps with cursor frames
        // where alpha may be fully opaque but visual content still occupies a small region.
        func pixelAt(x: Int, y: Int) -> (UInt8, UInt8, UInt8, UInt8) {
            let offset = y * bytesPerRow + x * bytesPerPixel
            return (pixels[offset], pixels[offset + 1], pixels[offset + 2], pixels[offset + 3])
        }
        let corners = [
            pixelAt(x: 0, y: 0),
            pixelAt(x: max(0, width - 1), y: 0),
            pixelAt(x: 0, y: max(0, height - 1)),
            pixelAt(x: max(0, width - 1), y: max(0, height - 1)),
        ]
        let bgR = Int(corners.map { Int($0.0) }.reduce(0, +) / max(1, corners.count))
        let bgG = Int(corners.map { Int($0.1) }.reduce(0, +) / max(1, corners.count))
        let bgB = Int(corners.map { Int($0.2) }.reduce(0, +) / max(1, corners.count))
        let bgA = Int(corners.map { Int($0.3) }.reduce(0, +) / max(1, corners.count))

        var minX = width
        var minY = height
        var maxX = -1
        var maxY = -1

        for y in 0..<height {
            for x in 0..<width {
                let offset = y * bytesPerRow + x * bytesPerPixel
                let r = Int(pixels[offset])
                let g = Int(pixels[offset + 1])
                let b = Int(pixels[offset + 2])
                let a = Int(pixels[offset + 3])

                // Foreground when it is sufficiently visible and differs from background.
                let colorDelta = abs(r - bgR) + abs(g - bgG) + abs(b - bgB) + abs(a - bgA)
                let isForeground = (a > 16 && colorDelta > 20) || (a > 48 && bgA < 12)

                if isForeground {
                    minX = min(minX, x)
                    minY = min(minY, y)
                    maxX = max(maxX, x)
                    maxY = max(maxY, y)
                }
            }
        }

        guard maxX >= minX, maxY >= minY else {
            return nil
        }

        let cropRect = CGRect(
            x: minX,
            y: minY,
            width: maxX - minX + 1,
            height: maxY - minY + 1
        )
        return image.cropping(to: cropRect)
    }
}

