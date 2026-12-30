import AppKit
import Observation
import PhotoStudioCore

enum ZoomCommand: Equatable {
    case fit, actual, zoomIn, zoomOut, inspect(CGPoint)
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
    let progress = ReviewProgress()
    private var folderList: [PhotoAsset] = []
    private var expandedStacks: Set<String> = []
    var grouping: Bool { includeRaw && library.groupRaw && filter.format == .all }

    func stackCount(_ asset: PhotoAsset) -> Int { grouping ? snapshot.stack(for: asset).count : 0 }
    func isExpanded(_ asset: PhotoAsset) -> Bool { expandedStacks.contains(asset.basePath) }

    func toggleStack(_ asset: PhotoAsset) {
        guard stackCount(asset) > 0, !busy, deletePlan == nil else { return }
        if expandedStacks.remove(asset.basePath) == nil { expandedStacks.insert(asset.basePath) }
        refreshGrouping()
    }

    func refreshGrouping(preferred: URL? = nil, force: Bool = false) {
        if !includeRaw || !library.groupRaw { expandedStacks.removeAll() }
        if let preferred, let asset = snapshot.assets.first(where: { $0.id == preferred }),
           stackCount(asset) > 0 { expandedStacks.insert(asset.basePath) }
        folderList = includeRaw && library.groupRaw ? snapshot.grouped(expanded: expandedStacks) : snapshot.visible(includeRaw: includeRaw)
        progress.rebuild(folderList, library: library)
        let focus = preferred ?? selection
        let cover = focus.flatMap { id -> URL? in
            guard grouping, !folderList.contains(where: { $0.id == id }) else { return id }
            let path = id.deletingPathExtension().path
            return folderList.first { $0.basePath == path }?.id
        }
        rebuildVisible(preferred: cover, force: force)
    }

    func showProgress(_ mark: PhotoFilter.Mark) {
        var next = PhotoFilter()
        next.mark = mark
        applyFilter(next)
    }
    private(set) var folderID: UUID?
    private(set) var directory: URL?
    var galleryExpanded = false
    var immersive = false
    var showHistogram = false
    var showExposure = false
    private(set) var focusStatus: String?
    @ObservationIgnored private var focusJob: Task<Void, Never>?
    var canInspect: Bool { photo != nil && canReview && !galleryExpanded }

    func inspectFocus() {
        guard canInspect, let item = activePreview, let image = item.photo?.image else { return }
        focusJob?.cancel()
        focusStatus = "正在查找眼睛与人脸…"
        focusJob = Task { [weak self, weak item] in
            var failed = false
            if item?.targets == nil {
                let detection = Task.detached(priority: .userInitiated) { try FocusTarget.detect(in: image) }
                do {
                    let targets = try await withTaskCancellationHandler { try await detection.value }
                        onCancel: { detection.cancel() }
                    if !Task.isCancelled { item?.targets = targets }
                } catch { failed = true }
            }
            guard let self, let item, !Task.isCancelled, self.activePreview === item, self.canInspect else {
                if !Task.isCancelled { self?.focusStatus = nil }
                return
            }
            if let targets = item.targets, !targets.isEmpty {
                let index = item.nextTarget % targets.count
                let target = targets[index]
                item.nextTarget = (index + 1) % targets.count
                self.requestZoom(.inspect(target.point))
                self.focusStatus = (target.eye ? "眼睛" : "人脸") + " \(index + 1)/\(targets.count) · 100%"
            } else {
                self.requestZoom(.inspect(CGPoint(x: 0.5, y: 0.5)))
                self.focusStatus = (failed ? "检测失败" : "未发现人脸") + " · 中心 100%"
            }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            self.focusStatus = nil
        }
    }

    private func cancelFocus() {
        focusJob?.cancel()
        focusJob = nil
        focusStatus = nil
    }
    var canReview: Bool { selectedAsset != nil && deletePlan == nil && !busy }
    var review: PhotoReview { selectedAsset.map { library.review(for: $0) } ?? PhotoReview() }

