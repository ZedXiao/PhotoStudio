import SwiftUI

struct ShortcutGuideView: View {
    @State private var query = ""
    private struct ShortcutGroup {
        let title: String
        let rows: [(action: String, keys: String)]
    }

    private static let sections = [
        ShortcutGroup(title: "双图对比", rows: [
            ("进入或退出对比", "C"),
            ("激活左图", "["),
            ("激活右图", "]"),
            ("交换左右照片", "S"),
            ("替换左图", "⌥ 点按缩略图"),
            ("替换右图", "⇧ 点按缩略图"),
            ("替换指定一侧", "拖动缩略图到画面"),
            ("锁定或解锁换图", "点按画面左上角的锁")
        ]),
        ShortcutGroup(title: "浏览与缩放", rows: [
            ("上一张 / 下一张", "← / →"),
            ("进入或退出沉浸模式", "Tab"),
            ("显示或隐藏 EXIF", "I"),
            ("显示或隐藏直方图", "H"),
            ("放大 / 缩小", "⌘ = / ⌘ −"),
            ("适应窗口", "⌘ 0"),
            ("实际大小（100%）", "⌘ 1"),
            ("切换适应窗口与实际大小", "双击照片"),
            ("临时查看指针处的细节", "按住空格"),
            ("显示或隐藏 RAW", "⇧ ⌘ R"),
            ("显示或隐藏缩略图栏", "⌥ ⌘ T"),
            ("收起照片总览", "Esc")
        ]),
        ShortcutGroup(title: "选片与标记", rows: [
            ("设置星级", "1 – 5"),
            ("清除星级", "0"),
            ("保留", "P"),
            ("淘汰", "X"),
            ("清除标记", "U"),
            ("逐张多选（单图模式）", "⌘ 点按缩略图"),
            ("连续多选（单图模式）", "⇧ 点按缩略图"),
            ("全选当前列表", "⌘ A"),
            ("取消多选", "⇧ ⌘ A")
        ]),
        ShortcutGroup(title: "文件与帮助", rows: [
            ("打开照片", "⌘ O"),
            ("添加文件夹", "⇧ ⌘ O"),
            ("刷新文件夹", "⌘ R"),
            ("导出原片", "⌘ E"),
            ("移到废纸篓", "⌘ ⌫"),
            ("撤销最近一次删除", "⌘ Z"),
            ("查看快捷键", "⌘ /")
        ])
    ]

    private var matches: [ShortcutGroup] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return Self.sections }
        return Self.sections.compactMap { section in
            if section.title.localizedCaseInsensitiveContains(term) { return section }
            let rows = section.rows.filter {
                $0.action.localizedCaseInsensitiveContains(term) || $0.keys.localizedCaseInsensitiveContains(term)
            }
            return rows.isEmpty ? nil : ShortcutGroup(title: section.title, rows: rows)
        }
    }

    var body: some View {
        let sections = matches
        Form {
            ForEach(sections, id: \.title) { section in
                Section(section.title) {
                    ForEach(section.rows, id: \.action) { row in
                        LabeledContent(row.action) {
                            Text(row.keys).font(.body.weight(.medium)).monospacedDigit()
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .overlay { if sections.isEmpty { ContentUnavailableView.search(text: query) } }
        .searchable(text: $query, prompt: "搜索操作或按键")
        .frame(minWidth: 430, minHeight: 350)
    }
}
