import SwiftUI
import PhotoStudioCore

struct ViewerFooterView: View {
    let browser: BrowserStore
    let showFilmstrip: Bool
    @AppStorage("showCameraMetadata") private var showCameraMetadata = true

    var body: some View {
        VStack(spacing: 0) {
            if !browser.visible.isEmpty, showFilmstrip {
                FilmstripView(browser: browser)
                Divider().padding(.horizontal, 16)
            }
            HStack(spacing: 12) {
                if let photo = browser.photo {
                    Text("\(photo.image.width) × \(photo.image.height)").monospacedDigit()
                    if showCameraMetadata {
                        if !photo.metadata.camera.isEmpty { Text(photo.metadata.camera).lineLimit(1) }
                        if !photo.metadata.exposureDescription.isEmpty { Text(photo.metadata.exposureDescription).lineLimit(1) }
                    }
                    Spacer(minLength: 5)
                    if browser.selectedAsset?.isRaw == true {
                        Label(photo.engine, systemImage: "checkmark.circle").lineLimit(1)
                    }
                    if let asset = browser.selectedAsset {
                        Text(ByteCountFormatter.string(fromByteCount: asset.byteSize, countStyle: .file))
                    }
                } else {
                    Image(systemName: "photo.stack")
                    Text("\(browser.visible.count) 张照片")
                    Spacer()
                    if browser.isScanning { ProgressView().controlSize(.mini) }
                }
                if let counts = browser.progress.counts, counts.total > 0 {
                    ProgressSummary(browser: browser, counts: counts).layoutPriority(1)
                }
                ThumbnailSizeSlider().controlSize(.small)
                if !browser.snapshot.warnings.isEmpty {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                        .help(browser.snapshot.warnings.joined(separator: "\n"))
                }
            }
            .font(.system(size: 10)).foregroundStyle(.secondary)
            .padding(.horizontal, 17).frame(height: 32)
        }
    }
}

private struct ProgressSummary: View {
    let browser: BrowserStore
    let counts: ReviewCounts
    @State private var showing = false

    var body: some View {
        Button { showing.toggle() } label: {
            HStack(spacing: 6) {
                ProgressView(value: Double(counts.done), total: Double(counts.total))
                    .progressViewStyle(.linear).frame(width: 44)
                Text("\(counts.done)/\(counts.total)").monospacedDigit()
                Image(systemName: "chevron.up").font(.caption2)
            }.contentShape(Rectangle()).fixedSize()
        }
        .buttonStyle(.plain)
        .help("选片进度 · 查看统计与筛选")
        .popover(isPresented: $showing) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("选片进度").font(.headline)
                    Spacer()
                    Text(Double(counts.done) / Double(counts.total), format: .percent.precision(.fractionLength(0)))
                        .font(.headline).foregroundStyle(Color.accentColor)
                }
                Text("当前文件夹 · 已处理 \(counts.done) / \(counts.total)").foregroundStyle(.secondary)
                Divider()
                row(.pick, counts.picked, "checkmark.circle", .green)
                row(.reject, counts.rejected, "xmark.circle", .red)
                row(.ratedOnly, counts.ratedOnly, "star", .orange)
                row(.pending, counts.pending, "circle", .secondary)
                Divider()
                Button("查看全部") { browser.applyFilter(PhotoFilter()); showing = false }
                Text("按浏览列表统计，合并组按封面计。点选分类重新筛选。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.font(.body).padding(16).frame(width: 248)
        }
    }

    private func row(_ mark: PhotoFilter.Mark, _ count: Int, _ icon: String, _ tint: Color) -> some View {
        Button {
            browser.showProgress(mark)
            showing = false
        } label: {
            HStack {
                Image(systemName: icon).foregroundStyle(tint).frame(width: 16)
                Text(mark.rawValue)
                Spacer()
                Text("\(count)").monospacedDigit()
                Image(systemName: browser.filter.mark == mark ? "checkmark" : "chevron.right").foregroundStyle(.secondary)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