    var showInfo = false
    private(set) var filter = PhotoFilter()
    private(set) var batch = BatchSelection()
    // File commands always target the active preview. Other panes keep their decode and lock state.
    private(set) var activePreview: PreviewItem?
    private var otherPanes: [ComparisonSide: PreviewItem] = [:]
    var reference: PreviewItem? { otherPanes[activeSide.opposite] }
    var isQuad: Bool { otherPanes.count == 3 }
    var comparisonSyncEnabled: Bool {
        reference != nil && (isQuad ? library.syncQuadView : library.syncPairView)
    }
    var rowLeft: ComparisonSide { activeSide.isLower ? .lowerLeft : .left }
    var rowRight: ComparisonSide { rowLeft.opposite }
    func side(of id: URL) -> ComparisonSide? {
        guard !otherPanes.isEmpty else { return nil }
        if selection == id { return activeSide }
        return otherPanes.first { $0.value.asset.id == id }?.key
    }
    private(set) var activeSide = ComparisonSide.right
    private(set) var comparisonID = UUID()
    var selection: URL? { activePreview?.asset.id }
    var photo: DecodedPhoto? { activePreview?.photo }
    private(set) var report: AnalysisReport?
    private(set) var analysisProgress: Int?
    private(set) var analysisTotal = 0
    @ObservationIgnored private var analysisTask: Task<Void, Never>?
    @ObservationIgnored private var analysisID = UUID()
    private(set) var transfer: PhotoTransfer?
    var exportSource: ExportSource?
    var busy: Bool { isDeleting || transfer != nil || exportSource != nil }
    var canExport: Bool { !busy && !isScanning && deletePlan == nil && !snapshot.assets.isEmpty }
    func showExport() {
        guard canExport, let directory else { return }
        exportSource = ExportSource(folder: directory, selected: selectedPhotos, visible: visible,
                                    all: snapshot.assets, includeRaw: includeRaw)
    }

    var selectedPhotos: [PhotoAsset] {
        if batch.ids.count <= 1 { return selectedAsset.map { [$0] } ?? [] }
        return visible.filter { batch.ids.contains($0.id) }
    }
    func selectThumbnail(_ id: URL, modifiers flags: NSEvent.ModifierFlags = []) {
        guard canReview, let index = positions[id] else { return }
        if reference != nil {
            let target: ComparisonSide? = flags.contains(.option) ? rowLeft : flags.contains(.shift) ? rowRight : nil
            chooseComparisonPhoto(id, on: target)
            return
        }
        let next = batch.click(index, in: visible, focus: selection,
                               extend: flags.contains(.shift), toggle: flags.contains(.command))
        select(next, preservingBatch: true)
    }
    func selectAll() {
        guard canReview, reference == nil, !immersive else { return }
        batch.selectAll(visible)
    }
    func clearBatch() { batch.reset(selection) }
    // Keep the current photo in a filtered list until the configured action or manual navigation.
    private var heldReviews: Set<URL> = []
    private func releaseHeldReviews(except next: URL?) {
        guard !heldReviews.isEmpty else { return }
        let leaving = heldReviews.filter { id in
            id != next && !otherPanes.values.contains { $0.asset.id == id }
        }
        guard !leaving.isEmpty else { return }
        heldReviews.subtract(leaving)
        visible.removeAll { leaving.contains($0.id) }
        batch.remove(leaving, focus: next)
    }

