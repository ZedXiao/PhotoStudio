import CoreGraphics
import Foundation

public struct PhotoHistogram: Sendable {
    public private(set) var red = Array(repeating: 0, count: 256)
    public private(set) var green = Array(repeating: 0, count: 256)
    public private(set) var blue = Array(repeating: 0, count: 256)
    public private(set) var luma = Array(repeating: 0, count: 256)
    public private(set) var clipped = 0
    public private(set) var shadows = 0
    public private(set) var samples = 0

    /// Bounded, nearest-neighbor sample of the displayed sRGB conversion.
    public static func measure(_ image: CGImage) -> Self? {
        let scale = min(1, 1024.0 / Double(max(image.width, image.height)))
        let w = max(1, Int(Double(image.width) * scale))
        let h = max(1, Int(Double(image.height) * scale))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
        else { return nil }
        ctx.interpolationQuality = .none
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let bytes = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var result = Self()
        for y in 0..<h {
            if Task.isCancelled { return nil }
            for x in 0..<w {
                let i = (y * w + x) * 4
                guard bytes[i+3] > 0 else { continue }
                let r = Int(bytes[i]), g = Int(bytes[i+1]), b = Int(bytes[i+2])
                result.red[r] += 1
                result.green[g] += 1
                result.blue[b] += 1
                result.luma[(2126*r + 7152*g + 722*b + 5000)/10000] += 1
                result.samples += 1
                let peak = max(r, g, b)
                if peak == Int(bytes[i+3]) { result.clipped += 1 }
                if peak * 255 <= 5 * Int(bytes[i+3]) { result.shadows += 1 }
            }
        }
        return result
    }
}
