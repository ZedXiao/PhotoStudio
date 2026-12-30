import XCTest
import CoreGraphics
@testable import PhotoStudioCore

final class InspectionTests: XCTestCase {
    func testLandmarksUseFaceRelativeCoordinatesAndFallback() {
        let face = CGRect(x: 0.25, y: 0.125, width: 0.5, height: 0.5)
        let eye = FocusTarget(face: face, landmarks: [CGPoint(x: 0.25, y: 0.75), CGPoint(x: 0.5, y: 0.75)])
        XCTAssertTrue(eye.eye)
        XCTAssertEqual(eye.point, CGPoint(x: 0.4375, y: 0.5))
        let fallback = FocusTarget(face: face, landmarks: [])
        XCTAssertFalse(fallback.eye)
        XCTAssertEqual(fallback.point, CGPoint(x: 0.5, y: 0.375))
    }

    func testMaskMatchesHistogramAndPreservesSource() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 5, height: 1, bitsPerComponent: 8,
            bytesPerRow: 20, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        let pixels: [UInt8] = [20,255,30,255, 3,2,5,255, 0,0,6,255, 254,254,254,255, 0,0,0,0]
        let bytes = try XCTUnwrap(context.data?.assumingMemoryBound(to: UInt8.self))
        for i in pixels.indices { bytes[i] = pixels[i] }
        let original = try XCTUnwrap(context.makeImage())
        let mask = try XCTUnwrap(ExposureMask.make(original))
        let data = try XCTUnwrap(mask.dataProvider?.data)
        let output = try XCTUnwrap(CFDataGetBytePtr(data))
        XCTAssertGreaterThan(output[0], 0)
        XCTAssertEqual(output[2], 0)
        XCTAssertGreaterThan(output[6], output[4])
        for index in [11,15,19] { XCTAssertEqual(output[index], 0) }
        let histogram = try XCTUnwrap(PhotoHistogram.measure(original))
        XCTAssertEqual(histogram.clipped, 1)
        XCTAssertEqual(histogram.shadows, 1)
        XCTAssertEqual(histogram.samples, 4)
        XCTAssertEqual(Array(UnsafeBufferPointer(start: bytes, count: 20)), pixels)
    }
}
