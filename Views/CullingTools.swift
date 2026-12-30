import SwiftUI
import PhotoStudioCore

struct FilterPanel: View {
    let browser: BrowserStore
    private func field<T>(_ keyPath: WritableKeyPath<PhotoFilter, T>) -> Binding<T> {
        Binding(get: { browser.filter[keyPath: keyPath] }, set: { value in
            var filter = browser.filter
            filter[keyPath: keyPath] = value
            browser.applyFilter(filter)
        })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("筛选照片").font(.headline)
                Spacer()
                Text("\(browser.visible.count) 张").foregroundStyle(.secondary)
                Button("重置") { browser.applyFilter(PhotoFilter()) }.disabled(browser.filter == PhotoFilter())
            }
            Divider()
            Picker("星级", selection: field(\.rating)) {
                ForEach(PhotoFilter.Rating.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("标记", selection: field(\.mark)) {
                ForEach(PhotoFilter.Mark.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Picker("格式", selection: field(\.format)) {
                ForEach(PhotoFilter.Format.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            if let report = browser.report {
                Picker("智能", selection: field(\.suggestion)) {
                    ForEach(PhotoFilter.Suggestion.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                if !report.groups.isEmpty {
                    Picker("分组", selection: field(\.group)) {
                        Text("不限分组").tag(nil as Int?)
                        ForEach(report.groups.keys.sorted(), id: \.self) { group in
                            Text("相似组 \(group) · \(report.groups[group] ?? 0) 张").tag(Optional(group))
                        }
                    }
                }
            }
            Text("多项条件同时生效。选 RAW 会开启“包含 RAW”。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(18).frame(width: 290)
    }
}

struct AnalysisPanel: View {
    let browser: BrowserStore
    @Environment(\.dismiss) private var dismiss

    private func show(_ suggestion: PhotoFilter.Suggestion, group: Int? = nil) {
        var value = PhotoFilter()
        value.suggestion = suggestion
        value.group = group
        browser.applyFilter(value)
        dismiss()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("本地智能选片", systemImage: "sparkles").font(.headline)
            Text("按文件顺序比较近期相似画面，结合 Vision 美感评分和局部清晰度推荐。分析当前目录中已启用的格式，忽略筛选条件。")
            Text("只在本机分析缩略图，不上传照片，不更改星级、标记或原片。建议用 100% 放大复核焦点。")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            if let done = browser.analysisProgress {
                ProgressView(value: Double(done), total: Double(max(1, browser.analysisTotal)))
                HStack {
                    Text("正在分析 \(done) / \(browser.analysisTotal)").monospacedDigit()
                    Spacer()
                    Button("取消", action: browser.cancelAnalysis)
                }
            } else {
                if let report = browser.report {
                    Text("已分析 \(report.photos.count) 张 · \(report.groups.count) 个相似组").font(.headline)
                    HStack {
                        Button("推荐 \(report.recommended)") { show(.recommended) }.disabled(report.recommended == 0)
                        Button("相似 \(report.groups.values.reduce(0,+))") { show(.similar) }.disabled(report.groups.isEmpty)
                        Button("疑似模糊 \(report.soft)") { show(.soft) }.disabled(report.soft == 0)
                    }
                    if report.skipped > 0 || report.limited > 0 {
                        Text("\(report.skipped) 张无法读取，\(report.limited) 张未获得完整 Vision 结果。")
                            .foregroundStyle(.orange).font(.caption)
                    }
                    if !report.groups.isEmpty {
                        ScrollView {
                            LazyVStack(spacing: 6) {
                                ForEach(report.groups.keys.sorted(), id: \.self) { group in
                                    Button { show(.all, group: group) } label: {
                                        HStack {
                                            Label("相似组 \(group)", systemImage: "square.stack")
                                            Spacer()
                                            Text("\(report.groups[group] ?? 0) 张").foregroundStyle(.secondary)
                                            Image(systemName: "chevron.right").font(.caption)
                                        }.padding(6).contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                }
                            }
                        }.frame(height: min(140, CGFloat(report.groups.count * 35)))
                    }
                    if let id = browser.selection, let advice = report.photos[id] {
                        Divider()
                        Text("当前照片").font(.headline)
                        Text(advice.sharpness == nil ? "纹理不足，无法判断清晰度" : advice.soft ? "疑似模糊，建议复核" : "检测到清晰边缘")
                        if let score = advice.aesthetic {
                            Text("Vision 美感评分 \(score, specifier: "%.2f")（−1 至 1）")
                        }
                        if advice.recommended {
                            Label(advice.group == nil ? "单张推荐" : "组内首选", systemImage: "sparkles")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
                HStack {
                    if browser.report != nil { Button("清除结果", action: browser.clearAnalysis) }
                    Spacer()
                    Button(browser.report == nil ? "开始分析" : "重新分析", action: browser.analyze)
                        .buttonStyle(.borderedProminent)
                        .disabled(browser.isScanning || browser.snapshot.assets.isEmpty ||
                                  (!browser.includeRaw && browser.rawCount == browser.snapshot.assets.count))
                }
            }
        }.fixedSize(horizontal: false, vertical: true).padding(18).frame(width: 340)
    }
}

struct CullingStatus: View {
    @ObservedObject private var keys = ShortcutStore.shared
    let browser: BrowserStore
    let showAnalysis: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            if browser.reference != nil {
                Label(browser.isQuad ? "四图 · 操作 \(browser.activeSide.badge)" : "同步对比 · 操作\(browser.activeSide.title)", systemImage: "link")
                    .help("点击选择操作侧，或按 \(keys[.left].title) 和 \(keys[.right].title) 切换。拖入缩略图可换图。")
                Button("交换", action: browser.swapComparison).disabled(!browser.canSwap).help("交换左右照片（\(keys[.swap].title)）")
                Button("退出对比", action: browser.toggleComparison)
            } else if browser.batch.ids.count > 1 {
                Text("已选 \(browser.batch.ids.count) 张").fontWeight(.semibold)
                Button("取消多选", action: browser.clearBatch)
            }
            if browser.filter != PhotoFilter() {
                Button { browser.applyFilter(PhotoFilter()) } label: {
                    Label("\(browser.filter.summary) · \(browser.visible.count) 张", systemImage: "xmark.circle.fill")
                }.help("清除筛选")
            }
            Spacer(minLength: 0)
            if let done = browser.analysisProgress {
                ProgressView().controlSize(.mini)
                Button("分析中 \(done)/\(browser.analysisTotal)", action: showAnalysis)
                Button("取消", action: browser.cancelAnalysis)
            } else if let report = browser.report {
                Button(action: showAnalysis) {
                    Label("推荐 \(report.recommended) · 相似 \(report.groups.count) 组 · 疑似模糊 \(report.soft)", systemImage: "sparkles")
                }
            }
        }
        .lineLimit(1).font(.callout).controlSize(.small)
        .padding(.horizontal, 10).frame(height: 24)
    }
}

struct ExifPanel: View {
    let asset: PhotoAsset
    let photo: DecodedPhoto
    let close: () -> Void
    private func row(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(name).foregroundStyle(.secondary).frame(width: 50, alignment: .leading)
            Text(value.isEmpty ? "—" : value).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .trailing).multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }.font(.callout)
    }
    var body: some View {
        let info = photo.metadata
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("EXIF 与文件").font(.headline)
                Spacer()
                Button(action: close) { Image(systemName: "xmark") }.buttonStyle(.plain).accessibilityLabel("关闭 EXIF")
            }
            row("文件", asset.name)
            row("尺寸", "\(photo.image.width) × \(photo.image.height)")
            row("大小", ByteCountFormatter.string(fromByteCount: asset.byteSize, countStyle: .file))
            row("解码", photo.engine)
            Divider()
            row("拍摄", info.capturedAt)
            row("相机", info.camera)
            row("镜头", info.lens)
            if let focal = info.focalLength, focal > 0 { row("焦距", String(format: "%.1f mm", focal)) }
            if let aperture = info.aperture, aperture > 0 { row("光圈", String(format: "ƒ/%.1f", aperture)) }
            if let time = info.shutter, time > 0 {
                row("快门", time < 1 ? String(format: "1/%.0f s", 1/time) : String(format: "%.1f s", time))
            }
            if let iso = info.iso, iso > 0 { row("ISO", String(format: "%.0f", iso)) }
            if [info.focalLength, info.aperture, info.shutter, info.iso].allSatisfy({ ($0 ?? 0) <= 0 }) {
                row("曝光", "—")
            }
        }.padding(14).frame(width: 280).glassEffect(.regular, in: .rect(cornerRadius: 18))
    }
}
