import SwiftUI
import PhotoStudioCore

enum CanvasBackground: String, CaseIterable {
    case system = "跟随系统", black = "纯黑", dark = "深灰", gray = "中性灰", white = "白色"
    var color: Color {
        switch self {
        case .system: .clear
        case .black: .black
        case .dark: Color(white: 0.12)
        case .gray: Color(white: 0.5)
        case .white: .white
        }
    }
}

struct ReviewControls: View {
    @ObservedObject private var keys = ShortcutStore.shared
    let browser: BrowserStore

    var body: some View {
        let mark = browser.review
        HStack(spacing: 3) {
            ForEach(1...5, id: \.self) { star in
                Button { browser.rate(browser.batch.ids.count <= 1 && mark.stars == star ? 0 : star) } label: {
                    Image(systemName: star <= mark.stars ? "star.fill" : "star")
                        .foregroundStyle(star <= mark.stars ? Color.orange : .secondary)
                        .frame(width: 22, height: 32)
                        .contentShape(Rectangle())
                }
                .help(browser.batch.ids.count > 1 ? "批量评星" : "评为 \(star) 星，再点一次清除").accessibilityLabel("\(star) 星")
            }
            Divider().frame(height: 14).padding(.horizontal, 6)
            Button { browser.flag(browser.batch.ids.count <= 1 && mark.flag == .pick ? .none : .pick) } label: {
                Image(systemName: mark.flag == .pick ? "checkmark.circle.fill" : "checkmark.circle")
                    .foregroundStyle(mark.flag == .pick ? Color.green : .secondary)
                    .frame(width: 28, height: 32)
                    .contentShape(Rectangle())
            }.help("保留 (\(keys[.pick].title))").accessibilityLabel("保留")
            Button { browser.flag(browser.batch.ids.count <= 1 && mark.flag == .reject ? .none : .reject) } label: {
                Image(systemName: mark.flag == .reject ? "xmark.circle.fill" : "xmark.circle")
                    .foregroundStyle(mark.flag == .reject ? Color.red : .secondary)
                    .frame(width: 28, height: 32)
                    .contentShape(Rectangle())
            }.help("标记淘汰 (\(keys[.reject].title))，不会删除文件").accessibilityLabel("淘汰")
        }
        .font(.system(size: 16, weight: .medium))
        .buttonStyle(.plain)
    }
}

struct ReviewBadge: View {
    let mark: PhotoReview
    var body: some View {
        if mark != PhotoReview() {
            HStack(spacing: 3) {
                if mark.flag != .none {
                    Image(systemName: mark.flag == .pick ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(mark.flag == .pick ? .green : .red)
                }
                if mark.stars > 0 {
                    Text("\(mark.stars)")
                    Image(systemName: "star.fill").foregroundStyle(.yellow)
                }
            }
            .font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 5).padding(.vertical, 3)
            .background(.black.opacity(0.72), in: Capsule())
            .padding(5)
        }
    }
}

struct ThumbnailSizeSlider: View {
    @AppStorage("thumbnailSize") private var size = 100.0
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "photo").font(.system(size: 10))
            Slider(value: $size, in: 76...160).frame(width: 100)
                .accessibilityLabel("缩略图大小")
            Image(systemName: "photo").font(.system(size: 15))
        }.foregroundStyle(.secondary).help("调整胶片条和总览的缩略图大小")
    }
}