    private func editReviews(_ edit: (inout PhotoReview) -> Void) {
        guard canReview, let original = selection else { return }
        let automatic = library.autoAdvance && batch.ids.count <= 1 && !galleryExpanded
        let timing = library.advanceTiming
        var shouldAdvance = false
        let targets = snapshot.reviewTargets(for: selectedPhotos, syncToRaw: library.syncReviewsToRaw,
                                             syncFromRaw: library.syncReviewsFromRaw)
        let showRaw = includeRaw
        var excluded = Set<URL>()
        var newlyVisible = false
        for asset in targets {
            // Apply just the edited field to each file's own review.
            var mark = library.review(for: asset)
            let previous = mark
            edit(&mark)
            let isAutomaticTarget = automatic && asset.id == original
            if isAutomaticTarget {
                shouldAdvance = timing.shouldAdvance(from: previous, to: mark)
            }
            library.setReview(mark, for: asset)
            guard filter.usesReviews, !asset.isRaw || showRaw else { continue }
            let matches = filter.matches(asset, review: mark, advice: report?.photos[asset.id])
            heldReviews.remove(asset.id)
            if positions[asset.id] != nil {
                if !matches {
                    let partial = (mark.stars > 0) != (mark.flag != .none)
                    if isAutomaticTarget && !shouldAdvance &&
                        (timing == .rating || timing == .flag || (timing == .both && partial)) {
                        heldReviews.insert(asset.id)
                    } else {
                        excluded.insert(asset.id)
                    }
                }
            } else if matches {
                newlyVisible = true
            }
        }
        // Only skip actual sync targets, never other files with identical ratings or names.
        let nextReview = shouldAdvance ? neighbor(1, skipping: Set(targets.map(\.id))) : nil
        // A previously filtered-out companion may now qualify. Restore the scan order in that case.
        if newlyVisible {
            rebuildVisible(preferred: nextReview, keepHeld: true)
        } else if !excluded.isEmpty {
            let next = nextReview ?? PhotoSelection.afterRemoving(excluded, from: visible, selected: selection)
            visible.removeAll { excluded.contains($0.id) }
            resolveSelection(next)
        } else if let nextReview {
            select(nextReview)
        }
    }
    func rate(_ stars: Int) {
        guard (0...5).contains(stars) else { return }
        editReviews { $0.stars = stars }
    }
    func flag(_ flag: PhotoReview.Flag) { editReviews { $0.flag = flag } }

    func applyFilter(_ value: PhotoFilter) {
        guard !busy, deletePlan == nil else { return }
        filter = value
        if value.format == .raw, !includeRaw, let directory {
            library.setIncludeRaw(true, for: directory)
            resetAnalysis()
            refreshGrouping()
            return
        }
        rebuildVisible()
    }
    private func rebuildVisible(preferred: URL? = nil, force: Bool = false, keepHeld: Bool = false) {
        if !keepHeld { heldReviews.removeAll() }
        let old = visible
        let oldIndex = selectedIndex
        let assets = filter.format == .all ? folderList : snapshot.visible(includeRaw: includeRaw)
        let held = heldReviews
        visible = filter == PhotoFilter() ? assets : assets.filter {
            held.contains($0.id) || filter.matches($0, review: library.review(for: $0), advice: report?.photos[$0.id])
        }
        let desired = preferred ?? selection
        var next = desired.flatMap { positions[$0] == nil ? nil : $0 }
        if next == nil, let oldIndex {
            next = old[oldIndex...].first { positions[$0.id] != nil }?.id ?? visible.last?.id
        }
        resolveSelection(next ?? visible.first?.id, force: force)
    }
    private func resolveSelection(_ candidate: URL?, force: Bool = false) {
        var next = candidate
        if !otherPanes.isEmpty {
            let occupied = Set(otherPanes.values.map { $0.asset.id })
            if visible.count <= occupied.count || occupied.contains(where: { positions[$0] == nil }) {
                endComparison()
                if let candidate, positions[candidate] == nil { next = visible.first?.id }
            } else if let candidate, occupied.contains(candidate) {
                next = visible.first { !occupied.contains($0.id) }?.id
            }
        }
        let unchanged = selection == next && !force
        select(next, force: force)
        if unchanged, let photo { prefetchNeighbor(after: photo) }
    }

