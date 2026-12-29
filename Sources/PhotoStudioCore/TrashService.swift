import Foundation

public struct DeletePlan: Identifiable, Sendable {
    public let id = UUID()
    public let primary: PhotoAsset
    public let additional: [PhotoAsset]
    public let companions: [PhotoAsset]
    public init(primary: PhotoAsset, allAssets: [PhotoAsset]) {
        self.primary = primary
        additional = []
        self.companions = primary.isRaw ? [] : allAssets.filter {
            $0.isRaw && $0.stem == primary.stem &&
            $0.url.deletingLastPathComponent() == primary.url.deletingLastPathComponent()
        }
    }
    public init(primary: PhotoAsset, additional: [PhotoAsset]) {
        self.primary = primary
        self.additional = additional
        companions = []
    }
    public func targets(includeRaw: Bool) -> [PhotoAsset] {
        [primary] + additional + (includeRaw ? companions : [])
    }
}

public struct TrashFailure: Sendable {
    public let name: String
    public let reason: String
}
public struct TrashEntry: Sendable {
    public let original: URL
    public let destination: URL
    private let identity: [UInt64]?

    init(original: URL, destination: URL) {
        self.original = original
        self.destination = destination
        identity = Self.identity(at: destination)
    }
    private static func identity(at url: URL) -> [UInt64]? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              attrs[.type] as? FileAttributeType == .typeRegular,
              let volume = attrs[.systemNumber] as? NSNumber,
              let file = attrs[.systemFileNumber] as? NSNumber,
              let size = attrs[.size] as? NSNumber,
              let date = attrs[.modificationDate] as? Date else { return nil }
        return [volume.uint64Value, file.uint64Value, size.uint64Value, date.timeIntervalSince1970.bitPattern]
    }
    func restore() throws {
        guard let identity, identity == Self.identity(at: destination) else {
            throw PhotoDecodeError("废纸篓中的文件不可访问或已变化，请在访达中检查。")
        }
        // moveItem fails if a file already occupies the original location.
        try FileManager.default.moveItem(at: destination, to: original)
    }
}

public struct TrashResult: Sendable {
    public var trashed: Set<URL> = []
    public var entries: [TrashEntry] = []
    public var failures: [TrashFailure] = []
}

public enum TrashService {
    public static func execute(_ plan: DeletePlan, includeRaw: Bool) -> TrashResult {
        move(plan, includeRaw: includeRaw, validate: true) { url in
            var destination: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &destination)
            return destination as URL?
        }
    }

    public static func execute(_ plan: DeletePlan, includeRaw: Bool,
                               trash: (URL) throws -> Void) -> TrashResult {
        move(plan, includeRaw: includeRaw) { url in
            try trash(url)
            return nil
        }
    }

    static func move(_ plan: DeletePlan, includeRaw: Bool, validate: Bool = false, trash: (URL) throws -> URL?) -> TrashResult {
        var result = TrashResult()
        for asset in plan.targets(includeRaw: includeRaw) {
            do {
                if validate { try asset.validateSource() }
                if let destination = try trash(asset.url) {
                    result.entries.append(TrashEntry(original: asset.url, destination: destination))
                }
                result.trashed.insert(asset.id)
            } catch {
                result.failures.append(TrashFailure(name: asset.name, reason: error.localizedDescription))
                if plan.additional.isEmpty && asset.id == plan.primary.id { break }
            }
        }
        return result
    }

    public static func restore(_ entries: [TrashEntry]) -> (pending: [TrashEntry], failures: [TrashFailure]) {
        var pending: [TrashEntry] = []
        var failures: [TrashFailure] = []
        for entry in entries {
            do { try entry.restore() }
            catch {
                pending.append(entry)
                failures.append(TrashFailure(name: entry.original.lastPathComponent, reason: error.localizedDescription))
            }
        }
        return (pending, failures)
    }
}
