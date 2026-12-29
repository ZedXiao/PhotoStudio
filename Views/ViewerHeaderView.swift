import SwiftUI
import PhotoStudioCore

struct ViewerHeaderView: View {
    let browser: BrowserStore

    @State private var filtersOpen = false
    @State private var analysisOpen = false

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
        HStack(spacing: 9) {
            if let asset = browser.selectedAsset {
                Text(asset.isRaw ? "RAW" : asset.format)
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .foregroundStyle(asset.isRaw ? Color.orange : .secondary)
                    .background(.quaternary, in: Capsule())
                Text(asset.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            } else {
                Image(systemName: "photo.on.rectangle").foregroundStyle(.secondary)
                Text(browser.directoryName ?? "").font(.system(size: 13, weight: .medium))
            }
            Spacer(minLength: 4)
            if browser.selectedAsset != nil {
                ReviewControls(browser: browser)
                Divider().frame(height: 16)
                Button(action: browser.toggleComparison) {
                    Image(systemName: "rectangle.split.2x1")
                        .foregroundStyle(browser.reference != nil ? Color.accentColor : .secondary)
                }.disabled(!browser.canCompare).help("双图同步对比 (C)").accessibilityLabel("双图对比")
                Button { browser.showInfo.toggle() } label: {
                    Image(systemName: "info.circle")
                        .foregroundStyle(browser.showInfo ? Color.accentColor : .secondary)
                }.help("EXIF 与文件 (I)").accessibilityLabel("EXIF 与文件")
                Button { browser.showHistogram.toggle() } label: {
                    Image(systemName: "chart.bar.fill")
                        .foregroundStyle(browser.showHistogram ? Color.accentColor : .secondary)
                }
                .buttonStyle(.plain).help("直方图 (H)").accessibilityLabel("直方图")
            }
            Button { filtersOpen.toggle() } label: {
                Image(systemName: browser.filter == PhotoFilter() ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    .foregroundStyle(browser.filter != PhotoFilter() ? Color.accentColor : .secondary)
            }.help("筛选照片").accessibilityLabel("筛选照片")
                .popover(isPresented: $filtersOpen) { FilterPanel(browser: browser) }
            Button { analysisOpen.toggle() } label: {
                Image(systemName: "sparkles").foregroundStyle(browser.report != nil ? Color.accentColor : .secondary)
            }.help("本地智能选片").accessibilityLabel("本地智能选片")
                .popover(isPresented: $analysisOpen) { AnalysisPanel(browser: browser) }
            Menu {
                Button("全选当前列表", action: browser.selectAll).disabled(browser.reference != nil)
                Button("取消多选", action: browser.clearBatch).disabled(browser.batch.ids.count < 2)
                Divider()
                Button("复制所选原片到…") { browser.transferSelection(.copy) }
                Button("移动所选原片到…") { browser.transferSelection(.move) }
                Button("移到废纸篓…", role: .destructive, action: browser.askDelete)
            } label: { Image(systemName: "ellipsis.circle") }
                .menuIndicator(.hidden).menuStyle(.borderlessButton).fixedSize()
                .disabled(!browser.canReview || browser.isScanning)
                .help("批量操作 · ⌘ 点选，⇧ 连选").accessibilityLabel("批量操作")
            Toggle("包含 RAW", isOn: Binding(get: { browser.includeRaw }, set: browser.setIncludeRaw))
                .toggleStyle(.switch).controlSize(.small)
                .help("将当前文件夹内的 RAW 文件作为独立照片加入浏览")
                .accessibilityIdentifier("includeRAW")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 17).frame(height: 48)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }
}