    var canCompare: Bool {
        canReview && (reference != nil || (visible.count > 1 && photo != nil && (batch.ids.count <= 2 || batch.ids.count == 4)))
    }
    func toggleComparison() {
        guard canCompare, let activePreview else { return }
        if reference != nil { endComparison(); requestZoom(.fit); return }
        if batch.ids.count == 4 { toggleQuad(); return }
        guard let other = batch.ids.first(where: { $0 != selection }) ?? neighbor(1) ?? neighbor(-1) else { return }
        galleryExpanded = false
        comparisonID = UUID()
        activeSide = .right
        otherPanes = [.left: activePreview]
        select(other)
    }

    var canQuad: Bool { canReview && (isQuad || (visible.count >= 4 && batch.ids.count <= 4)) }

    func toggleQuad() {
        guard canQuad, let activePreview, let index = selectedIndex else { return }
        if isQuad { endComparison(); requestZoom(.fit); return }
        cancelPrefetch()
        galleryExpanded = false
        comparisonID = UUID()
        let sides = ComparisonSide.allCases
        // Preserve a comparison already in progress, including any locked image.
        if otherPanes.isEmpty {
            let start = min(index, visible.count - 4)
            var files = batch.ids.count > 1 ? selectedPhotos : [activePreview.asset]
            for asset in visible[start...] {
                if files.count == 4 { break }
                if !files.contains(asset) { files.append(asset) }
            }
            files.sort { (positions[$0.id] ?? 0) < (positions[$1.id] ?? 0) }
            for (side, asset) in zip(sides, files) {
                if asset.id == selection { activeSide = side }
                else { otherPanes[side] = loadPane(asset) }
            }
        } else {
            let taken = Set(otherPanes.values.map { $0.asset.id } + [activePreview.asset.id])
            let candidates = visible[min(index, visible.count - 4)...].lazy.filter { !taken.contains($0.id) }
            for (side, asset) in zip([ComparisonSide.lowerLeft, .lowerRight], candidates) {
                otherPanes[side] = loadPane(asset)
            }
        }
        clearBatch()
        requestZoom(.fit)
        canvasFocusRequest = UUID()
    }

    private func loadPane(_ asset: PhotoAsset) -> PreviewItem {
        let item = PreviewItem(asset: asset, token: DecodeCancellation())
        item.load(promoted: nil, rapid: false) { _ in }
        return item
    }

    private func endComparison() {
        otherPanes.removeAll()
        releaseHeldReviews(except: selection)
        activeSide = .right
        activePreview?.isLocked = false
    }

    func item(on side: ComparisonSide) -> PreviewItem? {
        side == activeSide ? activePreview : otherPanes[side]
    }

    func activate(_ side: ComparisonSide) {
        guard canReview, let next = otherPanes.removeValue(forKey: side) else { return }
        otherPanes[activeSide] = activePreview
        cancelFocus()
        activePreview = next
        activeSide = side
        clearBatch()
        canvasFocusRequest = UUID()
        cancelPrefetch()
        if let photo { prefetchNeighbor(after: photo) }
    }

    func nextPane() {
        let sides = isQuad ? ComparisonSide.allCases : [.left, .right]
        guard let index = sides.firstIndex(of: activeSide) else { return }
        activate(sides[(index + 1) % sides.count])
    }

    func swapComparison() {
        guard canSwap else { return }
        let previous = activeSide
        activeSide = previous.opposite
        let swapped = otherPanes.removeValue(forKey: activeSide)
        otherPanes[previous] = swapped
        canvasFocusRequest = UUID()
    }

    func dropComparisonPhoto(_ id: URL, session: UUID, on side: ComparisonSide) -> Bool {
        guard comparisonID == session, !galleryExpanded else { return false }
        return chooseComparisonPhoto(id, on: side)
    }

