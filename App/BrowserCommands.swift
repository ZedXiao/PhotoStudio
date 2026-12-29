import SwiftUI

private struct BrowserFocusKey: FocusedValueKey { typealias Value = BrowserStore }
extension FocusedValues {
    var photoBrowser: BrowserStore? {
        get { self[BrowserFocusKey.self] }
        set { self[BrowserFocusKey.self] = newValue }
    }
}

struct BrowserCommands: Commands {
    @FocusedValue(\.photoBrowser) private var browser
    @Environment(\.openWindow) private var openWindow
    @AppStorage("canvasBackground") private var background = CanvasBackground.system
    @AppStorage("showFilmstrip") private var showFilmstrip = true
    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("打开照片…") { browser?.openImage() }.keyboardShortcut("o").disabled(browser == nil || browser?.deletePlan != nil)
            Button("添加文件夹…") { browser?.addFolders() }.keyboardShortcut("o", modifiers: [.command, .shift]).disabled(browser == nil || browser?.deletePlan != nil)
            Divider()
            Button("导出原片…") { browser?.showExport() }.keyboardShortcut("e")
                .disabled(browser?.canExport != true)
            Button("刷新文件夹") { browser?.refresh() }.keyboardShortcut("r").disabled(browser?.folder == nil || browser?.deletePlan != nil)
        }
        CommandGroup(replacing: .undoRedo) {
            if let browser, browser.canUndoTrash {
                Button("撤销移到废纸篓") { browser.undoTrash() }.keyboardShortcut("z")
            }
        }
        CommandMenu("照片") {
            Button("上一张") { browser?.move(-1) }.keyboardShortcut(.leftArrow, modifiers: []).disabled(browser?.canPrevious != true || browser?.deletePlan != nil)
            Button("下一张") { browser?.move(1) }.keyboardShortcut(.rightArrow, modifiers: []).disabled(browser?.canNext != true || browser?.deletePlan != nil)
            Divider()
            Button("放大") { browser?.requestZoom(.zoomIn) }.keyboardShortcut("=").disabled(browser?.photo == nil || browser?.deletePlan != nil || browser?.galleryExpanded == true)
            Button("缩小") { browser?.requestZoom(.zoomOut) }.keyboardShortcut("-").disabled(browser?.photo == nil || browser?.deletePlan != nil || browser?.galleryExpanded == true)
            Button("适应窗口") { browser?.requestZoom(.fit) }.keyboardShortcut("0").disabled(browser?.photo == nil || browser?.deletePlan != nil || browser?.galleryExpanded == true)
            Button("实际大小（100%）") { browser?.requestZoom(.actual) }.keyboardShortcut("1").disabled(browser?.photo == nil || browser?.deletePlan != nil || browser?.galleryExpanded == true)
            Divider()
            Button(browser?.includeRaw == true ? "隐藏 RAW 照片" : "显示 RAW 照片") {
                if let browser { browser.setIncludeRaw(!browser.includeRaw) }
            }.keyboardShortcut("r", modifiers: [.command, .shift]).disabled(browser?.folder == nil || browser?.deletePlan != nil)
            Divider()
            Button("移到废纸篓…") { browser?.askDelete() }.keyboardShortcut(.delete).disabled(browser?.selectedAsset == nil || browser?.deletePlan != nil)
        }
        CommandMenu("选片") {
            Button("全选当前列表") { browser?.selectAll() }.keyboardShortcut("a")
                .disabled(browser?.canReview != true || browser?.reference != nil || browser?.immersive == true)
            Button("取消多选") { browser?.clearBatch() }.keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled((browser?.batch.ids.count ?? 0) < 2 || browser?.deletePlan != nil)
            Button("复制所选原片到…") { browser?.transferSelection(.copy) }.disabled(browser?.canReview != true)
            Button("移动所选原片到…") { browser?.transferSelection(.move) }.disabled(browser?.canReview != true)
            Divider()
            Group {
                ForEach(0...5, id: \.self) { rating in
                    Button(rating == 0 ? "清除星级" : "\(rating) 星") { browser?.rate(rating) }
                        .keyboardShortcut(KeyEquivalent(Character(String(rating))), modifiers: [])
                }
                Divider()
                Button("保留") { browser?.flag(.pick) }.keyboardShortcut("p", modifiers: [])
                Button("淘汰") { browser?.flag(.reject) }.keyboardShortcut("x", modifiers: [])
                Button("清除标记") { browser?.flag(.none) }.keyboardShortcut("u", modifiers: [])
            }.disabled(browser?.canReview != true)
        }
        CommandGroup(after: .sidebar) {
            Button(browser?.reference == nil ? "双图对比" : "退出对比") { browser?.toggleComparison() }
                .keyboardShortcut("c", modifiers: []).disabled(browser?.canCompare != true)
            Group {
                Button("激活左图") { browser?.activate(.left) }.keyboardShortcut("[", modifiers: [])
                Button("激活右图") { browser?.activate(.right) }.keyboardShortcut("]", modifiers: [])
                Button("交换左右照片") { browser?.swapComparison() }
                    .keyboardShortcut("s", modifiers: []).disabled(browser?.canSwap != true)
            }
            .disabled(browser?.reference == nil || browser?.canReview != true)
            Button(browser?.showInfo == true ? "隐藏 EXIF" : "显示 EXIF") { browser?.showInfo.toggle() }
                .keyboardShortcut("i", modifiers: []).disabled(browser?.canReview != true || browser?.immersive == true)
            Button(browser?.immersive == true ? "退出沉浸模式" : "沉浸模式") { browser?.toggleImmersive() }
                .keyboardShortcut(.tab, modifiers: []).disabled(browser?.canReview != true)
            Button(browser?.showHistogram == true ? "隐藏直方图" : "显示直方图") { browser?.showHistogram.toggle() }
                .keyboardShortcut("h", modifiers: []).disabled(browser?.canReview != true || browser?.immersive == true)
            Menu("预览背景") {
                Picker("预览背景", selection: $background) {
                    ForEach(CanvasBackground.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.inline)
            }
            Button(showFilmstrip ? "隐藏缩略图栏" : "显示缩略图栏") { showFilmstrip.toggle() }
                .keyboardShortcut("t", modifiers: [.command, .option])
        }
        CommandGroup(replacing: .help) {
            Button("查看快捷键…") { openWindow(id: "shortcuts") }.keyboardShortcut("/")
            Button("RAW 相机兼容…") { openWindow(id: "compatibility") }
            Button("使用说明") {
                if let url = AppResources.bundle.url(forResource: "Help", withExtension: "html", subdirectory: "Resources") { NSWorkspace.shared.open(url) }
            }
        }
    }
}
