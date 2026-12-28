import AppKit
import Observation
import PhotoStudioCore

enum ZoomCommand: Equatable {
    case fit, actual, zoomIn, zoomOut
}
struct ZoomRequest: Equatable {
    let id = UUID()
    let command: ZoomCommand
}
struct BrowserAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

@MainActor @Observable
final class BrowserStore {
    let library: LibraryStore
    let tree = FolderTreeStore()
    private(set) var folderID: UUID?
    private(set) var directory: URL?
    var galleryExpanded = false
    var immersive = false
    var showHistogram = false
    var canReview: Bool { selectedAsset != nil && deletePlan == nil && !isDeleting }
    var review: PhotoReview { selectedAsset.map { library.review(for: $0) } ?? PhotoReview() }

    func rate(_ stars: Int) {
        guard canReview, let asset = selectedAsset, (0...5).contains(stars) else { return }
        var mark = review
        mark.stars = stars
        library.setReview(mark, for: asset)
    }
    func flag(_ flag: PhotoReview.Flag) {
        guard canReview, let asset = selectedAsset else { return }
        var mark = review
        mark.flag = flag
        library.setReview(mark, for: asset)
    }
    func toggleImmersive() {
        guard canReview || immersive, deletePlan == nil else { return }
        galleryExpanded = false
        immersive.toggle()
        canvasFocusRequest = UUID()
    }
    private(set) var snapshot = FolderSnapshot(assets: [])
    private(set) var visible: [PhotoAsset] = [] {
        didSet {
            var index = [URL: Int](minimumCapacity: visible.count)
            for (i, asset) in visible.enumerated() { index[asset.id] = i }
            positions = index
        }
    }
    private var positions: [URL: Int] = [:]
    private(set) var rawPreview: CGImage?
    private(set) var lastTrash: [TrashEntry] = []
    var canUndoTrash: Bool { !lastTrash.isEmpty && !isDeleting && !isScanning && deletePlan == nil }
    private(set) var selection: URL?
    private(set) var photo: DecodedPhoto?
    private(set) var isScanning = false
    private(set) var isLoading = false
    private(set) var isDeleting = false
    private(set) var loadError: String?
    private(set) var scanError: String?
    var alert: BrowserAlert?
    var deletePlan: DeletePlan?
    var zoomRequest = ZoomRequest(command: .fit)
    var canvasFocusRequest = UUID()
    var zoomPercent: Double = 100
    var isFit = true
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var imageTask: Task<Void, Never>?
    @ObservationIgnored private var prefetchTask: Task<DecodedPhoto, Error>?
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var prefetchKey: String?
    @ObservationIgnored private var direction = 1
    @ObservationIgnored private var lastSelectionTime: TimeInterval = 0
    @ObservationIgnored private var scanToken = DecodeCancellation()
    @ObservationIgnored private var decodeToken = DecodeCancellation()
    @ObservationIgnored private var prefetchToken = DecodeCancellation()
    @ObservationIgnored private var scanRevision = UUID()
    @ObservationIgnored private var decodeRevision = UUID()
    var folder: FolderEntry? { library.folder(folderID) }
    var location: FolderLocation? { folderID.flatMap { id in directory.map { FolderLocation(rootID: id, url: $0) } } }
    var directoryName: String? { directory?.lastPathComponent }
    var selectedAsset: PhotoAsset? { selectedIndex.map { visible[$0] } }
    var selectedIndex: Int? { selection.flatMap { positions[$0] } }
    var rawCount: Int { snapshot.assets.filter(\.isRaw).count }
    var canPrevious: Bool { (selectedIndex ?? 0) > 0 && !isDeleting }
    var canNext: Bool { selectedIndex.map { $0 < visible.count - 1 } == true && !isDeleting }
    var includeRaw: Bool { directory.map { library.settings(for: $0).includeRaw } ?? false }

