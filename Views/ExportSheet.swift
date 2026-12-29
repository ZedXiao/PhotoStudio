import AppKit
import SwiftUI
import PhotoStudioCore

struct ExportSheet: View {
    let source: ExportSource
    let defaults: UserDefaults
    @Environment(\.dismiss) private var dismiss
    @State private var rule: ExportRule
    @State private var prepared: (rule: ExportRule, plan: ExportPlan)?
    @State private var destination: URL?
    @State private var completed = 0
    @State private var stopping = false
    @State private var job: Task<Void, Never>?
    @State private var outcome: Outcome?

    private struct Outcome {
        let copied: Int
        let failures: [TrashFailure]
        let remaining: Int
    }

    init(source: ExportSource, defaults: UserDefaults) {
        self.source = source
        self.defaults = defaults
        var initial = ExportRule()
        initial.includeRaw = source.includeRaw
        if source.selected.isEmpty { initial.content = .picked }
        _rule = State(initialValue: initial)
    }

    private var plan: ExportPlan? { prepared?.rule == rule ? prepared?.plan : nil }
    private var sameFolder: Bool {
        destination?.resolvingSymlinksInPath().standardizedFileURL.path == source.folder.resolvingSymlinksInPath().standardizedFileURL.path
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "square.and.arrow.up").font(.system(size: 24)).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text(outcome == nil ? "导出原片" : "导出结果").font(.title2.weight(.semibold))
                    Text(source.folder.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(.secondary).help(source.folder.path)
                }
                Spacer()
            }
            if let outcome {
                result(outcome)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    options
                    summary
                    Divider()
                    destinationPicker
                }.disabled(job != nil)
                actions
            }
        }
        .padding(24)
        .frame(width: 504)
        .interactiveDismissDisabled(job != nil)
        .task(id: rule) {
            let requested = rule
            let task = Task.detached(priority: .userInitiated) { [source, defaults] in
                try requested.plan(from: source) { PhotoReview.read($0, from: defaults) }
            }
            let result = try? await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
            if !Task.isCancelled, let result { prepared = (requested, result) }
        }
        .onDisappear { job?.cancel() }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("导出内容", selection: $rule.content) {
                ForEach(ExportRule.Content.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().pickerStyle(.segmented).controlSize(.large)
            if rule.content == .stars {
                HStack(spacing: 12) {
                    Picker("星级", selection: $rule.stars) {
                        ForEach(1...5, id: \.self) { star in
                            Text("\(star) 星").tag(star)
                        }
                    }.frame(width: 116, alignment: .leading)
                    Picker("星级范围", selection: $rule.comparison) {
                        ForEach(ExportRule.Comparison.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.labelsHidden().pickerStyle(.segmented)
                }
                if rule.comparison == .atMost {
                    Toggle("同时导出未评星照片", isOn: $rule.includeUnrated)
                }
            }
            if rule.usesReviews {
                HStack {
                    Picker("查找范围", selection: $rule.onlyVisible) {
                        Text("当前文件夹").tag(false)
                        Text("当前列表").tag(true)
                    }.frame(width: 227, alignment: .leading)
                    Spacer()
                    if !rule.onlyVisible && source.all.contains(where: \.isRaw) {
                        Toggle("包含 RAW", isOn: $rule.includeRaw)
                    }
                }
                Text(rule.onlyVisible ? "仅在当前筛选结果中查找。" : "不受当前筛选限制，RAW 和普通照片分别按各自的标记匹配。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var summary: some View {
        HStack(spacing: 12) {
            if let plan {
                if plan.assets.isEmpty {
                    Label("没有符合条件的照片，请调整导出内容。", systemImage: "photo.on.rectangle.angled")
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: "photo.stack").font(.title2).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(plan.assets.count) 张照片").font(.headline)
                        Text(previewNames(plan)).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(ByteCountFormatter.string(fromByteCount: plan.bytes, countStyle: .file))
                        if plan.rawCount > 0 { Text("含 \(plan.rawCount) 张 RAW").font(.caption).foregroundStyle(.secondary) }
                    }.fixedSize()
                }
            } else {
                ProgressView().controlSize(.small)
                Text("正在统计照片…")
            }
        }
        .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
    }

    private func previewNames(_ plan: ExportPlan) -> String {
        let names = plan.assets.prefix(3).map(\.name).joined(separator: "、")
        return names + (plan.assets.count > 3 ? "…" : "")
    }

    private var destinationPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "folder").font(.title3).foregroundStyle(.secondary)
                Text(destination?.path(percentEncoded: false) ?? "选择导出文件夹")
                    .lineLimit(1).truncationMode(.middle).help(destination?.path ?? "尚未选择导出位置")
                Spacer()
                Button("选择文件夹…") {
                    let panel = NSOpenPanel()
                    panel.title = "选择导出文件夹"
                    panel.prompt = "选择"
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.allowsMultipleSelection = false
                    panel.canCreateDirectories = true
                    panel.directoryURL = destination ?? source.folder
                    if panel.runModal() == .OK { destination = panel.url }
                }.fixedSize()
            }
            if sameFolder {
                Text("请选择原片所在目录以外的文件夹。").foregroundStyle(.orange).font(.callout)
            } else {
                Text("按原格式复制，不移动源文件。目标文件夹中已有的同名文件会跳过。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var actions: some View {
        HStack {
            if let job, let plan {
                ProgressView(value: Double(completed), total: Double(plan.assets.count))
                Text("\(completed) / \(plan.assets.count)").monospacedDigit()
                Button(stopping ? "正在停止…" : "停止导出") {
                    stopping = true
                    job.cancel()
                }.disabled(stopping)
            } else {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("导出") { startExport() }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .disabled(destination == nil || sameFolder || plan?.assets.isEmpty != false)
            }
        }
    }

    private func startExport() {
        guard job == nil, let destination, !sameFolder, let plan, !plan.assets.isEmpty else { return }
        let assets = plan.assets
        job = Task {
            let worker = Task.detached(priority: .userInitiated) {
                PhotoTransfer.copy.execute(assets, to: destination) { done in
                    if done == assets.count || done.isMultiple(of: max(1, assets.count / 200)) {
                        Task { @MainActor in completed = done }
                    }
                }
            }
            let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            outcome = Outcome(copied: result.completed.count, failures: result.failures,
                              remaining: assets.count - result.completed.count - result.failures.count)
            job = nil
        }
    }

    @ViewBuilder private func result(_ outcome: Outcome) -> some View {
        Text("已导出 \(outcome.copied) 张，跳过 \(outcome.failures.count) 张。").font(.headline)
        if outcome.remaining > 0 { Text("已停止，另有 \(outcome.remaining) 张未处理。") }
        if let destination {
            Label(destination.path(percentEncoded: false), systemImage: "folder")
                .foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
        }
        if !outcome.failures.isEmpty {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(outcome.failures.indices, id: \.self) { index in
                        let failure = outcome.failures[index]
                        Text(failure.name + "  " + failure.reason).font(.callout).textSelection(.enabled)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 145)
        }
        HStack {
            if let destination {
                Button("在访达中打开") { NSWorkspace.shared.open(destination) }
            }
            Spacer()
            Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
        }
    }
}
