import Foundation
import AppKit
import PhotoStudioCore

final class ImagePipeline: @unchecked Sendable {
    static let shared = ImagePipeline()
    private final class PhotoBox: NSObject {
        let photo: DecodedPhoto
        init(_ photo: DecodedPhoto) { self.photo = photo }
    }
    private final class ThumbnailBox: NSObject {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }
    private let decoder = StandardPhotoDecoder()
    private let photos = NSCache<NSString, PhotoBox>()
    private let thumbnails = NSCache<NSString, ThumbnailBox>()
    private let disk = ThumbnailDiskCache(folder: URL.cachesDirectory
        .appending(path: "app.photostudio.mac/thumbnails-v1", directoryHint: .isDirectory))
    private let previewQueue = OperationQueue()
    private let fullQueue = OperationQueue()
    private let thumbnailQueue = OperationQueue()
    let cacheBudget = min(512 * 1024 * 1024, Int(ProcessInfo.processInfo.physicalMemory / 8))

    private init() {
        photos.totalCostLimit = cacheBudget
        thumbnails.totalCostLimit = 64 * 1024 * 1024
        fullQueue.name = "PhotoStudio.FullImage"; fullQueue.maxConcurrentOperationCount = 1
        fullQueue.qualityOfService = .userInitiated
        previewQueue.maxConcurrentOperationCount = 1
        previewQueue.qualityOfService = .userInitiated
        thumbnailQueue.name = "PhotoStudio.Thumbnails"; thumbnailQueue.maxConcurrentOperationCount = 2
        thumbnailQueue.qualityOfService = .utility
    }
    func load(_ asset: PhotoAsset, cancellation: DecodeCancellation, prefetch: Bool = false) async throws -> DecodedPhoto {
        if let cached = photos.object(forKey: asset.cacheKey as NSString) { try cancellation.check(); return cached.photo }
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                let operation = BlockOperation { [self] in
                    autoreleasepool {
                        do {
                            try cancellation.check()
                            if let cached = photos.object(forKey: asset.cacheKey as NSString) {
                                continuation.resume(returning: cached.photo); return
                            }
                            let photo = try decoder.decode(asset, cancellation: cancellation)
                            try cancellation.check()
                            if photo.byteCost <= cacheBudget { photos.setObject(PhotoBox(photo), forKey: asset.cacheKey as NSString, cost: photo.byteCost) }
                            continuation.resume(returning: photo)
                        } catch { continuation.resume(throwing: error) }
                    }
                }
                operation.queuePriority = prefetch ? .veryLow : .veryHigh
                fullQueue.addOperation(operation)
            }
        }, onCancel: { cancellation.cancel() })
    }
    func cachedPhoto(_ asset: PhotoAsset) -> DecodedPhoto? {
        photos.object(forKey: asset.cacheKey as NSString)?.photo
    }
    func cachedThumbnail(_ asset: PhotoAsset) -> CGImage? {
        thumbnails.object(forKey: asset.cacheKey as NSString)?.image
    }
    func thumbnail(_ asset: PhotoAsset, forPreview: Bool = false) async -> CGImage? {
        if let image = cachedThumbnail(asset) { return image }
        let token = DecodeCancellation()
        return await withTaskCancellationHandler(operation: {
            await withCheckedContinuation { continuation in
                (forPreview ? previewQueue : thumbnailQueue).addOperation { [self] in
                    autoreleasepool {
                        guard !token.isCancelled else { continuation.resume(returning: nil); return }
                        let key = asset.cacheKey
                        let cached = thumbnails.object(forKey: key as NSString)?.image ?? disk.read(key)
                        let image = cached ?? ThumbnailDecoder.decode(asset, maxPixelSize: 512)
                        if let image, !token.isCancelled {
                            thumbnails.setObject(ThumbnailBox(image), forKey: asset.cacheKey as NSString, cost: image.bytesPerRow * image.height)
                        }
                        continuation.resume(returning: token.isCancelled ? nil : image)
                        if cached == nil, let image, !token.isCancelled { disk.write(image, for: key) }
                    }
                }
            }
        }, onCancel: { token.cancel() })
    }
    func invalidate(_ assets: [PhotoAsset]) {
        for asset in assets {
            photos.removeObject(forKey: asset.cacheKey as NSString)
            thumbnails.removeObject(forKey: asset.cacheKey as NSString)
            thumbnailQueue.addOperation { [disk] in disk.remove(asset.cacheKey) }
        }
    }
    func clear() { photos.removeAllObjects(); thumbnails.removeAllObjects() }
}
