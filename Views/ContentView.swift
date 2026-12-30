import SwiftUI
import PhotoStudioCore

struct ContentView: View {
    @State private var browser = BrowserStore()
    @State private var comparison = ComparisonLink()
    @State private var started = false
    @State private var dropTargeted = false
    @State private var hoveringPreview = false
    @State private var dropSide: ComparisonSide?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("showFilmstrip") private var showFilmstrip = true
    @AppStorage("thumbnailSize") private var thumbnailSize = 100.0
    @AppStorage("canvasBackground") private var background = CanvasBackground.system
    @State private var columns: NavigationSplitViewVisibility = .all

    private var canvasColor: Color {
        browser.immersive && background == .system ? .black : background.color
    }

    var body: some View {
        NavigationSplitView(columnVisibility: Binding(
            get: { browser.immersive ? .detailOnly : columns },
            set: { if !browser.immersive { columns = $0 } }
        )) {
            SidebarView(browser: browser)
        } detail: {
            GlassEffectContainer(spacing: 8) {
                VStack(spacing: 10) {
                    if browser.folder != nil && !browser.immersive {
                        ViewerHeaderView(browser: browser)
                    }
                    viewerArea
                }
                .padding(browser.immersive ? 0 : 12)
            }
            .ignoresSafeArea(.container, edges: browser.immersive ? .top : [])
        }
        .ignoresSafeArea(.container, edges: browser.immersive ? .top : [])
        .background {
            if browser.immersive { canvasColor.ignoresSafeArea() }
        }
        .navigationTitle(browser.directoryName ?? "PhotoStudio")
        .toolbar { toolbar }
        .toolbarVisibility(browser.immersive ? .hidden : .automatic, for: .windowToolbar)
        .toolbarBackgroundVisibility(browser.immersive ? .hidden : .automatic, for: .windowToolbar)
        .frame(minWidth: 990, minHeight: 650)
        .focusedSceneValue(\.photoBrowser, browser.exportSource == nil ? browser : nil)
        .sheet(item: $browser.exportSource, onDismiss: { browser.canvasFocusRequest = UUID() }) { source in
            ExportSheet(source: source, defaults: browser.library.defaults)
        }
        .disabled(browser.deletePlan != nil || browser.transfer != nil)
        .accessibilityHidden(browser.deletePlan != nil)
        .overlay {
            ZStack {
                if let plan = browser.deletePlan {
                    Color.black.opacity(0.12).ignoresSafeArea()
                        .contentShape(Rectangle()).onTapGesture { }
                        .accessibilityHidden(true)
                    GlassEffectContainer {
                        DeleteConfirmationView(plan: plan, browser: browser)
                    }
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97)))
                }
            }
            .animation(.easeOut(duration: reduceMotion ? 0.12 : 0.18), value: browser.deletePlan?.id)
        }
        .overlay {
            if let mode = browser.transfer {
                ProgressView("正在" + mode.rawValue + "照片…").padding(24).glassEffect(in: .rect(cornerRadius: 20))
            }
        }
        .onDisappear { browser.cancelAnalysis() }
        .alert(item: $browser.alert) { value in Alert(title: Text(value.title), message: Text(value.message), dismissButton: .default(Text("好"))) }
        .dropDestination(for: URL.self) { urls, _ in browser.openURLs(urls); return !urls.isEmpty } isTargeted: { dropTargeted = $0 }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [9, 5]))
                    .padding(10).background(Color.accentColor.opacity(0.06)).allowsHitTesting(false)
            }
        }
        .task {
            guard !started else { return }; started = true
            let pending = OpenRequests.shared.consume()
            if pending.isEmpty { browser.start() } else { browser.openURLs(pending) }
        }
        .onChange(of: OpenRequests.shared.revision) { _, _ in
            let pending = OpenRequests.shared.consume()
            if !pending.isEmpty { browser.openURLs(pending) }
        }
        .onChange(of: browser.library.groupRaw) { _, _ in browser.refreshGrouping() }
        .onChange(of: browser.visible.isEmpty) { _, empty in if empty { browser.galleryExpanded = false; browser.immersive = false } }
        .onChange(of: browser.deletePlan?.id) { _, plan in if plan == nil { browser.canvasFocusRequest = UUID() } }
    }
    private var viewerArea: some View {
        GeometryReader { geometry in
            let expanded = browser.galleryExpanded && !browser.visible.isEmpty
            let hasFooter = browser.folder != nil && !browser.immersive
            let compactHeight: CGFloat = hasFooter ? (showFilmstrip && !browser.visible.isEmpty ? FilmstripView.height(thumbnailSize) + 32 : 32) : 0
            ZStack(alignment: .bottom) {
                // The preview's layout is independent of the drawer, including at 100% zoom.
                VStack(spacing: hasFooter ? 10 : 0) {
                    canvases
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            if browser.immersive || browser.reference != nil || browser.photo != nil || browser.activePreview?.rawPreview != nil { canvasColor }
                        }
                        .backgroundExtensionEffect(isEnabled: !browser.isQuad && browser.photo != nil && background == .system && !browser.immersive)
                        .overlay(alignment: .topTrailing) {
                            if !expanded && !browser.immersive && (browser.showHistogram || browser.showInfo),
                               let photo = browser.photo, let asset = browser.selectedAsset {
                                inspector(photo: photo, asset: asset)
                                    // In comparison, keep the pane labels and locks clickable.
                                    .padding(.top, browser.reference == nil ? 12 : 50)
                                    .padding(.bottom, 12)
                                    // Leave the 40 pt navigation button and a gap outside the panel.
                                    .padding(.trailing, Self.navigationInset + 40 + 12)
                            }
                        }
                        .overlay {
                            if !expanded && !browser.immersive && hoveringPreview && dropSide == nil {
                                previewNavigation
                            }
                        }
                        .overlay(alignment: .top) {
                            if browser.immersive {
                                Color.clear.frame(height: 16).contentShape(Rectangle())
                                    .gesture(WindowDragGesture()).allowsWindowActivationEvents(true)
                                    .accessibilityHidden(true)
                            }
                        }
                        .clipped()
                        .onHover { hoveringPreview = $0 }
                        .disabled(expanded)
                        .allowsHitTesting(!expanded)
                        .accessibilityHidden(expanded)
                    if hasFooter {
                        Color.clear.frame(height: compactHeight).accessibilityHidden(true)
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                if hasFooter {
                    ThumbnailDrawerView(browser: browser, showFilmstrip: showFilmstrip,
                                        compactHeight: compactHeight, onToggle: toggleGallery,
                                        onClose: { setGalleryExpanded(false) })
                }
            }
        }
    }

    private static let navigationInset: CGFloat = 18

    private func inspector(photo: DecodedPhoto, asset: PhotoAsset) -> some View {
        let panels = VStack(spacing: 12) {
            if browser.showHistogram {
                HistogramView(photo: photo, imageID: asset.cacheKey) { browser.showHistogram = false }
            }
            if browser.showInfo {
                ExifPanel(asset: asset, photo: photo) { browser.showInfo = false }
            }
        }
        // Keep the canvas below short panels available for zooming and swiping.
        return ViewThatFits(in: .vertical) {
            panels.fixedSize(horizontal: false, vertical: true)
            ScrollView { panels }
                .scrollBounceBehavior(.basedOnSize)
        }
        .frame(width: 284)
    }

    private func toggleGallery() {
        setGalleryExpanded(!browser.galleryExpanded)
    }
    private func setGalleryExpanded(_ expanded: Bool) {
        guard browser.galleryExpanded != expanded else { return }
        browser.galleryExpanded = expanded
        if !expanded { browser.canvasFocusRequest = UUID() }
    }
    @ViewBuilder private var previewNavigation: some View {
        if browser.selectedAsset != nil {
            HStack {
                Button { browser.move(-1) } label: {
                    Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold)).frame(width: 32, height: 34)
                }
                .disabled(!browser.canPrevious).help("上一张（←）")
                .accessibilityLabel("预览上一张").accessibilityIdentifier("previewPrevious")
                Spacer()
                Button { browser.move(1) } label: {
                    Image(systemName: "chevron.right").font(.system(size: 17, weight: .semibold)).frame(width: 32, height: 34)
                }
                .disabled(!browser.canNext).help("下一张（→）")
                .accessibilityLabel("预览下一张").accessibilityIdentifier("previewNext")
            }
            .buttonStyle(.glass).buttonBorderShape(.circle)
            .padding(.horizontal, Self.navigationInset)
        }
    }
    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button(action: browser.addFolders) { Label("添加文件夹", systemImage: "folder.badge.plus") }.help("添加文件夹（⇧⌘O）")
            Button(action: browser.openImage) { Label("打开照片", systemImage: "photo.badge.plus") }.help("打开照片（⌘O）")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { browser.move(-1) } label: { Label("上一张", systemImage: "chevron.left") }.disabled(!browser.canPrevious).help("上一张（←）")
            Text(browser.selectedIndex.map { "\($0 + 1) / \(browser.visible.count)" } ?? "— / —")
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary).frame(minWidth: 58)
            Button { browser.move(1) } label: { Label("下一张", systemImage: "chevron.right") }.disabled(!browser.canNext).help("下一张（→）")
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItemGroup(placement: .primaryAction) {
            Button { browser.requestZoom(.zoomOut) } label: { Label("缩小", systemImage: "minus.magnifyingglass") }.help("缩小（−）").disabled(browser.photo == nil || browser.galleryExpanded)
            ZoomReadout(browser: browser)
            Button { browser.requestZoom(.zoomIn) } label: { Label("放大", systemImage: "plus.magnifyingglass") }.help("放大（+）").disabled(browser.photo == nil || browser.galleryExpanded)
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItemGroup(placement: .primaryAction) {
            Button { browser.requestZoom(.fit) } label: { Label("适应窗口", systemImage: "arrow.down.right.and.arrow.up.left") }
                .help("适应窗口（⌘0）").disabled(browser.photo == nil || browser.galleryExpanded)
            Button("100%") { browser.requestZoom(.actual) }.font(.system(size: 11, design: .monospaced)).help("实际像素大小（⌘1）").disabled(browser.photo == nil || browser.galleryExpanded)
            Button(action: browser.toggleImmersive) {
                Label("进入沉浸模式", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            .disabled(!browser.canReview)
            .help("进入沉浸模式（Tab），再按 Tab 退出")
            .accessibilityIdentifier("enterImmersive")
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button(action: browser.askDelete) { Label("移到废纸篓", systemImage: "trash") }
                .disabled(browser.selectedAsset == nil || browser.isDeleting).help("移到废纸篓（⌘⌫）")
                .accessibilityIdentifier("trashPhoto")
        }
    }
    @ViewBuilder private var canvases: some View {
        if browser.reference == nil {
            photoPane(.right)
        } else {
            VStack(spacing: 0) {
                comparisonRow(.left)
                if browser.isQuad {
                    Divider()
                    comparisonRow(.lowerLeft)
                }
            }
        }
    }

    private func comparisonRow(_ left: ComparisonSide) -> some View {
        HStack(spacing: 0) {
            comparisonPane(left)
            Divider()
            comparisonPane(left.opposite)
        }
    }

    private func comparisonPane(_ side: ComparisonSide) -> some View {
        let item = browser.item(on: side)
        let targeted = dropSide == side
        let active = browser.activeSide == side
        return photoPane(side)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .clipped()
            .contentShape(Rectangle())
            .overlay(alignment: .topLeading) {
                if let item, !browser.immersive {
                    HStack(spacing: 6) {
                        Button { item.isLocked.toggle() } label: {
                            Image(systemName: item.isLocked ? "lock.fill" : "lock.open")
                                .frame(width: 22, height: 22).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(item.isLocked ? "允许换图" : "锁定此侧，防止换图")
                        .accessibilityLabel(item.isLocked ? "解锁\(side.title)" : "锁定\(side.title)")
                        Button { browser.activate(side) } label: {
                            Text("\(side.badge)  \(item.asset.name)")
                                .lineLimit(1).truncationMode(.middle)
                        }.buttonStyle(.plain)
                    }
                    .font(.caption.weight(.medium))
                    .padding(.leading, 4).padding(.trailing, 10).padding(.vertical, 3)
                    .background(.regularMaterial, in: Capsule()).padding(10)
                }
            }
            .overlay {
                Rectangle().strokeBorder(targeted || active ? Color.blue : .clear, lineWidth: targeted ? 4 : 2)
                    .allowsHitTesting(false)
            }
            .dropDestination(for: ComparisonDrag.self) { payloads, _ in
                dropSide = nil
                guard let payload = payloads.first, payloads.count == 1 else { return false }
                return browser.dropComparisonPhoto(payload.id, session: payload.session, on: side)
            } isTargeted: { inside in
                if inside && item?.isLocked == false { dropSide = side }
                else if dropSide == side { dropSide = nil }
            }
    }

    private func photoPane(_ side: ComparisonSide) -> some View {
        let item = browser.item(on: side)
        return preview(item, side: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                VStack(spacing: 8) {
                    if browser.activeSide == side, let status = browser.focusStatus {
                        Text(status).font(.callout.weight(.medium)).padding(8)
                            .background(.regularMaterial, in: Capsule()).padding(.bottom, 8)
                    }
                    if item?.rawPreview != nil {
                        Text("临时预览 · 正在解码 RAW 原图…").font(.caption)
                            .padding(.horizontal, 12).padding(.vertical, 6).background(.regularMaterial, in: Capsule())
                    }
                    if browser.immersive, let item { immersiveFilename(item.asset.name) }
                }
                .allowsHitTesting(false)
            }
    }

    private func immersiveFilename(_ name: String) -> some View {
        Text(verbatim: name)
            .font(.system(size: 12, weight: .medium)).monospacedDigit()
            .lineLimit(1).truncationMode(.middle)
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(.black.opacity(0.65), in: Capsule())
            .padding(.horizontal, 20).padding(.bottom, 16)
            .allowsHitTesting(false)
    }

    @ViewBuilder private func preview(_ item: PreviewItem?, side: ComparisonSide) -> some View {
        if let item, let photo = item.photo {
            PhotoCanvas(image: photo.image, imageID: item.asset.cacheKey, request: browser.zoomRequest,
                        focusRequest: browser.canvasFocusRequest, onZoom: { percent, _ in
                            let value = Int(percent.rounded())
                            if browser.zoomPercent != value { browser.zoomPercent = value }
                        },
                        onNavigate: browser.move, onDelete: browser.askDelete, onImmersive: browser.toggleImmersive, onSelectAll: browser.selectAll, immersive: browser.immersive, showExposure: browser.showExposure,
                        isQuad: browser.isQuad, link: browser.comparisonSyncEnabled ? comparison : nil, side: side, isActive: browser.activeSide == side,
                        onActivate: { browser.activate(side) })
        } else if let item {
            ZStack {
                Color.clear.contentShape(Rectangle()).onTapGesture { browser.activate(side) }
                if let image = item.rawPreview {
                    Image(decorative: image, scale: 1).resizable().scaledToFit().padding(32).allowsHitTesting(false)
                } else if let error = item.loadError {
                    VStack(spacing: 15) {
                        Image(systemName: "photo.badge.exclamationmark").font(.system(size: 36, weight: .light)).foregroundStyle(.secondary)
                        Text("暂时无法显示这张照片").font(.title3.weight(.semibold))
                        Text(error).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 490).textSelection(.enabled)
                        HStack {
                            Button("重新尝试") { browser.activate(side); browser.select(item.asset.id, force: true) }
                            if browser.activeSide == side && browser.canNext {
                                Button("查看下一张") { browser.move(1) }.buttonStyle(.glassProminent)
                            }
                        }.padding(.top, 6)
                    }.padding(30)
                } else {
                    VStack(spacing: 14) {
                        ProgressView().controlSize(.regular)
                        Text(item.asset.isRaw ? "正在解码 RAW 原图…" : "正在打开照片…").font(.system(size: 12)).foregroundStyle(.secondary)
                        if !browser.immersive {
                            Text(item.asset.name).font(.system(size: 10, design: .monospaced)).foregroundStyle(.tertiary)
                        }
                    }.allowsHitTesting(false)
                }
            }
        } else if browser.isScanning {
            ProgressView("正在读取文件夹…").font(.callout)
        } else if let error = browser.scanError {
            VStack(spacing: 15) {
                Image(systemName: "externaldrive.badge.exclamationmark").font(.system(size: 35, weight: .light)).foregroundStyle(.secondary)
                Text("文件夹暂时不可用").font(.title3.weight(.semibold))
                Text(error).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 440)
                HStack { Button("重试") { browser.refresh() }; Button("重新选择文件夹…", action: browser.relocateFolder).buttonStyle(.glassProminent) }
            }.padding(30)
        } else if browser.filter != PhotoFilter() {
            ContentUnavailableView {
                Label("没有符合条件的照片", systemImage: "line.3.horizontal.decrease.circle")
            } description: { Text(browser.filter.summary) } actions: {
                Button("清除筛选") { browser.applyFilter(PhotoFilter()) }.buttonStyle(.glassProminent)
            }
        } else if browser.folder != nil {
            VStack(spacing: 14) {
                Image(systemName: "photo.on.rectangle.angled").font(.system(size: 38, weight: .ultraLight)).foregroundStyle(.tertiary)
                Text(browser.rawCount > 0 ? "这个文件夹中有 \(browser.rawCount) 张 RAW 照片" : "这里还没有可浏览的照片").font(.title3.weight(.medium))
                Text(browser.rawCount > 0 ? "开启“包含 RAW”，即可解码浏览原图。" : "在侧栏展开文件夹，选择子文件夹查看其中的照片。")
                    .font(.callout).foregroundStyle(.secondary)
                if browser.rawCount > 0 {
                    Button("显示 RAW 照片") { browser.setIncludeRaw(true) }.buttonStyle(.glassProminent)
                } else { Button("刷新文件夹") { browser.refresh() } }
            }
        } else { WelcomeView(browser: browser) }
    }
}

// Frequent magnification changes should only invalidate the toolbar readout.
private struct ZoomReadout: View {
    let browser: BrowserStore
    var body: some View {
        Text(browser.photo == nil ? "—" : "\(browser.zoomPercent)%")
            .font(.system(size: 11, design: .monospaced)).frame(width: 46).foregroundStyle(.secondary)
    }
}
