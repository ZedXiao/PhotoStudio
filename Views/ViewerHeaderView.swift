import SwiftUI
import PhotoStudioCore

struct ViewerHeaderView: View {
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
                tool("rectangle.split.2x1", "双图对比", active: browser.reference != nil, action: browser.toggleComparison)
                    .disabled(!browser.canCompare).help("双图同步对比 (C)")
                tool("info.circle", "EXIF 与文件", active: browser.showInfo) { browser.showInfo.toggle() }
                    .disabled(browser.selectedAsset == nil).help("EXIF 与文件 (I)")
                tool("chart.bar.fill", "直方图", active: browser.showHistogram) { browser.showHistogram.toggle() }
                    .disabled(browser.selectedAsset == nil).help("直方图 (H)")
                tool("line.3.horizontal.decrease.circle", "筛选照片", active: browser.filter != PhotoFilter()) { filtersOpen.toggle() }
                    .popover(isPresented: $filtersOpen) { FilterPanel(browser: browser) }
                tool("sparkles", "本地智能选片", active: browser.report != nil) { analysisOpen.toggle() }
                    .popover(isPresented: $analysisOpen) { AnalysisPanel(browser: browser) }
                tool("square.and.arrow.up", "导出原片", action: browser.showExport)
                    .disabled(!browser.canExport).help("导出原片 (⌘E)").accessibilityIdentifier("exportPhotos")
                if compact { Spacer(minLength: 0) }
                Toggle("包含 RAW", isOn: Binding(get: { browser.includeRaw }, set: browser.setIncludeRaw))
                    .toggleStyle(.switch).controlSize(.small).fixedSize().padding(.leading, 8)
                    .help("将当前文件夹内的 RAW 文件作为独立照片加入浏览")
                    .accessibilityIdentifier("includeRAW")
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16).padding(.vertical, 9)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
        .onGeometryChange(for: Bool.self) { $0.size.width < 725 } action: { compact = $0 }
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
