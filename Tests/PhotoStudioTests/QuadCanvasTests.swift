import AppKit
import XCTest
@testable import PhotoStudio

@MainActor
final class QuadCanvasTests: XCTestCase {
    func testGestureUpdatesOncePerFrameAndKeepsFullImage() async throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 400),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        defer { window.orderOut(nil) }
        let root = try XCTUnwrap(window.contentView)
        root.wantsLayer = true
        let bitmap = try XCTUnwrap(CGContext(data: nil, width: 1600, height: 1200, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        bitmap.setFillColor(NSColor.white.cgColor)
        bitmap.fill(CGRect(x: 0, y: 0, width: 1600, height: 1200))
        let image = try XCTUnwrap(bitmap.makeImage())
        let link = ComparisonLink()
        let panes = (0..<4).map { index in
            let pane = PhotoScrollView()
            pane.frame = NSRect(x: index % 2 * 320, y: index / 2 * 200, width: 320, height: 200)
            pane.isQuad = true
            pane.isActive = index == 0
            pane.link = link
            root.addSubview(pane)
            pane.setImage(image, id: String(index))
            return pane
        }
        root.layoutSubtreeIfNeeded()
        await Task.yield()
        let source = panes[0]
        source.perform(.actual)
        let document = try XCTUnwrap(source.documentView)
        document.layoutSubtreeIfNeeded()
        document.displayIfNeeded()
        XCTAssertTrue(document.wantsUpdateLayer)
        XCTAssertTrue(document.layer?.contents as AnyObject? === image)
        let start = panes[1].contentView.bounds.origin
        for delta in [12.0, 25.0, 37.0] {
            source.contentView.scroll(to: NSPoint(x: start.x + delta, y: start.y + delta))
            link.schedule(from: source)
        }
        XCTAssertEqual(panes[1].contentView.bounds.origin, start)
        link.flush()
        for other in panes.dropFirst() {
            XCTAssertEqual(other.contentView.bounds.midX, source.contentView.bounds.midX, accuracy: 1)
            XCTAssertEqual(other.contentView.bounds.midY, source.contentView.bounds.midY, accuracy: 1)
        }
        XCTAssertTrue(document.layer?.contents as AnyObject? === image)
        link.schedule(from: source)
        source.link = nil
        source.perform(.fit)
        link.flush()
        XCTAssertTrue(source.fitMode)
        XCTAssertFalse(panes[1].fitMode)
        source.link = link
        XCTAssertTrue(panes.allSatisfy(\.fitMode))
    }
}
