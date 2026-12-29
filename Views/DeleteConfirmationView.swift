import SwiftUI
import PhotoStudioCore

struct DeleteConfirmationView: View {
    let plan: DeletePlan
    let browser: BrowserStore
    @FocusState private var panelFocused: Bool
    @State private var includeRaw: Bool
    @State private var thumbnail: CGImage?

    init(plan: DeletePlan, browser: BrowserStore) {
        self.plan = plan
        self.browser = browser
        _includeRaw = State(initialValue: !plan.companions.isEmpty && browser.library.deleteCompanionRaw)
    }
    private var total: String {
        let files = plan.targets(includeRaw: includeRaw)
        let size = ByteCountFormatter.string(fromByteCount: files.reduce(0) { $0 + $1.byteSize }, countStyle: .file)
        return "\(files.count) 个文件，共 \(size)"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 15) {
                Group {
                    if let thumbnail {
                        Image(decorative: thumbnail, scale: 1).resizable().scaledToFit()
                    } else { Image(systemName: "photo").font(.title) }
                }
                .frame(width: 96, height: 80)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                .task(id: plan.id) { thumbnail = await ImagePipeline.shared.thumbnail(plan.primary, forPreview: true) }
                VStack(alignment: .leading, spacing: 6) {
                    Text(plan.additional.isEmpty ? "将这张照片移到废纸篓？" : "将选中的 \(plan.additional.count + 1) 张照片移到废纸篓？").font(.system(size: 16, weight: .semibold))
                    Text(plan.primary.name).font(.system(size: 12, design: .monospaced)).textSelection(.enabled).lineLimit(3)
                    Text(total).font(.callout.bold())
                    Text("之后可以从系统废纸篓找回。").font(.caption).foregroundStyle(.secondary)
                }
            }
            if !plan.additional.isEmpty {
                Divider()
                Text("仅移动以下文件，不自动添加配套 RAW。").font(.callout)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(plan.targets(includeRaw: false)) { file in
                            Label(file.name, systemImage: "doc").lineLimit(2)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 130)
            } else if !plan.primary.isRaw {
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("同步删除对应 RAW 文件\(plan.companions.count > 1 ? "（\(plan.companions.count) 个）" : "")", isOn: $includeRaw)
                        .disabled(plan.companions.isEmpty || browser.isDeleting)
                        .accessibilityIdentifier("deleteCompanionRAW")
                    if plan.companions.isEmpty {
                        Text("当前目录中未找到同名 RAW 文件。").font(.caption).foregroundStyle(.secondary).padding(.leading, 20)
                    } else {
                        Group {
                            if plan.companions.count > 4 {
                                ScrollView { companionFiles }.frame(height: 120)
                            } else {
                                companionFiles
                            }
                        }.padding(.leading, 20)
                    }
                }
            }
            HStack {
                if browser.isDeleting { ProgressView().controlSize(.small); Text("正在移动…").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Button("取消", action: cancel)
                    .buttonStyle(.glass).keyboardShortcut(.cancelAction).disabled(browser.isDeleting)
                Button("移到废纸篓", role: .destructive) { browser.performDelete(plan, includeRaw: includeRaw) }
                    .keyboardShortcut(.defaultAction).buttonStyle(.glassProminent).tint(.red)
                    .disabled(browser.isDeleting || browser.deletePlan?.id != plan.id).accessibilityIdentifier("confirmTrash")
            }.padding(.top, 3)
        }
        .padding(28).frame(width: 480)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("删除照片确认")
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("deleteConfirmation")
        .focusable().focusEffectDisabled().focused($panelFocused)
        .onKeyPress(.escape) { cancel(); return .handled }
        .onKeyPress(.return) {
            if !browser.isDeleting { browser.performDelete(plan, includeRaw: includeRaw) }
            return .handled
        }
        .onAppear { panelFocused = true }
    }
    private func cancel() {
        guard !browser.isDeleting, browser.deletePlan?.id == plan.id else { return }
        browser.deletePlan = nil
    }
    private var companionFiles: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(plan.companions) { asset in
                Label(asset.name, systemImage: "doc").font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary).lineLimit(2)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
