import AppKit
import CoreGraphics
import Foundation
import QuickLookUI
import OSLog
import SwiftUI

@MainActor
final class PreviewViewController: NSViewController, @preconcurrency QLPreviewingController {
    private enum Content: Sendable {
        case windows(PreviewPayload?)
        case archive(CapeArchiveQuickLookSupport.Preview?)
        case limited(String?, String?)
    }

    private struct PreviewPayload: Sendable {
        let frames: [CGImage]
        let frameDuration: TimeInterval
        let width: Int
        let height: Int
    }

    private let logger = Logger(subsystem: "com.sdmj76.Mousecape.QuickLook", category: "PreviewProvider")
    private let imageView = NSImageView()
    private var animationFrames: [NSImage] = []
    private var animationTimer: Timer?
    private var currentFrameIndex = 0

    private var requestID: UInt64 = 0
    private var decodeTask: Task<Void, Never>?
    private var completion: ((Error?) -> Void)?
    private var pendingURL: URL?
    private var isPresented = false
    private var hostingView: NSView?
    private var animatedCells: [CapePreviewCell] = []
    private var windowsInterval: TimeInterval = 0

    isolated deinit {
        decodeTask?.cancel()
        animationTimer?.invalidate()
        completion?(CancellationError())
    }

    override func loadView() {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.clear.cgColor

        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.imageAlignment = .alignCenter
        // Do not upscale small cursor assets to avoid blur in a large preview window.
        imageView.imageScaling = .scaleProportionallyDown
        imageView.wantsLayer = true
        imageView.layer?.backgroundColor = NSColor.clear.cgColor
        imageView.layer?.magnificationFilter = .nearest
        imageView.layer?.minificationFilter = .nearest

        container.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            imageView.widthAnchor.constraint(lessThanOrEqualTo: container.widthAnchor),
            imageView.heightAnchor.constraint(lessThanOrEqualTo: container.heightAnchor),
        ])

        view = container
    }

    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        let previous = completion
        completion = handler
        decodeTask?.cancel()
        stopAnimation()
        animatedCells.removeAll()
        hostingView?.removeFromSuperview()
        hostingView = nil
        animationFrames.removeAll()
        currentFrameIndex = 0
        imageView.image = nil
        imageView.isHidden = false
        preferredContentSize = .zero
        pendingURL = url
        startDecode(url)
        previous?(CancellationError())
    }

    private func startDecode(_ url: URL) {
        requestID &+= 1
        let id = requestID
        let start = ProcessInfo.processInfo.systemUptime
        decodeTask = Task(priority: .userInitiated) { [weak self] in
            guard !Task.isCancelled else { return }
            let content = await Self.decode(url)
            guard let self, self.requestID == id, !Task.isCancelled else { return }
            self.decodeTask = nil
            self.pendingURL = nil
            self.display(content, url: url)
            let ms = Int((ProcessInfo.processInfo.systemUptime - start) * 1_000)
            self.logger.info("Preview prepared in \(ms) ms")
            let handler = self.completion
            self.completion = nil
            handler?(nil)
        }
    }

    @concurrent private static func decode(_ url: URL) async -> Content {
        if CapeArchiveQuickLookSupport.isCapeArchiveFile(url) {
            do {
                return .archive(try await CapeArchiveQuickLookSupport.shared.preview(at: url))
            } catch CapeArchive.Failure.limit(let name, let author) {
                return .limited(name, author)
            } catch {
                return .archive(nil)
            }
        }
        guard !Task.isCancelled else { return .windows(nil) }
        return .windows(autoreleasepool { decodePreviewPayload(for: url) })
    }

    private func display(_ content: Content, url: URL) {
        switch content {
        case .limited(let name, let author):
            preferredContentSize = NSSize(width: 640, height: 360)
            let title = name.flatMap { $0.isEmpty ? nil : $0 } ?? url.deletingPathExtension().lastPathComponent
            host(ContentUnavailableView {
                Label { Text(verbatim: title).lineLimit(2) } icon: { Image(systemName: "doc.richtext") }
            } description: {
                if let author, !author.isEmpty { Text(verbatim: author).lineLimit(1) }
                Text("This theme exceeds Quick Look limits. Open it in Mousecape.")
            })
        case .archive(let preview):
            preferredContentSize = NSSize(width: 640, height: 520)
            if let preview {
                let cells = preview.items.map(CapePreviewCell.init)
                animatedCells = cells.filter { $0.item.frames.count > 1 }
                host(CapeArchivePreviewView(preview: preview, cells: cells))
                logger.info("Archive: \(cells.count) cells, \(self.animatedCells.count) animated, \(preview.skipped) skipped, \(preview.staticFallbacks) static fallbacks, \(preview.bitmapBytes) bitmap bytes")
            } else {
                host(ContentUnavailableView("Invalid or unsupported .capez file.", systemImage: "exclamationmark.triangle"))
                logger.error("Invalid or unsupported archive")
            }
        case .windows(let payload):
            if let payload {
                animationFrames = payload.frames.map {
                    NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height))
                }
                imageView.image = animationFrames.first
                windowsInterval = payload.frameDuration
                logger.info("Windows cursor: \(payload.width)x\(payload.height), \(payload.frames.count) frames")
            } else {
                let fallback = fallbackImage(for: url)
                imageView.image = NSImage(cgImage: fallback, size: NSSize(width: fallback.width, height: fallback.height))
            }
        }
        startAnimation()
    }

    private func host<ContentView: View>(_ root: ContentView) {
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        host.translatesAutoresizingMaskIntoConstraints = false
        imageView.isHidden = true
        view.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.topAnchor.constraint(equalTo: view.topAnchor),
            host.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        hostingView = host
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        isPresented = true
        if let pendingURL, decodeTask == nil { startDecode(pendingURL) }
        startAnimation()
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        isPresented = false
        stopAnimation()
        if let decodeTask {
            requestID &+= 1
            decodeTask.cancel()
            self.decodeTask = nil
            // Keep the URL for a possible reappearance without a new prepare call.
            let handler = completion
            completion = nil
            handler?(CancellationError())
        }
    }

    private nonisolated static func decodePreviewPayload(for fileURL: URL) -> PreviewPayload? {
        let parsed: WindowsCursorParseResult
        do {
            // Stay within the 64 MiB Quick Look rasterization budget for animated .ani previews.
            parsed = try WindowsCursorParser.parse(fileURL: fileURL, maximumSheetPixels: 16 * 1024 * 1024)
        } catch {
            let logger = Logger(subsystem: "com.sdmj76.Mousecape.QuickLook", category: "PreviewProvider")
            logger.error("Windows cursor parse failed")
            return nil
        }

        let frames = extractFrames(from: parsed)
        guard !frames.isEmpty else { return nil }

        // Keep frame duration within a sensible range for smooth but stable playback.
        let interval = min(max(parsed.frameDuration, 1.0 / 60.0), 1.0)
        return PreviewPayload(
            frames: frames,
            frameDuration: interval,
            width: parsed.width,
            height: parsed.height
        )
    }

    private nonisolated static func extractFrames(from parsed: WindowsCursorParseResult) -> [CGImage] {
        if parsed.frameCount <= 1 {
            return [parsed.image]
        }

        var frames: [CGImage] = []
        let frameHeight = parsed.height
        let frameWidth = parsed.width
        guard frameHeight > 0, frameWidth > 0 else { return [parsed.image] }

        for index in 0..<parsed.frameCount {
            if Task.isCancelled { return [] }
            let y = index * frameHeight
            let rect = CGRect(x: 0, y: y, width: frameWidth, height: frameHeight)
            if let cropped = parsed.image.cropping(to: rect) {
                frames.append(cropped)
            }
        }

        return frames.isEmpty ? [parsed.image] : frames
    }

    private func startAnimation() {
        guard isPresented, animationTimer == nil else { return }
        let id = requestID
        let timer: Timer
        if hostingView != nil {
            guard let fastest = animatedCells.map({ $0.item.duration }).min() else { return }
            let fps = view.window?.screen?.maximumFramesPerSecond ?? 60
            let interval = max(fastest, 1 / Double(fps > 0 ? fps : 60))
            let start = ProcessInfo.processInfo.systemUptime
            timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.requestID == id, self.isPresented, self.hostingView != nil else { return }
                    let elapsed = ProcessInfo.processInfo.systemUptime - start
                    for cell in self.animatedCells { cell.tick(elapsed) }
                }
            }
        } else {
            guard animationFrames.count > 1 else { return }
            timer = Timer(timeInterval: windowsInterval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.requestID == id, self.isPresented, self.hostingView == nil,
                          self.animationFrames.count > 1 else { return }
                    self.currentFrameIndex = (self.currentFrameIndex + 1) % self.animationFrames.count
                    self.imageView.image = self.animationFrames[self.currentFrameIndex]
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
        logger.info("Animation started at \(timer.timeInterval) s per tick")
    }

    private func stopAnimation() {
        if animationTimer != nil { logger.info("Animation stopped") }
        animationTimer?.invalidate()
        animationTimer = nil
    }

    private func fallbackImage(for fileURL: URL) -> CGImage {
        let icon = NSWorkspace.shared.icon(forFile: fileURL.path)
        icon.size = NSSize(width: 256, height: 256)
        if let cg = icon.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return cg
        }

        let width = 128
        let height = 128
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            logger.fault("Failed to create fallback CGContext")
            // Return a minimal 1x1 transparent image as absolute last resort
            let pixel = Data([0, 0, 0, 0])
            guard let p = CGDataProvider(data: pixel as CFData),
                  let img = CGImage(width: 1, height: 1, bitsPerComponent: 8, bitsPerPixel: 32,
                                    bytesPerRow: 4, space: colorSpace,
                                    bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
                                    provider: p, decode: nil, shouldInterpolate: false,
                                    intent: .defaultIntent) else {
                // Truly impossible to fail with valid constant data, but satisfy the compiler
                fatalError("Cannot create 1x1 fallback CGImage")
            }
            return img
        }

        context.setFillColor(CGColor(gray: 0.85, alpha: 1.0))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setStrokeColor(CGColor(gray: 0.65, alpha: 1.0))
        context.setLineWidth(4)
        context.stroke(CGRect(x: 8, y: 8, width: width - 16, height: height - 16))
        guard let result = context.makeImage() else {
            logger.fault("Failed to create fallback image from CGContext")
            let pixel = Data([200, 200, 200, 255])
            let p = CGDataProvider(data: pixel as CFData)!
            return CGImage(width: 1, height: 1, bitsPerComponent: 8, bitsPerPixel: 32,
                           bytesPerRow: 4, space: colorSpace,
                           bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
                           provider: p, decode: nil, shouldInterpolate: false,
                           intent: .defaultIntent)!
        }
        return result
    }
}
