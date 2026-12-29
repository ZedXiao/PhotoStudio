import AppKit
import SwiftUI
import PhotoStudioCore

@MainActor final class ComparisonLink {
    weak var left: PhotoScrollView?
    weak var right: PhotoScrollView?

    func sync(from source: PhotoScrollView) {
        let target = source === left ? right : left
        guard let target, target !== source, target.window != nil, target.link === self else { return }
        target.follow(source)
    }
}

struct PhotoCanvas: NSViewRepresentable {
    let image: CGImage
    let imageID: String
    let request: ZoomRequest
    let focusRequest: UUID
    @Environment(\.isEnabled) private var isEnabled
    let onZoom: (Double, Bool) -> Void
    let onNavigate: (Int) -> Void
    let onDelete: () -> Void
    let onImmersive: () -> Void

    let onSelectAll: () -> Void
    let immersive: Bool
    var link: ComparisonLink?
    let side: ComparisonSide
    let isActive: Bool
    let onActivate: () -> Void

    func makeNSView(context: Context) -> PhotoScrollView {
        let view = PhotoScrollView()
        updateNSView(view, context: context)
        return view
    }
    func updateNSView(_ view: PhotoScrollView, context: Context) {
        view.immersive = immersive
        view.onSelectAll = onSelectAll
        view.link = link
        let gainedFocus = isActive && !view.isActive
        view.isActive = isActive
        view.onActivate = onActivate
        if side == .left { link?.left = view } else { link?.right = view }
        view.onZoom = onZoom; view.onNavigate = onNavigate; view.onDelete = onDelete
        view.onImmersive = onImmersive
        view.interactionsEnabled = isEnabled
        view.setImage(image, id: imageID)
        if gainedFocus { view.reportCurrentZoom() }
        if isActive, isEnabled, view.lastFocusRequest != focusRequest {
            view.lastFocusRequest = focusRequest
            DispatchQueue.main.async { [weak view] in
                guard let view, view.isActive, view.interactionsEnabled else { return }
                view.window?.makeFirstResponder(view)
            }
        }
        if view.lastRequest != request.id {
            view.lastRequest = request.id
            if isActive {
                DispatchQueue.main.async { [weak view] in
                    guard let view, view.isActive, view.lastRequest == request.id else { return }
                    view.perform(request.command)
                }
            }
        }
    }
}

private final class CenteredClipView: NSClipView {
    // The margins around a fitted portrait belong to the same comparison pane.
    override func mouseDown(with event: NSEvent) {
        enclosingScrollView?.mouseDown(with: event)
    }

    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposed)
        guard let document = documentView else { return rect }
        if rect.width > document.frame.width { rect.origin.x = (document.frame.width - rect.width) / 2 }
        if rect.height > document.frame.height { rect.origin.y = (document.frame.height - rect.height) / 2 }
        return rect
    }
}

final class PhotoScrollView: NSScrollView {
    private let imageView = CanvasImageView()
    private var imageID: String?
    private var pixelSize = CGSize.zero
    private var lastViewport = CGSize.zero
    private var magnificationObserver: NSKeyValueObservation?
    private(set) var fitMode = true
    private var lastReported: (Double, Bool)?
    private var swipeTracker = PhotoSwipeTracker()
    private var lastSwipeNavigationTime = -Double.infinity
    var immersive = false {
        didSet { if immersive != oldValue && fitMode { fit() } }
    }
    weak var link: ComparisonLink?
    var isActive = false
    var onActivate: (() -> Void)?
    var lastRequest: UUID?
    var lastFocusRequest: UUID?
    var onImmersive: (() -> Void)?
    private var inspection: (fit: Bool, zoom: CGFloat, origin: NSPoint)?
    var interactionsEnabled = true {
        didSet { if !interactionsEnabled { endInspection() } }
    }
    var onZoom: ((Double, Bool) -> Void)?
    var onNavigate: ((Int) -> Void)?
    var onDelete: (() -> Void)?
    var onSelectAll: (() -> Void)?
    override func selectAll(_ sender: Any?) {
        if interactionsEnabled { onSelectAll?() }
    }
    override var acceptsFirstResponder: Bool { interactionsEnabled }

