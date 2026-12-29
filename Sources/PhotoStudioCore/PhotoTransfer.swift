import Foundation

extension PhotoAsset {
    // Check fresh disk attributes so a stale browser cannot remove a replacement file.
    func validateSource() throws {
        let info = try FileManager.default.attributesOfItem(atPath: url.path)
        guard info[.type] as? FileAttributeType == .typeRegular,
              (info[.size] as? NSNumber)?.int64Value == byteSize,
              (info[.modificationDate] as? Date) == modifiedAt else {
            throw PhotoDecodeError("文件已变化，请刷新文件夹后重试。")
        }
    }
}

public enum PhotoTransfer: String, Sendable {
    case copy = "复制", move = "移动"

    public func execute(_ assets: [PhotoAsset], to folder: URL,
                        progress: ((Int) -> Void)? = nil) -> (completed: [PhotoAsset], failures: [TrashFailure]) {
        let files = FileManager.default
        var completed: [PhotoAsset] = []
        var failures: [TrashFailure] = []
        for asset in assets {
            if Task.isCancelled { break }
            do {
                try asset.validateSource()
                let destination = folder.appendingPathComponent(asset.name)
                // Both APIs refuse an occupied destination, including the source itself.
                switch self {
                case .copy: try files.copyItem(at: asset.url, to: destination)
                case .move: try files.moveItem(at: asset.url, to: destination)
                }
                completed.append(asset)
            } catch {
                failures.append(TrashFailure(name: asset.name, reason: error.localizedDescription))
            }
            progress?(completed.count + failures.count)
        }
        return (completed, failures)
    }
}