    init(library: LibraryStore? = nil) { self.library = library ?? .shared }
    func start() {
        if let id = library.lastFolderID, let root = library.folder(id) {
            let saved = library.lastDirectoryPath.map { URL(fileURLWithPath: $0, isDirectory: true).standardizedFileURL }
            let directory = saved.flatMap { $0.pathComponents.starts(with: root.url.standardizedFileURL.pathComponents) ? $0 : nil } ?? root.url
            chooseDirectory(FolderLocation(rootID: id, url: directory))
        }
        else if let first = library.folders.first { chooseFolder(first.id) }
    }
    func chooseFolder(_ id: UUID?) {
        chooseDirectory(library.folder(id).map { FolderLocation(rootID: $0.id, url: $0.url) })
    }
    func chooseDirectory(_ location: FolderLocation?) {
        guard !isDeleting, deletePlan == nil, self.location != location || scanError != nil else { return }
        folderID = location?.rootID; directory = location?.url
        library.lastFolderID = folderID; library.lastDirectoryPath = directory?.path
        snapshot = FolderSnapshot(assets: []); visible = []; select(nil)
        refresh()
    }
    func addFolders() {
        guard !isDeleting, deletePlan == nil else { return }
        let panel = NSOpenPanel()
        panel.title = "添加照片文件夹"; panel.prompt = "添加文件夹"
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { openURLs(panel.urls) }
    }
    func openImage() {
        guard !isDeleting, deletePlan == nil else { return }
        let panel = NSOpenPanel()
        panel.title = "打开照片"; panel.prompt = "打开"
        panel.canChooseDirectories = false; panel.canChooseFiles = true
        // File-type recognition happens in the scanner, including newer RAW extensions unknown to older macOS.
        if panel.runModal() == .OK { openURLs(panel.urls) }
    }
    func openURLs(_ urls: [URL]) {
        guard !isDeleting, deletePlan == nil else { return }
        var target: (FolderEntry, URL, URL?)?
        for url in urls where url.isFileURL {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
                alert = BrowserAlert(title: "找不到文件", message: url.path); continue
            }
            if isDirectory.boolValue {
                let entry = library.add(url)
                if target == nil { target = (entry, entry.url, nil) }
            } else if PhotoFormats.isSupported(url) {
                let parent = url.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
                let entry = library.root(containing: parent) ?? library.add(parent)
                if PhotoFormats.isRaw(url) { library.setIncludeRaw(true, for: parent) }
                expandAncestors(of: parent, root: entry)
                if target == nil { target = (entry, parent, parent.appendingPathComponent(url.lastPathComponent)) }
            } else { alert = BrowserAlert(title: "暂不支持此文件", message: "请选择照片或相机 RAW 文件。\n\(url.lastPathComponent)") }
        }
        guard let target else { return }
        folderID = target.0.id; directory = target.1
        library.lastFolderID = folderID; library.lastDirectoryPath = directory?.path
        snapshot = FolderSnapshot(assets: []); visible = []; select(nil)
        refresh(preferred: target.2)
    }
    private func expandAncestors(of directory: URL, root: FolderEntry) {
        var ancestor = directory.deletingLastPathComponent()
        while ancestor.pathComponents.starts(with: root.url.standardizedFileURL.pathComponents) {
            library.setExpanded(true, for: ancestor); tree.load(ancestor)
            if ancestor.path == root.path { break }
            ancestor.deleteLastPathComponent()
        }
    }
    func refresh(preferred: URL? = nil) {
        guard !isDeleting, deletePlan == nil else { return }
        scanTask?.cancel(); scanToken.cancel(); scanToken = DecodeCancellation()
        let revision = UUID(); scanRevision = revision
        guard let directory else { isScanning = false; scanError = nil; return }
        isScanning = true; scanError = nil
        let token = scanToken
        scanTask = Task { [weak self] in
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try FolderScanner.scan(directory, cancelled: { token.isCancelled })
                }.value
                guard let self, !token.isCancelled, self.scanRevision == revision else { return }
                let previousKey = self.selectedAsset?.cacheKey
                self.snapshot = result
                self.tree.update(directory, children: result.subdirectories)
                self.visible = result.visible(includeRaw: self.includeRaw)
                self.isScanning = false
                let index = (preferred ?? self.selection).flatMap { self.positions[$0] } ?? 0
                let next = self.visible.isEmpty ? nil : self.visible[index]
                self.select(next?.id, force: self.photo == nil || next?.cacheKey != previousKey)
            } catch is CancellationError {} catch {
                guard let self, self.scanRevision == revision else { return }
                self.isScanning = false
                self.scanError = "无法读取这个文件夹。它可能已移动、磁盘未连接，或没有访问权限。\n\(error.localizedDescription)"
                self.snapshot = FolderSnapshot(assets: []); self.visible = []; self.select(nil)
            }
        }
    }
    func setIncludeRaw(_ value: Bool) {
        guard let directory, !isDeleting, deletePlan == nil else { return }
        let oldVisible = visible
        let previous = selectedAsset
        library.setIncludeRaw(value, for: directory)
        visible = snapshot.visible(includeRaw: value)
        if let selection, positions[selection] != nil {
            if let photo { prefetchNeighbor(after: photo) }
            return
        }
        if let previous, previous.isRaw,
           let paired = visible.first(where: { $0.stem == previous.stem && !$0.isRaw }) {
            select(paired.id)
        } else {
            let removed = Set(oldVisible.lazy.filter(\.isRaw).map(\.id))
            select(PhotoSelection.afterRemoving(removed, from: oldVisible, selected: selection) ?? visible.first?.id)
        }
    }
    func relocateFolder() {
        guard let folderID else { return }
        let panel = NSOpenPanel()
        panel.title = "重新选择照片文件夹"; panel.canChooseDirectories = true; panel.canChooseFiles = false
        if panel.runModal() == .OK, let url = panel.url {
            library.replace(folderID, with: url)
            directory = url.standardizedFileURL; library.lastDirectoryPath = directory?.path
            library.setExpanded(true, for: url); refresh()
        }
    }
    func removeFolder(_ id: UUID) {
        guard !isDeleting, deletePlan == nil else { return }
        library.remove(id)
        if folderID == id { chooseFolder(library.folders.first?.id) }
    }
    func select(_ url: URL?, force: Bool = false) {
        guard !isDeleting, deletePlan == nil, url != selection || force else { return }
        let asset = url.flatMap { positions[$0] }.map { visible[$0] }
        if let old = selectedIndex, let next = url.flatMap({ positions[$0] }), old != next {
            direction = next < old ? -1 : 1
        } else if selection == nil { direction = 1 }

        imageTask?.cancel()
        previewTask?.cancel()
        decodeToken.cancel()
        let promoted = asset?.cacheKey == prefetchKey ? prefetchTask : nil
        if promoted == nil { cancelPrefetch() }
        decodeToken = promoted == nil ? DecodeCancellation() : prefetchToken
        if promoted != nil { prefetchToken = DecodeCancellation() }
        prefetchTask = nil
        prefetchKey = nil
        let revision = UUID()
        decodeRevision = revision
        selection = url
        photo = nil
        rawPreview = nil
        loadError = nil
        isLoading = false
        requestZoom(.fit)
        guard let asset else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let rapid = now - lastSelectionTime < 0.16
        lastSelectionTime = now
        if let cached = ImagePipeline.shared.cachedPhoto(asset) {
            display(cached, for: asset)
            return
        }
        isLoading = true
        if asset.isRaw { rawPreview = ImagePipeline.shared.cachedThumbnail(asset) }
        if asset.isRaw && rawPreview == nil {
            previewTask = Task { [weak self] in
                let image = await ImagePipeline.shared.thumbnail(asset, forPreview: true)
                guard let self, self.decodeRevision == revision, self.isLoading, !Task.isCancelled else { return }
                self.rawPreview = image
            }
        }
        let token = decodeToken
        imageTask = Task { [weak self] in
            do {
                let result: DecodedPhoto
                if let promoted {
                    result = try await promoted.value
                } else {
                    if asset.isRaw && rapid { try await Task.sleep(for: .milliseconds(90)) }
                    result = try await ImagePipeline.shared.load(asset, cancellation: token)
                }
                guard let self, !token.isCancelled, self.decodeRevision == revision else { return }
                self.display(result, for: asset)
            } catch is CancellationError {} catch {
                guard let self, !token.isCancelled, self.decodeRevision == revision else { return }
                self.previewTask?.cancel()
                self.rawPreview = nil
                self.isLoading = false
                self.loadError = error.localizedDescription
                CompatibilityStore.shared.recordFailure(asset)
            }
        }
    }
    private func cancelPrefetch() {
        prefetchToken.cancel()
        prefetchTask?.cancel()
        prefetchTask = nil
        prefetchKey = nil
    }
    private func display(_ result: DecodedPhoto, for asset: PhotoAsset) {
        previewTask?.cancel()
        rawPreview = nil
        photo = result
        isLoading = false
        CompatibilityStore.shared.record(asset, photo: result)
        prefetchNeighbor(after: result)
    }
    private func prefetchNeighbor(after result: DecodedPhoto) {
        cancelPrefetch()
        prefetchToken = DecodeCancellation()
        guard result.byteCost < ImagePipeline.shared.cacheBudget / 2,
              let index = selectedIndex, visible.indices.contains(index + direction) else { return }
        let next = visible[index + direction], token = prefetchToken
        guard ImagePipeline.shared.cachedPhoto(next) == nil else { return }
        prefetchKey = next.cacheKey
        prefetchTask = Task {
            try await ImagePipeline.shared.load(next, cancellation: token, prefetch: true)
        }
    }
    func move(_ offset: Int) {
        guard !isDeleting, deletePlan == nil, let index = selectedIndex else { return }
        let target = index + offset
        guard visible.indices.contains(target) else { return }
        select(visible[target].id)
    }
    func requestZoom(_ command: ZoomCommand) {
        guard deletePlan == nil else { return }
        zoomRequest = ZoomRequest(command: command)
    }
    func askDelete() {
        guard !isDeleting, deletePlan == nil, let asset = selectedAsset else { return }
        scanTask?.cancel(); scanToken.cancel(); scanRevision = UUID(); isScanning = false
        deletePlan = DeletePlan(primary: asset, allAssets: snapshot.assets)
    }
    func performDelete(_ plan: DeletePlan, includeRaw: Bool) {
        guard !isDeleting, deletePlan?.id == plan.id else { return }
        if !plan.companions.isEmpty { library.deleteCompanionRaw = includeRaw }
        isDeleting = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { TrashService.execute(plan, includeRaw: includeRaw) }.value
            if !result.trashed.isEmpty { lastTrash = result.entries }
            let oldVisible = visible
            let next = PhotoSelection.afterRemoving(result.trashed, from: oldVisible, selected: selection)
            ImagePipeline.shared.invalidate(snapshot.assets.filter { result.trashed.contains($0.id) })
            snapshot = FolderSnapshot(assets: snapshot.assets.filter { !result.trashed.contains($0.id) }, warnings: snapshot.warnings, subdirectories: snapshot.subdirectories)
            visible = snapshot.visible(includeRaw: self.includeRaw)
            isDeleting = false; deletePlan = nil
            select(next, force: result.trashed.contains(selection ?? URL(fileURLWithPath: "/")))
            if result.trashed.count > result.entries.count {
                alert = BrowserAlert(title: "无法在此窗口撤销部分操作", message: "系统未返回全部移入位置，请从访达的废纸篓找回。")
            }
            if !result.failures.isEmpty {
                try? await Task.sleep(for: .milliseconds(200))
                alert = BrowserAlert(title: "部分文件未能移到废纸篓", message: result.failures.map { "\($0.name)：\($0.reason)" }.joined(separator: "\n\n"))
            }
        }
    }
    func undoTrash() {
        guard canUndoTrash, let first = lastTrash.first else { return }
        let entries = lastTrash
        isDeleting = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { TrashService.restore(entries) }.value
            lastTrash = result.pending
            isDeleting = false
            if directory?.path == first.original.deletingLastPathComponent().path {
                refresh(preferred: result.pending.contains(where: { $0.original == first.original }) ? selection : first.original)
            }
            if !result.failures.isEmpty {
                alert = BrowserAlert(title: "部分文件未能还原", message: result.failures.map { "\($0.name)：\($0.reason)" }.joined(separator: "\n"))
            }
        }
    }
}
