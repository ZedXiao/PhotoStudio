import Foundation
import UniformTypeIdentifiers

public enum PhotoFormats {
    public static let rawExtensions: Set<String> = [
        "3fr", "ari", "arw", "bay", "cap", "cr2", "cr3", "crw", "dcr", "dcs", "dng", "drf",
        "eip", "erf", "fff", "gpr", "iiq", "k25", "kdc", "mdc", "mef", "mos", "mrw", "nef",
        "nrw", "obm", "orf", "pef", "ptx", "pxn", "r3d", "raf", "raw", "rwl", "rw2", "rwz",
        "sr2", "srf", "srw", "sti", "x3f"
    ]
    public static let imageExtensions: Set<String> = ["jpg", "jpeg", "jpe", "heic", "heif", "png", "tif", "tiff", "bmp", "gif", "webp", "avif", "jxl"]
    public static func isRaw(_ url: URL) -> Bool {
        rawExtensions.contains(url.pathExtension.lowercased()) ||
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .rawImage) == true
    }
    public static func isSupported(_ url: URL) -> Bool {
        isRaw(url) || imageExtensions.contains(url.pathExtension.lowercased())
    }
}

public struct PhotoAsset: Identifiable, Hashable, Sendable {
    public let url: URL
    public let isRaw: Bool
    public let byteSize: Int64
    public let modifiedAt: Date
    public var id: URL { url }
    public var name: String { url.lastPathComponent }
    public var format: String { url.pathExtension.uppercased() }
    public var stem: String { url.deletingPathExtension().lastPathComponent }
    public var basePath: String { url.deletingPathExtension().path }
    public var cacheKey: String { "\(url.path)|\(modifiedAt.timeIntervalSince1970)|\(byteSize)" }

    public init(url: URL, byteSize: Int64 = 0, modifiedAt: Date = .distantPast) {
        self.url = url.standardizedFileURL
        self.isRaw = PhotoFormats.isRaw(url)
        self.byteSize = byteSize
        self.modifiedAt = modifiedAt
    }
}

public struct FolderSnapshot: Sendable {
    public let assets: [PhotoAsset]
    public let warnings: [String]
    public let subdirectories: [URL]
    private let photosByBasePath: [String: [PhotoAsset]]
    public init(assets: [PhotoAsset], warnings: [String] = [], subdirectories: [URL] = []) {
        self.assets = assets; self.warnings = warnings; self.subdirectories = subdirectories
        // Use the full scan, including hidden RAWs, but skip the index for single-format folders.
        if assets.contains(where: \.isRaw), assets.contains(where: { !$0.isRaw }) {
            photosByBasePath = Dictionary(grouping: assets) { $0.basePath }
        } else {
            photosByBasePath = [:]
        }
    }

    public func reviewTargets(for selected: [PhotoAsset], syncToRaw: Bool, syncFromRaw: Bool) -> [PhotoAsset] {
        guard syncToRaw || syncFromRaw, !photosByBasePath.isEmpty else { return selected }
        var targets = selected
        var seen = Set(selected.map(\.id))
        // Only explicit selections can initiate a sync, even when both directions are on.
        for asset in selected {
            guard asset.isRaw ? syncFromRaw : syncToRaw else { continue }
            let base = asset.basePath
            for companion in photosByBasePath[base] ?? [] where companion.isRaw != asset.isRaw {
                if seen.insert(companion.id).inserted { targets.append(companion) }
            }
        }
        return targets
    }

    public func stack(for asset: PhotoAsset) -> [PhotoAsset] {
        guard let files = photosByBasePath[asset.basePath],
              files.contains(where: \.isRaw), files.contains(where: { !$0.isRaw }) else { return [] }
        return files
    }

    public func grouped(expanded: Set<String>) -> [PhotoAsset] {
        guard !photosByBasePath.isEmpty else { return assets }
        return assets.filter { asset in
            let files = stack(for: asset)
            if files.isEmpty || expanded.contains(asset.basePath) { return true }
            let cover = files.first { ["JPEG", "JPG", "JPE"].contains($0.format) } ?? files.first { !$0.isRaw }
            return asset.id == cover?.id
        }
    }

    public func visible(includeRaw: Bool) -> [PhotoAsset] {
        includeRaw ? assets : assets.filter { !$0.isRaw }
    }
}

public enum PhotoSelection {
    public static func afterRemoving(_ removed: Set<URL>, from assets: [PhotoAsset], selected: URL?) -> URL? {
        let remaining = assets.filter { !removed.contains($0.id) }
        if let selected, remaining.contains(where: { $0.id == selected }) { return selected }
        guard let index = assets.firstIndex(where: { $0.id == selected }) else { return remaining.first?.id }
        return assets[index...].first { !removed.contains($0.id) }?.id ?? remaining.last?.id
    }
}
