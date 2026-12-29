import SwiftUI
import PhotoStudioCore
import UniformTypeIdentifiers

// Deliberately distinct from URL drops, which open a folder or file in the window.
struct ComparisonDrag: Codable, Transferable {
    let session: UUID
    let id: URL
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "app.photostudio.comparison-photo", conformingTo: .data))
            .visibility(.ownProcess)
    }
}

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
    private var side: ComparisonSide? {
        guard let reference = browser.reference else { return nil }
        if reference.asset.id == asset.id { return browser.activeSide.opposite }
        return browser.selection == asset.id ? browser.activeSide : nil
    }

    private func choose() {
        browser.selectThumbnail(asset.id, modifiers: NSApp?.currentEvent?.modifierFlags ?? NSEvent.modifierFlags)
    }

    var body: some View {
        let cell = ThumbnailCell(asset: asset, selected: browser.batch.ids.contains(asset.id),
                      mark: browser.library.review(for: asset), width: width,
                      advice: browser.report?.photos[asset.id], side: side, comparing: browser.reference != nil,
                      current: browser.batch.ids.count > 1 && browser.selection == asset.id,
                      onOpen: onOpen.map { close in
                          {
                              if browser.reference != nil { choose() }
                              else { browser.select(asset.id) }
                              close()
                          }
                      }, action: choose)
        if browser.reference != nil && onOpen == nil {
            cell.draggable(ComparisonDrag(session: browser.comparisonID, id: asset.id))
        } else {
            cell
        }
    }
}

private struct ThumbnailCell: View {
    let asset: PhotoAsset
    let selected: Bool
    let mark: PhotoReview
    var width: CGFloat = 100
    let advice: PhotoAdvice?
    let side: ComparisonSide?
    let comparing: Bool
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

    private var thumbnailLabel: some View {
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
                if let side {
                    Text(side.badge).font(.system(size: 10, weight: .bold, design: .rounded))
                        .frame(width: 18, height: 18).foregroundStyle(.white)
                        .background(selected ? Color.blue : .black.opacity(0.68), in: Circle()).padding(4)
                } else if current {
                    Image(systemName: "checkmark.circle.fill")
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

    private var hint: String {
        let action = comparing ? "\n⌥ 点选换左图 · ⇧ 点选换右图" : "\n⌘ 点选 · ⇧ 连选"
        let detail = onOpen != nil ? "\n双击打开照片，返回预览" : comparing ? "\n拖到左图或右图即可替换" : ""
        return asset.name + action + detail
    }

    var body: some View {
        let flag = mark.flag == .pick ? "保留" : mark.flag == .reject ? "淘汰" : "未标记"
        let description = (side.map { $0.title + "，" } ?? "") + asset.name + "，" + (asset.isRaw ? "RAW" : asset.format)
        Button(action: action) { thumbnailLabel }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture(count: 2).onEnded { onOpen?() })
            .help(hint)
            .accessibilityLabel(description)
            .accessibilityValue("\(mark.stars) 星，\(flag)")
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
