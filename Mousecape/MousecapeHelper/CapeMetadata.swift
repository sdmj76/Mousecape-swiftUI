//
//  CapeMetadata.swift
//  MousecapeHelper
//

import Foundation
import ImageIO

/// Decode only what the caller needs. In particular, a menu refresh must not
/// materialize all the image representations in the user's library.
nonisolated enum CapeMetadata {
    static var directory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Mousecape/capes", isDirectory: true)
            .standardizedFileURL
    }

    static func url(for identifier: String) -> URL? {
        guard !identifier.isEmpty, !identifier.contains("/"), !identifier.contains(".."), !identifier.utf8.contains(0),
              let directory else { return nil }
        let url = directory.appendingPathComponent(identifier, isDirectory: false)
            .appendingPathExtension("cape").standardizedFileURL
        guard url.path.hasPrefix(directory.path + "/") else { return nil }
        return url
    }

    private struct Header: Decodable {
        let capeName: String?
        let usable: Bool
        enum Keys: String, CodingKey {
            case name = "CapeName", cursors = "Cursors", images = "Representations", frames = "FrameCount"
            case width = "PointsWide", height = "PointsHigh", x = "HotSpotX", y = "HotSpotY", duration = "FrameDuration"
        }
        struct ID: CodingKey {
            let stringValue: String
            init(stringValue: String) { self.stringValue = stringValue }
            var intValue: Int? { nil }
            init?(intValue: Int) { return nil }
        }

        init(from decoder: Decoder) throws {
            let root = try decoder.container(keyedBy: Keys.self)
            capeName = try root.decodeIfPresent(String.self, forKey: .name)
            let cursors = try root.nestedContainer(keyedBy: ID.self, forKey: .cursors)
            for key in cursors.allKeys where !key.stringValue.isEmpty {
                guard let cursor = try? cursors.nestedContainer(keyedBy: Keys.self, forKey: key),
                      let count = try? cursor.decode(Int.self, forKey: .frames), (1...512).contains(count),
                      let duration = try? cursor.decode(Double.self, forKey: .duration),
                      duration >= 0, (duration * Double(count)).isFinite,
                      let w = try? cursor.decode(Double.self, forKey: .width), w.isFinite,
                      let h = try? cursor.decode(Double.self, forKey: .height), h.isFinite,
                      let x = try? cursor.decode(Double.self, forKey: .x), x >= 0, x < w,
                      let y = try? cursor.decode(Double.self, forKey: .y), y >= 0, y < h,
                      var images = try? cursor.nestedUnkeyedContainer(forKey: .images) else { continue }
                while !images.isAtEnd {
                    guard let bytes = try? images.decode(Data.self) else { break }
                    let valid = autoreleasepool {
                        let options = [kCGImageSourceShouldCache: false] as CFDictionary
                        guard let source = CGImageSourceCreateWithData(bytes as CFData, options),
                              CGImageSourceGetStatus(source) == .statusComplete,
                              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
                              let width = props[kCGImagePropertyPixelWidth] as? Int,
                              let rows = props[kCGImagePropertyPixelHeight] as? Int else { return false }
                        return width > 0 && rows > 0 && rows.isMultiple(of: count)
                    }
                    if valid { usable = true; return }
                }
            }
            usable = false
        }
    }

    private struct Animation: Decodable {
        struct Cursor: Decodable {
            let frameCount: Int?
            enum CodingKeys: String, CodingKey { case frameCount = "FrameCount" }
        }
        let cursors: [String: Cursor]
        enum CodingKeys: String, CodingKey { case cursors = "Cursors" }
    }

    static func usableName(at url: URL) -> String? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let header = try? PropertyListDecoder().decode(Header.self, from: data), header.usable
        else { return nil }
        let name = header.capeName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? MenuBarCape.displayName(fromIdentifier: url.deletingPathExtension().lastPathComponent) : name
    }

    static func preferredIdentifier(_ choices: [String?]) -> String? {
        choices.compactMap { $0 }.first { identifier in
            guard let file = url(for: identifier) else { return false }
            return usableName(at: file) != nil
        }
    }

    static func containsLongAnimation(in data: Data) throws -> Bool {
        let metadata = try PropertyListDecoder().decode(Animation.self, from: data)
        return metadata.cursors.values.contains { ($0.frameCount ?? 0) > 24 }
    }
}

nonisolated struct MenuBarCape: Identifiable, Hashable, Sendable {
    let identifier: String
    let name: String

    var id: String { identifier }

    static func displayName(fromIdentifier identifier: String) -> String {
        identifier
            .split(separator: ".")
            .last
            .map(String.init) ?? identifier
    }
}

actor CapeCatalog {
    private struct Entry {
        let modified: Date
        let size: Int
        let cape: MenuBarCape
    }
    private var cache: [URL: Entry] = [:]

    func loadInstalledCapes() -> [MenuBarCape] {
        guard let capesDirectory = CapeMetadata.directory else { return [] }
        let fileManager = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]
        guard let capeURLs = try? fileManager.contentsOfDirectory(
            at: capesDirectory,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let directoryPath = capesDirectory.standardizedFileURL.path
        var updated: [URL: Entry] = [:]
        for url in capeURLs {
            if Task.isCancelled { return [] }
            guard let info = try? url.resourceValues(forKeys: keys), info.isRegularFile == true,
                  let modified = info.contentModificationDate, let size = info.fileSize else { continue }
            guard url.pathExtension == "cape" else { continue }
            let standardizedURL = url.standardizedFileURL
            guard standardizedURL.path.hasPrefix(directoryPath + "/"),
                  fileManager.isReadableFile(atPath: standardizedURL.path)
            else { continue }
            if let entry = cache[standardizedURL], entry.modified == modified, entry.size == size {
                updated[standardizedURL] = entry
                continue
            }

            let identifier = standardizedURL.deletingPathExtension().lastPathComponent
            guard CapeMetadata.url(for: identifier) != nil,
                  let name = autoreleasepool(invoking: { CapeMetadata.usableName(at: standardizedURL) }) else { continue }
            let cape = MenuBarCape(identifier: identifier, name: name)
            updated[standardizedURL] = Entry(modified: modified, size: size, cape: cape)
        }
        cache = updated
        return updated.values.map(\.cape).sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
}
