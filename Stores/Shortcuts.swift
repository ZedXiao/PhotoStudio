import SwiftUI

enum PhotoCommand: String, CaseIterable, Identifiable {
    case compare, left, right, swap, info, histogram, pick, reject, clear, export, raw, filmstrip
    case zero, one, two, three, four, five
    case quad, focus, exposure, nextPane
    static let ratings: [Self] = [.zero, .one, .two, .three, .four, .five]
    var id: String { rawValue }

    var definition: (String, KeyBinding) {
        switch self {
        case .quad: ("四图对比", KeyBinding("g"))
        case .focus: ("对焦检查 · 下一个位置", KeyBinding("f"))
        case .exposure: ("高光与阴影警告", KeyBinding("j"))
        case .nextPane: ("激活下一个画面", KeyBinding("d"))
        case .compare: ("进入或退出双图对比", KeyBinding("c"))
        case .left: ("激活左图", KeyBinding("["))
        case .right: ("激活右图", KeyBinding("]"))
        case .swap: ("交换左右照片", KeyBinding("s"))
        case .info: ("显示或隐藏 EXIF", KeyBinding("i"))
        case .histogram: ("显示或隐藏直方图", KeyBinding("h"))
        case .pick: ("保留", KeyBinding("p"))
        case .reject: ("淘汰", KeyBinding("x"))
        case .clear: ("清除标记", KeyBinding("u"))
        case .export: ("导出原片", KeyBinding("e", .command))
        case .raw: ("显示或隐藏 RAW", KeyBinding("r", [.command, .shift]))
        case .filmstrip: ("显示或隐藏缩略图栏", KeyBinding("t", [.command, .option]))
        case .zero: ("清除星级", KeyBinding("0"))
        case .one: ("评为 1 星", KeyBinding("1"))
        case .two: ("评为 2 星", KeyBinding("2"))
        case .three: ("评为 3 星", KeyBinding("3"))
        case .four: ("评为 4 星", KeyBinding("4"))
        case .five: ("评为 5 星", KeyBinding("5"))
        }
    }
}

struct KeyBinding: Hashable, Codable {
    static let allowed = Array("abcdefghijklmnopqrstuvwxyz0123456789[]").map(String.init)
    var key: String
    private var flags: Int
    var modifiers: EventModifiers {
        get { EventModifiers(rawValue: flags) }
        set { flags = newValue.rawValue }
    }
    init(_ key: String, _ modifiers: EventModifiers = []) {
        self.key = key
        flags = modifiers.rawValue
    }
    var title: String {
        var value = ""
        if modifiers.contains(.control) { value += "⌃" }
        if modifiers.contains(.option) { value += "⌥" }
        if modifiers.contains(.shift) { value += "⇧" }
        if modifiers.contains(.command) { value += "⌘" }
        return value + key.uppercased()
    }
    var available: Bool {
        guard Self.allowed.contains(key), modifiers.isSubset(of: [.command, .shift, .control, .option]) else { return false }
        let reserved = ["⌘0","⌘1","⌘A","⇧⌘A","⌘O","⇧⌘O","⌘R","⌘Z","⇧⌘Z","⌘W","⌘Q","⌘H","⌥⌘H",
                        "⌘M","⌘C","⌘X","⌘V","⌘F","⌃⌘F","⌘N","⌘S","⌘P","⌘T","⌘G","⌘B","⌘I","⌘U"]
        return !reserved.contains(title)
    }
}

@MainActor final class ShortcutStore: ObservableObject {
    static let shared = ShortcutStore(defaults: LibraryStore.shared.defaults)
    private let defaults: UserDefaults
    private static let storage = "photo.shortcuts.v1"
    @Published private var values: [String: KeyBinding] = [:]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storage),
           let saved = try? JSONDecoder().decode([String: KeyBinding].self, from: data) {
            // Keep new commands usable if an older configuration already used their keys.
            var used = Set<KeyBinding>()
            for command in PhotoCommand.allCases {
                let binding = saved[command.id] ?? command.definition.1
                if binding.available && used.insert(binding).inserted { values[command.id] = binding }
            }
            for command in PhotoCommand.allCases where values[command.id] == nil {
                let fallback = ([command.definition.1] + KeyBinding.allowed.map { KeyBinding($0, [.control, .option]) })
                    .first { !used.contains($0) }!
                values[command.id] = fallback
                used.insert(fallback)
            }
        }
    }
    subscript(_ command: PhotoCommand) -> KeyBinding { values[command.id] ?? command.definition.1 }
    func shortcut(_ command: PhotoCommand) -> KeyboardShortcut {
        let value = self[command]
        return KeyboardShortcut(KeyEquivalent(Character(value.key)), modifiers: value.modifiers)
    }
    func conflict(_ value: KeyBinding, for command: PhotoCommand) -> String? {
        guard value.available else { return "此按键由系统或固定操作使用，请换一个。" }
        if let existing = PhotoCommand.allCases.first(where: { $0 != command && self[$0] == value }) {
            return "已用于「\(existing.definition.0)」，请换一个按键。"
        }
        return nil
    }
    @discardableResult
    func assign(_ value: KeyBinding, to command: PhotoCommand) -> Bool {
        guard conflict(value, for: command) == nil else { return false }
        values[command.id] = value
        defaults.set(try? JSONEncoder().encode(values), forKey: Self.storage)
        return true
    }
    func reset() {
        values = [:]
        defaults.removeObject(forKey: Self.storage)
    }
}
