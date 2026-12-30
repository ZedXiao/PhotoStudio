import Foundation
import Observation
import PhotoStudioCore

struct ReviewCounts: Equatable {
    var total = 0
    var picked = 0
    var rejected = 0
    var ratedOnly = 0
    var done: Int { picked + rejected + ratedOnly }
    var pending: Int { total - done }

    mutating func record(_ mark: PhotoReview, delta: Int) {
        total += delta
        switch mark.flag {
        case .pick: picked += delta
        case .reject: rejected += delta
        case .none: if mark.stars > 0 { ratedOnly += delta }
        }
    }
}

/// Count the folder before filters. Edits from any window update the count in constant time.
@MainActor @Observable
final class ReviewProgress {
    private(set) var counts: ReviewCounts?
    @ObservationIgnored private var entries = Set<PhotoAsset>()
    @ObservationIgnored private var partial = ReviewCounts()
    @ObservationIgnored private var job: Task<Void, Never>?

    func rebuild(_ assets: [PhotoAsset], library: LibraryStore) {
        job?.cancel()
        entries.removeAll(keepingCapacity: true)
        partial = ReviewCounts()
        counts = nil
        job = Task(priority: .utility) { [weak self] in
            for (i, asset) in assets.enumerated() {
                if i % 128 == 0 { await Task.yield() }
                guard let self, !Task.isCancelled else { return }
                self.entries.insert(asset)
                self.partial.record(library.review(for: asset), delta: 1)
            }
            if let self, !Task.isCancelled { self.counts = self.partial }
        }
    }

    func update(_ asset: PhotoAsset, from old: PhotoReview, to new: PhotoReview) {
        guard entries.contains(asset) else { return }
        partial.record(old, delta: -1)
        partial.record(new, delta: 1)
        if counts != nil { counts = partial }
    }
}
