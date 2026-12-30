import SwiftUI

private struct BrowserFocusKey: FocusedValueKey { typealias Value = BrowserStore }
extension FocusedValues {
    var photoBrowser: BrowserStore? {
        get { self[BrowserFocusKey.self] }
        set { self[BrowserFocusKey.self] = newValue }
    }
}

struct BrowserCommands: Commands {
    @ObservedObject private var keys = ShortcutStore.shared
    @FocusedValue(\.photoBrowser) private var browser
    @Environment(\.openWindow) private var openWindow
    @AppStorage("canvasBackground") private var background = CanvasBackground.system
    @AppStorage("showFilmstrip") private var showFilmstrip = true
    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("打开照片…") { browser?.openImage() }.keyboardShortcut("o").disabled(browser == nil || browser?.deletePlan != nil)
            Button("添加文件夹…") { browser?.addFolders() }.keyboardShortcut("o", modifiers: [.command, .shift]).disabled(browser == nil || browser?.deletePlan != nil)
            Divider()
            Button("导出原片…") { browser?.showExport() }.keyboardShortcut(keys.shortcut(.export))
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
            }.keyboardShortcut(keys.shortcut(.raw)).disabled(browser?.folder == nil || browser?.deletePlan != nil)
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
                        .keyboardShortcut(keys.shortcut(PhotoCommand.ratings[rating]))
                }
                Divider()
                Button("保留") { browser?.flag(.pick) }.keyboardShortcut(keys.shortcut(.pick))
                Button("淘汰") { browser?.flag(.reject) }.keyboardShortcut(keys.shortcut(.reject))
                Button("清除标记") { browser?.flag(.none) }.keyboardShortcut(keys.shortcut(.clear))
            }.disabled(browser?.canReview != true)
        }
        CommandGroup(after: .sidebar) {
            Button(browser?.isQuad == true ? "退出四图对比" : "四图对比") { browser?.toggleQuad() }
                .keyboardShortcut(keys.shortcut(.quad)).disabled(browser?.canQuad != true)
            Button(browser?.reference == nil ? "双图对比" : "退出对比") { browser?.toggleComparison() }
                .keyboardShortcut(keys.shortcut(.compare)).disabled(browser?.canCompare != true)
            Group {
                Button("激活左图") { if let browser { browser.activate(browser.rowLeft) } }.keyboardShortcut(keys.shortcut(.left))
                Button("激活右图") { if let browser { browser.activate(browser.rowRight) } }.keyboardShortcut(keys.shortcut(.right))
                Button("激活下一个画面") { browser?.nextPane() }.keyboardShortcut(keys.shortcut(.nextPane))
                Button("交换左右照片") { browser?.swapComparison() }
                    .keyboardShortcut(keys.shortcut(.swap)).disabled(browser?.canSwap != true)
            }
            .disabled(browser?.reference == nil || browser?.canReview != true)
            Group {
                Button("对焦检查") { browser?.inspectFocus() }
                    .keyboardShortcut(keys.shortcut(.focus)).disabled(browser?.canInspect != true)
                Button(browser?.showExposure == true ? "关闭高光与阴影警告" : "高光与阴影警告") {
                    browser?.showExposure.toggle()
                }.keyboardShortcut(keys.shortcut(.exposure)).disabled(browser?.canReview != true)
            }
            Button(browser?.showInfo == true ? "隐藏 EXIF" : "显示 EXIF") { browser?.showInfo.toggle() }
                .keyboardShortcut(keys.shortcut(.info)).disabled(browser?.canReview != true || browser?.immersive == true)
            Button(browser?.immersive == true ? "退出沉浸模式" : "沉浸模式") { browser?.toggleImmersive() }
                .keyboardShortcut(.tab, modifiers: []).disabled(browser?.canReview != true)
            Button(browser?.showHistogram == true ? "隐藏直方图" : "显示直方图") { browser?.showHistogram.toggle() }
                .keyboardShortcut(keys.shortcut(.histogram)).disabled(browser?.canReview != true || browser?.immersive == true)
            Menu("预览背景") {
                Picker("预览背景", selection: $background) {
                    ForEach(CanvasBackground.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.inline)
            }
            Button(showFilmstrip ? "隐藏缩略图栏" : "显示缩略图栏") { showFilmstrip.toggle() }
                .keyboardShortcut(keys.shortcut(.filmstrip))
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