    init() {
        super.init(frame: .zero)
        let clip = CenteredClipView()
        clip.drawsBackground = false
        clip.focusRingType = .none
        contentView = clip
        drawsBackground = false
        borderType = .noBorder
        focusRingType = .none
        imageView.focusRingType = .none
        hasVerticalScroller = true; hasHorizontalScroller = true
        autohidesScrollers = true; scrollerStyle = .overlay
        allowsMagnification = true; minMagnification = 0.005; maxMagnification = 32
        imageView.canvas = self
        documentView = imageView
        magnificationObserver = observe(\.magnification, options: [.new]) { [weak self] _, _ in self?.report() }
        setAccessibilityIdentifier("photoCanvas")
        setAccessibilityLabel("照片预览；方向键或触控板左右滑动切图，加减键缩放，双击切换百分之百，按住空格临时检查焦点")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(self, selector: #selector(endInspection),
                                                   name: NSWindow.didResignKeyNotification, object: window)
        } else { endInspection() }
        guard window != nil else { return }
        resizeDocument()
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            if self.fitMode { self.fit() }
            if self.interactionsEnabled && self.isActive { window.makeFirstResponder(self) }
        }
    }
    func setImage(_ image: CGImage, id: String) {
        guard imageID != id else { return }
        inspection = nil
        imageID = id; pixelSize = CGSize(width: image.width, height: image.height)
        imageView.image = image
        resizeDocument(); fitMode = true
        DispatchQueue.main.async { [weak self] in
            self?.fit()
            if let self, self.interactionsEnabled, self.isActive { self.window?.makeFirstResponder(self) }
        }
    }
    private func resizeDocument() {
        let backingScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        imageView.setFrameSize(CGSize(width: pixelSize.width / backingScale, height: pixelSize.height / backingScale))
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        resizeDocument()
        if fitMode { fit() }
        else { contentView.scroll(to: contentView.constrainBoundsRect(contentView.bounds).origin); reflectScrolledClipView(contentView) }
    }
    override func layout() {
        super.layout()
        let size = contentView.frame.size
        if size != lastViewport {
            lastViewport = size
            if fitMode { fit() }
        }
    }
    // Share pixel magnification and normalized center. In fit mode each frame
    // fits its own aspect ratio. Only explicit user actions propagate changes.
    func follow(_ source: PhotoScrollView) {
        let originSize = source.imageView.frame.size
        guard originSize.width > 0, originSize.height > 0 else { return }
        if source.fitMode { fit(); return }
        let bounds = source.contentView.bounds
        let center = CGPoint(x: bounds.midX / originSize.width * imageView.frame.width,
                             y: bounds.midY / originSize.height * imageView.frame.height)
        fitMode = false
        if abs(magnification - source.magnification) > 0.00001 {
            setMagnification(source.magnification, centeredAt: center)
        }
        var rect = contentView.bounds
        rect.origin = NSPoint(x: center.x - rect.width / 2, y: center.y - rect.height / 2)
        contentView.scroll(to: contentView.constrainBoundsRect(rect).origin)
        reflectScrolledClipView(contentView)
        report()
    }
    func perform(_ command: ZoomCommand) {
        guard interactionsEnabled else { return }
        defer { link?.sync(from: self) }
        switch command {
        case .fit: fit()
        case .actual: setZoom(1)
        case .zoomIn: setZoom(min(32, magnification * 1.25))
        case .zoomOut: setZoom(max(0.005, magnification / 1.25))
        }
    }
    func fit() {
        guard pixelSize.width > 0, contentView.frame.width > 0, contentView.frame.height > 0 else { return }
        fitMode = true
        let size = imageView.frame.size
        let margin: CGFloat = immersive ? 0 : 64
        let factor = max(0.005, min(1, min(max(1, contentView.frame.width - margin) / size.width,
                                           max(1, contentView.frame.height - margin) / size.height)))
        if abs(magnification - factor) > 0.00001 { setMagnification(factor, centeredAt: NSPoint(x: size.width / 2, y: size.height / 2)) }
        // Recenter both axes explicitly after magnification, including narrow portrait images.
        var centered = contentView.bounds
        centered.origin = NSPoint(x: (size.width - centered.width) / 2, y: (size.height - centered.height) / 2)
        contentView.scroll(to: contentView.constrainBoundsRect(centered).origin)
        reflectScrolledClipView(contentView); report()
    }
    private func setZoom(_ value: CGFloat) {
        fitMode = false
        let center = NSPoint(x: contentView.bounds.midX, y: contentView.bounds.midY)
        setMagnification(value, centeredAt: center); report()
    }
    func toggleActual() { perform(fitMode ? .actual : .fit) }
    override func magnify(with event: NSEvent) {
        guard interactionsEnabled else { return }
        fitMode = false
        swipeTracker.reset()
        super.magnify(with: event); report(); link?.sync(from: self)
    }
    override func scrollWheel(with event: NSEvent) {
        guard interactionsEnabled else { return }
        guard fitMode, event.hasPreciseScrollingDeltas else { super.scrollWheel(with: event); link?.sync(from: self); return }
        let phase: PhotoSwipeTracker.Phase
        if event.phase.contains(.began) { phase = .began }
        else if event.phase.contains(.cancelled) { phase = .cancelled }
        else if event.phase.contains(.ended) { phase = .ended }
        else { phase = .changed }
        if let direction = swipeTracker.consume(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY,
                                                phase: phase, momentum: !event.momentumPhase.isEmpty) {
            lastSwipeNavigationTime = event.timestamp
            onNavigate?(direction)
        }
        // Consume the rest of this gesture and its inertia instead of scrolling the fitted photo.
    }
    override func swipe(with event: NSEvent) {
        guard interactionsEnabled else { return }
        guard fitMode, abs(event.deltaX) > abs(event.deltaY), event.deltaX != 0 else { super.swipe(with: event); return }
        guard event.timestamp - lastSwipeNavigationTime > 0.25 else { return }
        lastSwipeNavigationTime = event.timestamp
        onNavigate?(event.deltaX < 0 ? 1 : -1)
    }
    func reportCurrentZoom() {
        lastReported = nil
        report()
    }
    private func report() {
        let value = Double(magnification * 100), fit = fitMode
        if let lastReported, abs(lastReported.0 - value) < 0.01 && lastReported.1 == fit { return }
        lastReported = (value, fit)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isActive else { return }
            self.onZoom?(value, fit)
        }
    }
    override func mouseDown(with event: NSEvent) {
        guard interactionsEnabled else { return }
        onActivate?()
        window?.makeFirstResponder(self)
    }
    private func beginInspection() {
        guard inspection == nil, let window else { return }
        defer { link?.sync(from: self) }
        let original = contentView.bounds
        inspection = (fitMode, magnification, original.origin)
        let pointer = imageView.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        let point = imageView.bounds.contains(pointer) ? pointer : NSPoint(x: original.midX, y: original.midY)
        fitMode = false
        setMagnification(1, centeredAt: point)
        var rect = contentView.bounds
        rect.origin = NSPoint(x: point.x - rect.width / 2, y: point.y - rect.height / 2)
        contentView.scroll(to: contentView.constrainBoundsRect(rect).origin)
        reflectScrolledClipView(contentView)
        report()
    }
    @objc private func endInspection() {
        guard let saved = inspection else { return }
        inspection = nil
        defer { link?.sync(from: self) }
        if saved.fit { fit(); return }
        setZoom(saved.zoom)
        var rect = contentView.bounds
        rect.origin = saved.origin
        contentView.scroll(to: contentView.constrainBoundsRect(rect).origin)
        reflectScrolledClipView(contentView)
    }
    override func resignFirstResponder() -> Bool {
        endInspection()
        return super.resignFirstResponder()
    }
    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 { endInspection(); return }
        super.keyUp(with: event)
    }
    override func keyDown(with event: NSEvent) {
        guard interactionsEnabled else { super.keyDown(with: event); return }
        if event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
            switch event.keyCode {
            case 49: if !event.isARepeat { beginInspection() }; return
            case 48: if !event.isARepeat { onImmersive?() }; return
            case 123: onNavigate?(-1); return
            case 124: onNavigate?(1); return
            case 51, 117: onDelete?(); return
            default: break
            }
            switch event.charactersIgnoringModifiers {
            case "+", "=": perform(.zoomIn); return
            case "-", "_": perform(.zoomOut); return
            default: break
            }
        }
        super.keyDown(with: event)
    }
}

