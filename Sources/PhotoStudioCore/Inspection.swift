import CoreGraphics
import Foundation
import Vision

/// Coordinates use the upright image's lower-left origin, as do Vision and the AppKit canvas.
public struct FocusTarget: Equatable, Sendable {
    public let point: CGPoint
    public let eye: Bool

    public init(face: CGRect, landmarks: [CGPoint]) {
        let center = landmarks.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        let relative = landmarks.isEmpty ? CGPoint(x: 0.5, y: 0.5) :
            CGPoint(x: center.x / CGFloat(landmarks.count), y: center.y / CGFloat(landmarks.count))
        point = CGPoint(x: min(1, max(0, face.minX + relative.x * face.width)),
                        y: min(1, max(0, face.minY + relative.y * face.height)))
        eye = !landmarks.isEmpty
    }

    public static func detect(in image: CGImage) throws -> [Self] {
        try Task.checkCancellation()
        guard let preview = inspectionBitmap(image, limit: 1600, interpolation: .medium)?.makeImage() else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let request = VNDetectFaceLandmarksRequest()
        try VNImageRequestHandler(cgImage: preview, orientation: .up).perform([request])
        try Task.checkCancellation()
        let faces = (request.results ?? []).sorted {
            $0.boundingBox.width * $0.boundingBox.height > $1.boundingBox.width * $1.boundingBox.height
        }
        return faces.flatMap { face -> [Self] in
            let eyes = [face.landmarks?.leftEye, face.landmarks?.rightEye]
                .compactMap { $0?.normalizedPoints }.filter { !$0.isEmpty }
            return (eyes.isEmpty ? [[]] : eyes).map { FocusTarget(face: face.boundingBox, landmarks: $0) }
        }
    }
}

private func inspectionBitmap(_ image: CGImage, limit: Int, interpolation: CGInterpolationQuality) -> CGContext? {
    let scale = min(1, Double(limit) / Double(max(image.width, image.height)))
    let width = max(1, Int(Double(image.width) * scale))
    let height = max(1, Int(Double(image.height) * scale))
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return nil }
    context.interpolationQuality = interpolation
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return context
}

/// A bounded overlay for the rendered preview, independent of the original pixels and export.
public enum ExposureMask {
    public static func make(_ image: CGImage) -> CGImage? {
        guard !Task.isCancelled,
              let bitmap = inspectionBitmap(image, limit: 2048, interpolation: .none),
              let pixels = bitmap.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        for row in 0..<bitmap.height {
            if Task.isCancelled { return nil }
            for col in 0..<bitmap.width {
                let i = row * bitmap.bytesPerRow + col * 4
                let peak = max(pixels[i], pixels[i+1], pixels[i+2])
                let alpha = pixels[i+3]
                let bright = alpha > 0 && peak == alpha
                let dark = alpha > 0 && Int(peak) * 255 <= 5 * Int(alpha)
                let opacity = bright || dark ? UInt8(Int(alpha) * 3 / 4) : 0
                pixels[i] = bright ? opacity : 0
                pixels[i+1] = dark ? opacity / 3 : 0
                pixels[i+2] = dark ? opacity : 0
                pixels[i+3] = opacity
            }
        }
        return bitmap.makeImage()
    }
}
