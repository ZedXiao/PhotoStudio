import SwiftUI

struct ShortcutGuideView: View {
    @ObservedObject private var store = ShortcutStore.shared
    @State private var query = ""
    @State private var editing: PhotoCommand?
    @State private var confirming = false
    private let groups: [(String, [PhotoCommand])] = [
        ("多图对比", [.compare, .quad, .left, .right, .nextPane, .swap]),
        ("选片与标记", [.pick, .reject, .clear] + PhotoCommand.ratings),
        ("浏览与导出", [.focus, .exposure, .info, .histogram, .raw, .filmstrip, .export])
    ]
    private let fixed: [(String, String)] = [
        ("上一张 / 下一张", "← / →"), ("进入或退出沉浸模式", "Tab"),
        ("替换左图 / 右图", "⌥ / ⇧ 点按缩略图"), ("替换指定画面", "拖动缩略图到画面"),
        ("锁定或解锁换图", "点按画面左上角的锁"),
        ("放大 / 缩小", "⌘ = / ⌘ −"), ("适应窗口 / 实际大小", "⌘ 0 / ⌘ 1"),
        ("切换适应窗口与实际大小", "双击照片"), ("临时查看指针处的细节", "按住空格"),
        ("逐张 / 连续多选", "⌘ / ⇧ 点按缩略图"), ("全选当前列表", "⌘ A"), ("取消多选", "⇧ ⌘ A"),
        ("打开照片 / 添加文件夹", "⌘ O / ⇧ ⌘ O"), ("刷新文件夹", "⌘ R"),
        ("移到废纸篓 / 撤销删除", "⌘ ⌫ / ⌘ Z"), ("收起照片总览", "Esc"), ("查看快捷键", "⌘ /")
    ]

    private func matches(_ title: String) -> Bool {
        query.isEmpty || title.localizedCaseInsensitiveContains(query)
    }
    var body: some View {
        let filtered = fixed.filter { matches($0.0 + $0.1) }
        let sections = groups.map { group in
            (group.0, group.1.filter { matches(group.0 + $0.definition.0 + store[$0].title) })
        }.filter { !$0.1.isEmpty }
        VStack(spacing: 0) {
            HStack {
                Text("点击按键即可修改").foregroundStyle(.secondary)
                Spacer()
                Button("恢复默认…") { confirming = true }
            }.padding(16)
            Divider()
            Form {
                ForEach(sections, id: \.0) { section in
                    Section(section.0) {
                        ForEach(section.1) { action in
                            LabeledContent(action.definition.0) {
                                Button(store[action].title) { editing = action }
                                    .accessibilityLabel("修改\(action.definition.0)，当前为 \(store[action].title)")
                            }
                        }
                    }
                }
                if !filtered.isEmpty {
                    Section("固定快捷键与手势") {
                        ForEach(filtered, id: \.0) { row in LabeledContent(row.0, value: row.1) }
                    }
                }
            }.formStyle(.grouped)
                .overlay { if filtered.isEmpty && sections.isEmpty { ContentUnavailableView.search(text: query) } }
        }
        .searchable(text: $query, prompt: "搜索操作或按键")
        .sheet(item: $editing) { command in ShortcutEditor(command: command, store: store) }
        .confirmationDialog("恢复所有默认快捷键？", isPresented: $confirming) {
            Button("恢复默认快捷键") { store.reset() }
        }
        .frame(minWidth: 430, minHeight: 350)
    }
}

private struct ShortcutEditor: View {
    let command: PhotoCommand
    @ObservedObject var store: ShortcutStore
    @State private var value: KeyBinding
    @Environment(\.dismiss) private var dismiss
    init(command: PhotoCommand, store: ShortcutStore) {
        self.command = command
        self.store = store
        _value = State(initialValue: store[command])
    }
    private func modifier(_ flag: EventModifiers, _ name: String) -> some View {
        Toggle(name, isOn: Binding(get: { value.modifiers.contains(flag) }, set: { enabled in
            if enabled { value.modifiers.insert(flag) } else { value.modifiers.remove(flag) }
        })).toggleStyle(.button)
    }
    var body: some View {
        let conflict = store.conflict(value, for: command)
        VStack(alignment: .leading, spacing: 16) {
            Text(command.definition.0).font(.headline)
            HStack {
                modifier(.control, "⌃"); modifier(.option, "⌥"); modifier(.shift, "⇧"); modifier(.command, "⌘")
                Picker("按键", selection: $value.key) {
                    ForEach(KeyBinding.allowed, id: \.self) { Text($0.uppercased()).tag($0) }
                }.labelsHidden().frame(width: 74)
                Spacer()
                Text(value.title).font(.title3.monospaced())
            }
            if let conflict { Text(conflict).foregroundStyle(.orange) }
            HStack {
                Button("恢复此项") { value = command.definition.1 }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") { if store.assign(value, to: command) { dismiss() } }
                    .disabled(conflict != nil).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 436)
    }
}