    // A plain click on an existing photo focuses it. Explicitly sending it across swaps the pair.
    @discardableResult
    func chooseComparisonPhoto(_ id: URL, on target: ComparisonSide? = nil) -> Bool {
        guard canReview, reference != nil, positions[id] != nil else { return false }
        let existing = side(of: id)
        let destination = target ?? existing ?? activeSide
        guard let displaced = item(on: destination) else { return false }
        if existing == destination {
            activate(destination)
            return true
        }
        guard !displaced.isLocked else { return false }
        if let existing {
            guard item(on: existing)?.isLocked == false else { return false }
            activate(existing)
            otherPanes.removeValue(forKey: destination)
            otherPanes[existing] = displaced
            activeSide = destination
            canvasFocusRequest = UUID()
        } else {
            activate(destination)
            select(id)
        }
        return true
    }

    var canSwap: Bool {
        canReview && reference != nil && activePreview?.isLocked == false && reference?.isLocked == false
    }

    private func neighbor(_ offset: Int, skipping: Set<URL> = []) -> URL? {
        guard activePreview?.isLocked != true, offset != 0, let index = selectedIndex else { return nil }
        var target = index + offset
        while visible.indices.contains(target) {
            let id = visible[target].id
            if !skipping.contains(id), !otherPanes.values.contains(where: { $0.asset.id == id }) { return id }
            target += offset
        }
        return nil
    }

    func analyze() {
        guard !busy, !isScanning, deletePlan == nil, analysisProgress == nil else { return }
        let assets = snapshot.visible(includeRaw: includeRaw)
        guard !assets.isEmpty else { return }
        analysisProgress = 0
        analysisTotal = assets.count
        let id = UUID()
        analysisID = id
        analysisTask = Task { [weak self] in
            let job = Task.detached(priority: .utility) { [weak self] in
                try await PhotoAnalysis.analyze(assets, thumbnail: { await ImagePipeline.shared.thumbnail($0) },
                                                progress: { [weak self] done in await self?.updateProgress(id, done) })
            }
            let result = try? await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
            guard let self, self.analysisID == id else { return }
            self.analysisProgress = nil
            self.analysisTask = nil
            if let result {
                self.report = result
                if self.filter.group != nil || self.filter.suggestion != .all {
                    self.filter.group = nil
                    self.rebuildVisible()
                }
            }
        }
    }
    private func updateProgress(_ id: UUID, _ done: Int) {
        if id == analysisID { analysisProgress = done }
    }
    func cancelAnalysis() {
        analysisID = UUID()
        analysisTask?.cancel()
        analysisTask = nil
        analysisProgress = nil
    }
    private func resetAnalysis() {
        cancelAnalysis()
        report = nil
        filter.group = nil
        filter.suggestion = .all
    }
    func clearAnalysis() {
        guard !busy, deletePlan == nil else { return }
        resetAnalysis()
        rebuildVisible()
    }
    private func resetFolder() {
        heldReviews.removeAll()
        filter = PhotoFilter()
        endComparison()
        resetAnalysis()
        snapshot = FolderSnapshot(assets: [])
        folderList = []
        expandedStacks.removeAll()
        progress.rebuild([], library: library)
        visible = []
        select(nil)
    }

