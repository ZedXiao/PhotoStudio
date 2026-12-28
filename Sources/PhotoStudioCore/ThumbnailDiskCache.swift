import Foundation
import CryptoKit
import ImageIO

/// All file access runs on the thumbnail workers or a utility queue.
public final class ThumbnailDiskCache: @unchecked Sendable {
    private let folder: URL
    private let limit: Int
    private let lock = NSLock()
    private var writesBeforeTrim = 0

    public init(folder: URL, limit: Int = 512 * 1024 * 1024) {
        self.folder = folder
        self.limit = limit
    }

    private func path(_ key: String) -> URL {
        let hash = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(hash + ".thumb")
    }

    public func read(_ key: String) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(path(key) as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    public func write(_ image: CGImage, for key: String) {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(target, image, nil)
        guard CGImageDestinationFinalize(target), data.length <= limit else { return }
        lock.lock(); defer { lock.unlock() }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try (data as Data).write(to: path(key), options: .atomic)
            writesBeforeTrim -= 1
            if writesBeforeTrim <= 0 {
                trim()
                writesBeforeTrim = 64
            }
        } catch { /* A read-only or full cache never prevents browsing. */ }
    }

    public func remove(_ key: String) {
        lock.lock(); defer { lock.unlock() }
        try? FileManager.default.removeItem(at: path(key))
    }

    private func trim() {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)) else { return }
        var total = 0
        var files: [(URL, Date, Int)] = []
        for url in urls where url.pathExtension == "thumb" {
            guard let info = try? url.resourceValues(forKeys: keys), info.isRegularFile == true else { continue }
            let size = info.fileSize ?? 0
            total += size
            files.append((url, info.contentModificationDate ?? .distantPast, size))
        }
        guard total > limit else { return }
        for (url, _, size) in files.sorted(by: { $0.1 < $1.1 }) {
            try? FileManager.default.removeItem(at: url)
            total -= size
            if total <= limit * 9 / 10 { break }
        }
    }
}
