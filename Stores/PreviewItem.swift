import AppKit
import Observation
import PhotoStudioCore

enum ComparisonSide: CaseIterable {
    case left, right, lowerLeft, lowerRight

    var isLower: Bool { self == .lowerLeft || self == .lowerRight }
    var opposite: Self {
        switch self {
        case .left: .right
        case .right: .left
        case .lowerLeft: .lowerRight
        case .lowerRight: .lowerLeft
        }
    }
    var badge: String {
        switch self {
        case .left: "L"
        case .right: "R"
        case .lowerLeft: "L2"
        case .lowerRight: "R2"
        }
    }
    var title: String {
        switch self {
        case .left: "左图"
        case .right: "右图"
        case .lowerLeft: "左下图"
        case .lowerRight: "右下图"
        }
    }
}

// Each displayed file owns its decode. Changing focus never cancels the other pane's RAW preview.
@MainActor @Observable
final class PreviewItem {
    let asset: PhotoAsset
    private(set) var photo: DecodedPhoto?
    private(set) var rawPreview: CGImage?
    private(set) var loadError: String?
    var isLocked = false
    @ObservationIgnored var targets: [FocusTarget]?
    @ObservationIgnored var nextTarget = 0
    @ObservationIgnored private let token: DecodeCancellation
    @ObservationIgnored private var imageTask: Task<Void, Never>?
    @ObservationIgnored private var previewTask: Task<Void, Never>?

    init(asset: PhotoAsset, token: DecodeCancellation) {
        self.asset = asset
        self.token = token
    }

    deinit {
        token.cancel()
        imageTask?.cancel()
        previewTask?.cancel()
    }

    func load(promoted: Task<DecodedPhoto, Error>?, rapid: Bool, onReady: @escaping (PreviewItem) -> Void) {
        if let cached = ImagePipeline.shared.cachedPhoto(asset) {
            display(cached)
            onReady(self)
            return
        }
        if asset.isRaw {
            rawPreview = ImagePipeline.shared.cachedThumbnail(asset)
            if rawPreview == nil {
                previewTask = Task { [weak self, asset] in
                    let image = await ImagePipeline.shared.thumbnail(asset, forPreview: true)
                    guard !Task.isCancelled else { return }
                    self?.rawPreview = image
                }
            }
        }
        imageTask = Task { [weak self, asset, token] in
            do {
                let result: DecodedPhoto
                if let promoted {
                    result = try await promoted.value
                } else {
                    if asset.isRaw && rapid { try await Task.sleep(for: .milliseconds(90)) }
                    result = try await ImagePipeline.shared.load(asset, cancellation: token)
                }
                guard let self, !token.isCancelled else { return }
                self.display(result)
                onReady(self)
            } catch is CancellationError {} catch {
                guard let self, !token.isCancelled else { return }
                self.previewTask?.cancel()
                self.rawPreview = nil
                self.loadError = error.localizedDescription
                CompatibilityStore.shared.recordFailure(asset)
            }
        }
    }

    private func display(_ result: DecodedPhoto) {
        previewTask?.cancel()
        rawPreview = nil
        photo = result
        CompatibilityStore.shared.record(asset, photo: result)
    }
}
