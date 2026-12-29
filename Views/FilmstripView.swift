import SwiftUI
import PhotoStudioCore

struct FilmstripView: View {
    let browser: BrowserStore
    @AppStorage("thumbnailSize") private var size = 100.0
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) {
                    ForEach(browser.visible) { asset in
                        ThumbnailItem(asset: asset, browser: browser, width: size)
                            .id(asset.id)
                    }
                }
                .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 8)
            }
            .scrollIndicators(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .horizontal)
            .onChange(of: browser.selection) { _, value in if let value { proxy.scrollTo(value, anchor: .center) } }
            .onAppear { if let selection = browser.selection { proxy.scrollTo(selection, anchor: .center) } }
        }
        .frame(height: Self.height(size))
        .disabled(browser.isDeleting)
    }
    static func height(_ size: Double) -> Double {
        ceil(size * 0.745) + 41
    }
}

struct ThumbnailItem: View {
    let asset: PhotoAsset
    let browser: BrowserStore
    let width: CGFloat
    var onOpen: (() -> Void)? = nil
    var body: some View {
        ThumbnailCell(asset: asset, selected: browser.batch.ids.contains(asset.id),
                      mark: browser.library.review(for: asset), width: width,
                      advice: browser.report?.photos[asset.id], pinned: browser.reference?.asset.id == asset.id,
                      current: browser.batch.ids.count > 1 && browser.selection == asset.id,
                      onOpen: onOpen) { browser.selectThumbnail(asset.id) }
    }
}

private struct ThumbnailCell: View {
    let asset: PhotoAsset
    let selected: Bool
    let mark: PhotoReview
    var width: CGFloat = 100
    let advice: PhotoAdvice?
    let pinned: Bool
    let current: Bool
    var onOpen: (() -> Void)? = nil
    let action: () -> Void
    @State private var thumbnail: CGImage?
    @State private var finished = false
    @ViewBuilder private var adviceBadge: some View {
        if let advice, advice.group != nil || advice.recommended || advice.soft {
            HStack(spacing: 2) {
                if advice.recommended { Image(systemName: "sparkles").foregroundStyle(.mint) }
                if advice.soft { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                if let group = advice.group { Text("#\(group)") }
            }
            .font(.system(size: 10, weight: .medium)).padding(3).foregroundStyle(.white)
            .background(.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 4)).padding(4)
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .underPageBackgroundColor))
                    if let thumbnail {
                        Image(decorative: thumbnail, scale: 1)
                            .resizable().scaledToFit().padding(3)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    } else {
                        Image(systemName: finished ? "photo" : "ellipsis")
                            .foregroundStyle(.tertiary).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(width: width - 6, height: (width - 6) * 0.745)
                .overlay(alignment: .topLeading) { ReviewBadge(mark: mark) }
                .overlay(alignment: .topTrailing) {
                    if pinned || current {
                        Image(systemName: pinned ? "pin.fill" : "checkmark.circle.fill")
                            .font(.caption).padding(4).foregroundStyle(.white).background(Color.accentColor, in: Circle()).padding(4)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    adviceBadge
                }
                .overlay(alignment: .bottomTrailing) {
                    Text(asset.isRaw ? "RAW" : asset.format)
                        .font(.system(size: width > 120 ? 10 : 8, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 4).padding(.vertical, 2)
                        .foregroundStyle(.white).background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 3))
                        .padding(5)
                }
                .padding(3)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? Color.accentColor : .clear, lineWidth: 2))
                Text(asset.name).font(.system(size: width > 120 ? 12 : 10)).foregroundStyle(selected ? .primary : .secondary)
                    .lineLimit(1).truncationMode(.middle).frame(width: width)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture(count: 2).onEnded { onOpen?() })
        .help("\(asset.name)\n⌘ 点选 · ⇧ 连选" + (onOpen == nil ? "" : "\n双击打开照片，返回预览"))
        .accessibilityLabel("\(asset.name)，\(asset.isRaw ? "RAW" : asset.format)")
        .accessibilityValue("\(mark.stars) 星，\(mark.flag == .pick ? "保留" : mark.flag == .reject ? "淘汰" : "未标记")")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction(named: "打开预览") { onOpen?() ?? action() }
        .task(id: asset.cacheKey) {
            thumbnail = nil; finished = false
            let result = await ImagePipeline.shared.thumbnail(asset)
            guard !Task.isCancelled else { return }
            thumbnail = result; finished = true
        }
    }
}