private final class CanvasImageView: NSView {
    weak var canvas: PhotoScrollView?
    var image: CGImage? { didSet { needsDisplay = true } }
    private var dragStart: NSPoint?
    private var scrollStart = NSPoint.zero
    override var acceptsFirstResponder: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        guard let image, let context = NSGraphicsContext.current?.cgContext else { return }
        context.interpolationQuality = .high
        context.draw(image, in: bounds)
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) {
        guard let canvas, canvas.interactionsEnabled else { return }
        canvas.mouseDown(with: event)
        if event.clickCount == 2 { canvas.toggleActual(); return }
        dragStart = event.locationInWindow; scrollStart = canvas.contentView.bounds.origin
        NSCursor.closedHand.push()
    }
    override func mouseDragged(with event: NSEvent) {
        guard let canvas, canvas.interactionsEnabled, let start = dragStart else { return }
        let current = event.locationInWindow
        let proposed = NSPoint(x: scrollStart.x - (current.x - start.x) / canvas.magnification,
                               y: scrollStart.y - (current.y - start.y) / canvas.magnification)
        var rect = canvas.contentView.bounds; rect.origin = proposed
        canvas.contentView.scroll(to: canvas.contentView.constrainBoundsRect(rect).origin)
        canvas.reflectScrolledClipView(canvas.contentView)
        canvas.link?.sync(from: canvas)
    }
    override func mouseUp(with event: NSEvent) {
        if dragStart != nil { NSCursor.pop() }; dragStart = nil
    }
}
