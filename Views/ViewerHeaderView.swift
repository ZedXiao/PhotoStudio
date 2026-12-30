import SwiftUI
import PhotoStudioCore

struct ViewerHeaderView: View {
    @ObservedObject private var keys = ShortcutStore.shared
    let browser: BrowserStore

    @State private var filtersOpen = false
    @State private var analysisOpen = false
    @State private var compact = false

    var body: some View {
        VStack(spacing: 6) {
            controls
            if browser.reference != nil || browser.batch.ids.count > 1 || browser.filter != PhotoFilter()
                || browser.analysisProgress != nil || browser.report != nil {
                CullingStatus(browser: browser) { analysisOpen = true }
            }
        }.disabled(browser.busy)
    }

    private var controls: some View {
        let layout = compact ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            HStack(spacing: 10) {
                if let asset = browser.selectedAsset {
                    Text(asset.isRaw ? "RAW" : asset.format)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .foregroundStyle(asset.isRaw ? Color.orange : .secondary)
                        .background(.quaternary, in: Capsule())
                    Text(asset.name)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    Spacer(minLength: 0)
                    ReviewControls(browser: browser).fixedSize()
                } else {
                    Image(systemName: "photo.on.rectangle").foregroundStyle(.secondary)
                    Text(browser.directoryName ?? "").lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                }
            }
            HStack(spacing: 2) {
                if !compact { Divider().frame(height: 20).padding(.trailing, 5) }
                tool("rectangle.split.2x1", browser.reference == nil ? "双图对比" : "退出对比", active: browser.reference != nil && !browser.isQuad, action: browser.toggleComparison)
                    .disabled(!browser.canCompare).help(browser.reference == nil ? "双图同步对比 (\(keys[.compare].title))" : "退出对比 (\(keys[.compare].title))")
                tool("square.grid.2x2", "四图对比", active: browser.isQuad, action: browser.toggleQuad)
                    .disabled(!browser.canQuad)
                    .help("四图对比（\(keys[.quad].title)）· 至少需要 4 张，支持预选 4 张")
                tool("scope", "对焦检查", active: browser.focusStatus != nil, action: browser.inspectFocus)
                    .disabled(!browser.canInspect)
                    .help("放大到眼睛或人脸，重复按键切换位置（\(keys[.focus].title)）")
                tool("circle.lefthalf.filled", "高光与阴影警告", active: browser.showExposure) { browser.showExposure.toggle() }
                    .disabled(!browser.canReview)
                    .help("高光溢出显示红色，深阴影显示蓝色（\(keys[.exposure].title)）")
                tool("info.circle", "EXIF 与文件", active: browser.showInfo) { browser.showInfo.toggle() }
                    .disabled(browser.selectedAsset == nil).help("EXIF 与文件 (\(keys[.info].title))")
                tool("chart.bar.fill", "直方图", active: browser.showHistogram) { browser.showHistogram.toggle() }
                    .disabled(browser.selectedAsset == nil).help("直方图 (\(keys[.histogram].title))")
                tool("line.3.horizontal.decrease.circle", "筛选照片", active: browser.filter != PhotoFilter()) { filtersOpen.toggle() }
                    .popover(isPresented: $filtersOpen) { FilterPanel(browser: browser) }
                tool("sparkles", "本地智能选片", active: browser.report != nil) { analysisOpen.toggle() }
                    .popover(isPresented: $analysisOpen) { AnalysisPanel(browser: browser) }
                tool("square.and.arrow.up", "导出原片", action: browser.showExport)
                    .disabled(!browser.canExport).help("导出原片 (\(keys[.export].title))").accessibilityIdentifier("exportPhotos")
                if compact { Spacer(minLength: 0) }
                Toggle("包含 RAW", isOn: Binding(get: { browser.includeRaw }, set: browser.setIncludeRaw))
                    .toggleStyle(.switch).controlSize(.small).fixedSize().padding(.leading, 8)
                    .help("显示或隐藏 RAW，可在设置中合并同名照片")
                    .accessibilityIdentifier("includeRAW")
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16).padding(.vertical, 9)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
        .onGeometryChange(for: Bool.self) { $0.size.width < 865 } action: { compact = $0 }
    }

    private func tool(_ symbol: String, _ title: String, active: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15.5, weight: .regular))
                .foregroundStyle(active ? Color.accentColor : Color.primary.opacity(0.73))
                .frame(width: 34, height: 34)
                .background(active ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
        }.help(title).accessibilityLabel(title)
    }
}
