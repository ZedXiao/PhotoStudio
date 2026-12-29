import Foundation
import CoreGraphics
import Vision

public struct PhotoAdvice: Sendable {
    public let sharpness: Double?
    public let aesthetic: Double?
    public let group: Int?
    public let recommended: Bool
    public var soft: Bool { sharpness.map { $0 < 4 } ?? false }
}

struct PhotoMeasurement: Sendable {
    let id: URL
    let cluster: Int
    let sharpness: Double?
    let aesthetic: Double?
    let hasFeature: Bool

    var rank: Double? {
        guard let aesthetic, let sharpness, sharpness >= 4 else { return nil }
        return 0.65 * aesthetic + 0.35 * min(1, log2(sharpness / 4) / 3)
    }
}

public struct AnalysisReport: Sendable {
    public private(set) var photos: [URL: PhotoAdvice] = [:]
    public private(set) var groups: [Int: Int] = [:]
    public private(set) var recommended = 0
    public private(set) var soft = 0
    public private(set) var skipped = 0
    public private(set) var limited = 0

    private let measurements: [PhotoMeasurement]
    private var groupIDs: [Int: Int] = [:]

    public func removing(_ removed: Set<URL>) -> Self {
        Self(measurements.filter { !removed.contains($0.id) }, skipped: skipped, previous: groupIDs)
    }

    init(_ measurements: [PhotoMeasurement], skipped: Int, previous: [Int: Int] = [:]) {
        self.measurements = measurements
        self.skipped = skipped
        let clusters = Dictionary(grouping: measurements, by: \.cluster)
        for key in clusters.keys.sorted() {
            guard let members = clusters[key] else { continue }
            let group = members.count > 1 ? (previous[key] ?? (groups.count + 1)) : nil
            if let group {
                groups[group] = members.count
                groupIDs[key] = group
            }
            // Avoid endorsing a blurry frame simply because it is the best of a poor burst.
            let best = members.filter { $0.rank != nil }.max { ($0.rank ?? 0) < ($1.rank ?? 0) }
            for item in members {
                let suggest = best?.id == item.id && (group != nil || (item.aesthetic ?? -1) >= 0.25)
                let advice = PhotoAdvice(sharpness: item.sharpness, aesthetic: item.aesthetic,
                                         group: group, recommended: suggest)
                if suggest { recommended += 1 }
                if advice.soft { soft += 1 }
                if !item.hasFeature || item.aesthetic == nil { limited += 1 }
                photos[item.id] = advice
            }
        }
    }
}

public enum PhotoAnalysis {
    // Evaluate local edges at thumbnail resolution. Use the strongest few tiles to
    // avoid penalizing shallow depth of field. A flat image has no usable evidence.
    static func sharpness(_ image: CGImage) -> Double? {
        let scale = min(1, 512 / Double(max(image.width, image.height)))
        let w = Int(Double(image.width) * scale), h = Int(Double(image.height) * scale)
        guard min(w,h) >= 32 else { return nil }
        var pixels = [UInt8](repeating: 0, count: w*h)
        let drawn = pixels.withUnsafeMutableBytes { data -> Bool in
            guard let context = CGContext(data: data.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                          bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        var tiles: [Double] = []
        for y in stride(from: 1, to: h-1, by: 32) {
            for x in stride(from: 1, to: w-1, by: 32) {
                var low = 255, high = 0, energy = 0, count = 0
                for row in y..<min(y+32,h-1) {
                    for i in (row*w+x)..<(row*w+min(x+32,w-1)) {
                        let value = Int(pixels[i])
                        low = min(low, value)
                        high = max(high, value)
                        let laplacian = 4 * value - Int(pixels[i-1]) - Int(pixels[i+1]) - Int(pixels[i-w]) - Int(pixels[i+w])
                        energy += laplacian * laplacian
                        count += 1
                    }
                }
                if high-low >= 24 && count >= 128 { tiles.append(sqrt(Double(energy) / Double(count))) }
            }
        }
        guard !tiles.isEmpty else { return nil }
        let strongest = tiles.sorted(by: >).prefix(max(1, tiles.count / 10))
        return strongest.reduce(0, +) / Double(strongest.count)
    }

    public static func analyze(_ assets: [PhotoAsset], thumbnail: @Sendable (PhotoAsset) async -> CGImage?,
                               progress: @Sendable (Int) async -> Void) async throws -> AnalysisReport {
        // Bound feature comparisons and memory even for very large directories.
        // Match against the first shot, avoiding drift across a chain of near-matches.
        var anchors: [(cluster: Int, feature: FeaturePrintObservation)] = []
        var measurements: [PhotoMeasurement] = []
        for (index, asset) in assets.enumerated() {
            try Task.checkCancellation()
            if let image = await thumbnail(asset) {
                try Task.checkCancellation()
                let detail = sharpness(image)
                let feature = try? await GenerateImageFeaturePrintRequest().perform(on: image)
                try Task.checkCancellation()
                let aesthetic = try? await CalculateImageAestheticsScoresRequest().perform(on: image)
                var cluster = index
                if let feature {
                    var closest = 0.32
                    var match: Int?
                    for (position, anchor) in anchors.enumerated() {
                        if let distance = try? feature.distance(to: anchor.feature), distance < closest {
                            closest = distance
                            match = position
                        }
                    }
                    if let match {
                        let anchor = anchors.remove(at: match)
                        cluster = anchor.cluster
                        anchors.append(anchor)
                    } else {
                        if anchors.count >= 32 { anchors.removeFirst() }
                        anchors.append((index, feature))
                    }
                }
                measurements.append(PhotoMeasurement(id: asset.id, cluster: cluster, sharpness: detail,
                                                     aesthetic: aesthetic.map { Double($0.overallScore) }, hasFeature: feature != nil))
            }
            if index % 4 == 0 || index == assets.count-1 { await progress(index+1) }
        }
        try Task.checkCancellation()
        return AnalysisReport(measurements, skipped: assets.count - measurements.count)
    }
}
