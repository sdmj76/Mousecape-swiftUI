//
//  CapeMetadata.swift
//  MousecapeHelper
//

import Foundation

/// Decode only what the caller needs. In particular, a menu refresh must not
/// materialize all the image representations in the user's library.
nonisolated enum CapeMetadata {
    static var directory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Mousecape/capes", isDirectory: true)
            .standardizedFileURL
    }

    static func url(for identifier: String) -> URL? {
        guard !identifier.isEmpty, !identifier.contains("/"), !identifier.utf8.contains(0),
              let directory else { return nil }
        let url = directory.appendingPathComponent(identifier, isDirectory: false)
            .appendingPathExtension("cape").standardizedFileURL
        guard url.path.hasPrefix(directory.path + "/") else { return nil }
        return url
    }

    private struct Name: Decodable {
        let capeName: String
        enum CodingKeys: String, CodingKey { case capeName = "CapeName" }
    }

    private struct Animation: Decodable {
        struct Cursor: Decodable {
            let frameCount: Int?
            enum CodingKeys: String, CodingKey { case frameCount = "FrameCount" }
        }
        let cursors: [String: Cursor]
        enum CodingKeys: String, CodingKey { case cursors = "Cursors" }
    }

    static func name(at url: URL) -> String? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let name = try? PropertyListDecoder().decode(Name.self, from: data).capeName
        else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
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
            let name = autoreleasepool { CapeMetadata.name(at: standardizedURL) } ?? MenuBarCape.displayName(fromIdentifier: identifier)
            let cape = MenuBarCape(identifier: identifier, name: name)
            updated[standardizedURL] = Entry(modified: modified, size: size, cape: cape)
        }
        cache = updated
        return updated.values.map(\.cape).sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
}