    func transferSelection(_ mode: PhotoTransfer) {
        guard canReview, !isScanning else { return }
        let assets = selectedPhotos
        let panel = NSOpenPanel()
        panel.title = "将选中的 \(assets.count) 张照片\(mode.rawValue)到…"
        panel.message = "仅处理选中的原文件，跳过已有同名文件。" + (mode == .move ? "移动后原目录将不再保留这些文件，此操作无法通过 ⌘Z 撤销。" : "")
        panel.prompt = "\(mode.rawValue) \(assets.count) 张"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destination = panel.url, assets == selectedPhotos else { return }
        transfer = mode
        if mode == .move { cancelAnalysis() }
        Task {
            let result = await Task.detached(priority: .userInitiated) { mode.execute(assets, to: destination) }.value
            transfer = nil
            if mode == .move && !result.completed.isEmpty {
                for asset in result.completed {
                    let moved = PhotoAsset(url: destination.appendingPathComponent(asset.name),
                                           byteSize: asset.byteSize, modifiedAt: asset.modifiedAt)
                    library.setReview(library.review(for: asset), for: moved)
                }
                ImagePipeline.shared.invalidate(result.completed)
                refresh()
            }
            if !result.failures.isEmpty {
                alert = BrowserAlert(title: "已\(mode.rawValue) \(result.completed.count) 张，跳过 \(result.failures.count) 张",
                                     message: result.failures.prefix(8).map { "\($0.name)：\($0.reason)" }.joined(separator: "\n"))
            }
        }
    }
    func toggleImmersive() {
        guard canReview || immersive, deletePlan == nil else { return }
        clearBatch()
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
    private(set) var lastTrash: [TrashEntry] = []
    var canUndoTrash: Bool { !lastTrash.isEmpty && !busy && !isScanning && deletePlan == nil }
    private(set) var isScanning = false
    private(set) var isDeleting = false
    private(set) var scanError: String?
    var alert: BrowserAlert?
    var deletePlan: DeletePlan?
    var zoomRequest = ZoomRequest(command: .fit)
    var canvasFocusRequest = UUID()
    var zoomPercent = 100
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var prefetchTask: Task<DecodedPhoto, Error>?
    @ObservationIgnored private var prefetchKey: String?
    @ObservationIgnored private var direction = 1
    @ObservationIgnored private var lastSelectionTime: TimeInterval = 0
    @ObservationIgnored private var scanToken = DecodeCancellation()
    @ObservationIgnored private var prefetchToken = DecodeCancellation()
    @ObservationIgnored private var scanRevision = UUID()
    var folder: FolderEntry? { library.folder(folderID) }
    var location: FolderLocation? { folderID.flatMap { id in directory.map { FolderLocation(rootID: id, url: $0) } } }
    var directoryName: String? { directory?.lastPathComponent }
    var selectedAsset: PhotoAsset? { selectedIndex.map { visible[$0] } }
    var selectedIndex: Int? { selection.flatMap { positions[$0] } }
    var rawCount: Int { snapshot.assets.filter(\.isRaw).count }
    var canPrevious: Bool { neighbor(-1) != nil && !busy }
    var canNext: Bool { neighbor(1) != nil && !busy }
    var includeRaw: Bool { directory.map { library.settings(for: $0).includeRaw } ?? false }

    init(library: LibraryStore? = nil) {
        self.library = library ?? .shared
        self.library.observe(progress)
    }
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
        guard !busy, deletePlan == nil, self.location != location || scanError != nil else { return }
        folderID = location?.rootID; directory = location?.url
        library.lastFolderID = folderID; library.lastDirectoryPath = directory?.path
        resetFolder()
        refresh()
    }
    func addFolders() {
        guard !busy, deletePlan == nil else { return }
        let panel = NSOpenPanel()
        panel.title = "添加照片文件夹"; panel.prompt = "添加文件夹"
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { openURLs(panel.urls) }
    }
    func openImage() {
        guard !busy, deletePlan == nil else { return }
        let panel = NSOpenPanel()
        panel.title = "打开照片"; panel.prompt = "打开"
        panel.canChooseDirectories = false; panel.canChooseFiles = true
        // File-type recognition happens in the scanner, including newer RAW extensions unknown to older macOS.
        if panel.runModal() == .OK { openURLs(panel.urls) }
    }
    func openURLs(_ urls: [URL]) {
        guard !busy, deletePlan == nil else { return }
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
        resetFolder()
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
        guard !busy, deletePlan == nil else { return }
        scanTask?.cancel(); scanToken.cancel(); scanToken = DecodeCancellation()
        let revision = UUID(); scanRevision = revision
        guard let directory else { isScanning = false; scanError = nil; return }
        cancelAnalysis()
        isScanning = true; scanError = nil
        let token = scanToken
        scanTask = Task { [weak self] in
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try FolderScanner.scan(directory, cancelled: { token.isCancelled })
                }.value
                guard let self, !token.isCancelled, self.scanRevision == revision else { return }
                let previous = self.selectedAsset
                if result.assets != self.snapshot.assets {
                    self.resetAnalysis()
                    self.endComparison()
                }
                self.snapshot = result
                self.tree.update(directory, children: result.subdirectories)
                self.isScanning = false
                let changed = previous.map { !result.assets.contains($0) } ?? false
                self.refreshGrouping(preferred: preferred, force: self.photo == nil || changed)
            } catch is CancellationError {} catch {
                guard let self, self.scanRevision == revision else { return }
                self.isScanning = false
                self.scanError = "无法读取这个文件夹。它可能已移动、磁盘未连接，或没有访问权限。\n\(error.localizedDescription)"
                self.resetFolder()
            }
        }
    }
    func setIncludeRaw(_ value: Bool) {
        guard let directory, !busy, deletePlan == nil else { return }
        let previous = selectedAsset
        library.setIncludeRaw(value, for: directory)
        if !value && filter.format == .raw { filter.format = .all }
        resetAnalysis()
        let paired = previous.flatMap { asset in
            !value && asset.isRaw ? snapshot.assets.first { !$0.isRaw && $0.stem == asset.stem } : nil
        }
        refreshGrouping(preferred: paired?.id)
    }
    func relocateFolder() {
        guard let folderID, !busy, deletePlan == nil else { return }
        let panel = NSOpenPanel()
        panel.title = "重新选择照片文件夹"; panel.canChooseDirectories = true; panel.canChooseFiles = false
        if panel.runModal() == .OK, let url = panel.url {
            resetFolder()
            library.replace(folderID, with: url)
            directory = url.standardizedFileURL; library.lastDirectoryPath = directory?.path
            library.setExpanded(true, for: url); refresh()
        }
    }
    func removeFolder(_ id: UUID) {
        guard !busy, deletePlan == nil else { return }
        library.remove(id)
        if folderID == id { chooseFolder(library.folders.first?.id) }
    }
    func select(_ url: URL?, force: Bool = false, preservingBatch: Bool = false) {
        guard !busy, deletePlan == nil else { return }
        releaseHeldReviews(except: url)
        if !preservingBatch { batch.reset(url) }
        guard url != selection || force else { return }
        let asset = url.flatMap { positions[$0] }.map { visible[$0] }
        if let old = selectedIndex, let next = url.flatMap({ positions[$0] }), old != next {
            direction = next < old ? -1 : 1
        } else if selection == nil { direction = 1 }

        let promoted = asset?.cacheKey == prefetchKey ? prefetchTask : nil
        if promoted == nil { cancelPrefetch() }
        let token = promoted == nil ? DecodeCancellation() : prefetchToken
        if promoted != nil { prefetchToken = DecodeCancellation() }
        prefetchTask = nil
        prefetchKey = nil
        requestZoom(.fit)
        guard let asset else { activePreview = nil; return }
        let now = ProcessInfo.processInfo.systemUptime
        let rapid = now - lastSelectionTime < 0.16
        lastSelectionTime = now
        let item = PreviewItem(asset: asset, token: token)
        if url == selection { item.isLocked = activePreview?.isLocked ?? false }
        activePreview = item
        item.load(promoted: promoted, rapid: rapid) { [weak self] item in
            guard let self, item === self.activePreview, let photo = item.photo else { return }
            self.prefetchNeighbor(after: photo)
        }
    }
    private func cancelPrefetch() {
        prefetchToken.cancel()
        prefetchTask?.cancel()
        prefetchTask = nil
        prefetchKey = nil
    }
    private func prefetchNeighbor(after result: DecodedPhoto) {
        cancelPrefetch()
        prefetchToken = DecodeCancellation()
        guard !isQuad, reference?.photo != nil || reference == nil, result.byteCost < ImagePipeline.shared.cacheBudget / 2,
              result.byteCost * 2 + (reference?.photo?.byteCost ?? 0) <= ImagePipeline.shared.cacheBudget,
              let index = selectedIndex, visible.indices.contains(index + direction) else { return }
        let next = visible[index + direction], token = prefetchToken
        guard next.id != reference?.asset.id, ImagePipeline.shared.cachedPhoto(next) == nil else { return }
        prefetchKey = next.cacheKey
        prefetchTask = Task {
            try await ImagePipeline.shared.load(next, cancellation: token, prefetch: true)
        }
    }
    func move(_ offset: Int) {
        guard !busy, deletePlan == nil, let target = neighbor(offset) else { return }
        select(target)
    }
    func requestZoom(_ command: ZoomCommand) {
        guard deletePlan == nil else { return }
        switch command {
        case .inspect: break
        default:
            cancelFocus()
            activePreview?.nextTarget = 0
        }
        zoomRequest = ZoomRequest(command: command)
    }
    func askDelete() {
        guard !busy, deletePlan == nil, let asset = selectedAsset else { return }
        scanTask?.cancel(); scanToken.cancel(); scanRevision = UUID(); isScanning = false
        if batch.ids.count > 1 {
            deletePlan = DeletePlan(primary: asset, additional: selectedPhotos.filter { $0.id != asset.id })
        } else {
            deletePlan = DeletePlan(primary: asset, allAssets: snapshot.assets)
        }
    }
    func performDelete(_ plan: DeletePlan, includeRaw: Bool) {
        guard !busy, deletePlan?.id == plan.id else { return }
        if !plan.companions.isEmpty { library.deleteCompanionRaw = includeRaw }
        cancelAnalysis()
        isDeleting = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { TrashService.execute(plan, includeRaw: includeRaw) }.value
            if !result.trashed.isEmpty {
                lastTrash = result.entries
                report = report?.removing(result.trashed)
            }
            let oldVisible = visible
            let next = PhotoSelection.afterRemoving(result.trashed, from: oldVisible, selected: selection)
            ImagePipeline.shared.invalidate(snapshot.assets.filter { result.trashed.contains($0.id) })
            snapshot = FolderSnapshot(assets: snapshot.assets.filter { !result.trashed.contains($0.id) }, warnings: snapshot.warnings, subdirectories: snapshot.subdirectories)
            isDeleting = false; deletePlan = nil
            refreshGrouping(preferred: next)
            if result.trashed.count > result.entries.count {
                alert = BrowserAlert(title: "无法在此窗口撤销部分操作", message: "系统未返回全部移入位置，请从访达的废纸篓找回。")
            }
            if !result.failures.isEmpty {
                try? await Task.sleep(for: .milliseconds(200))
                alert = BrowserAlert(title: "部分文件未能移到废纸篓", message: result.failures.prefix(10).map { "\($0.name)：\($0.reason)" }.joined(separator: "\n\n"))
            }
        }
    }
    func undoTrash() {
        guard canUndoTrash, let first = lastTrash.first else { return }
        let entries = lastTrash
        cancelAnalysis()
        isDeleting = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { TrashService.restore(entries) }.value
            lastTrash = result.pending
            isDeleting = false
            if directory?.path == first.original.deletingLastPathComponent().path {
                refresh(preferred: result.pending.contains(where: { $0.original == first.original }) ? selection : first.original)
            }
            if !result.failures.isEmpty {
                alert = BrowserAlert(title: "部分文件未能还原", message: result.failures.prefix(10).map { "\($0.name)：\($0.reason)" }.joined(separator: "\n"))
            }
        }
    }
}
