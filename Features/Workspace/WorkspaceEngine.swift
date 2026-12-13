import Combine
import Foundation

/// Indexes workspaces: scanning, live updates, and the in-memory file index.
///
/// Knows the store and the filesystem. Knows nothing about screens. Tells the app when the visible
/// index changed so derived state (contexts, archive) can refresh.
final class WorkspaceEngine: ObservableObject {
    @Published private(set) var workspaces: [Workspace] = []
    @Published private(set) var activeWorkspaceID: String?
    @Published private(set) var index: FileIndex = .empty
    @Published private(set) var errors: [String: String] = [:]
    /// Ticks several times a second. Observed on its own so file tables are not redrawn for it.
    let activity = Activity()

    var onVisibleIndexChanged: (@MainActor () async -> Void)?
    var onWarning: (@MainActor (String) -> Void)?

    private let scanner: any FolderScanning
    private let store: AssetStore

    private struct Runtime {
        /// Security-scoped URL, held for access only. Scanning uses the workspace's canonical path.
        var url: URL
        var hasAccess = false
        var watcher: FileWatcher?
        var progress: ScanProgress?
        var pending: [FileChange] = []
        var pendingEventID: UInt64 = 0
        var isProcessing = false
    }

    private var runtimes: [String: Runtime] = [:]
    private var pendingIndexChanges: [FileNode] = []
    private var isBuildingIndex = false
    /// Bumped by every full reload, so an older reload cannot overwrite a newer index.
    private var indexLoad = 0
    private static let legacyRootBookmarkKey = "rootBookmark"

    init(scanner: FolderScanning, store: AssetStore) {
        self.scanner = scanner
        self.store = store
    }

    deinit {
        for runtime in runtimes.values {
            runtime.watcher?.stop()
            runtime.progress?.cancel()
            if runtime.hasAccess { runtime.url.stopAccessingSecurityScopedResource() }
        }
    }

    var activeWorkspace: Workspace? {
        workspaces.first { $0.id == activeWorkspaceID }
    }

    @MainActor
    func setActive(_ id: String?) async {
        guard id != activeWorkspaceID else { return }
        activeWorkspaceID = id
        await loadIndex()
    }

    /// Loads saved workspaces, adopting the single root folder kept by older versions.
    @MainActor
    func loadStored() async throws {
        workspaces = try await store.workspaces()
        if workspaces.isEmpty { try await adoptLegacyRoot() }
    }

    @MainActor
    func activateAll() {
        for workspace in workspaces {
            Task { await activate(workspace) }
        }
    }

    /// Adds a folder and finishes its first scan. Does not change which workspace is visible.
    @MainActor
    func add(_ url: URL) async -> Workspace? {
        var bookmark: Data?
        do {
            bookmark = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        } catch {
            onWarning?("bookmarkFailed|\(error.localizedDescription)")
        }
        let added: Workspace
        do {
            added = try await store.addWorkspace(path: Self.canonicalPath(url), name: url.lastPathComponent, bookmark: bookmark)
        } catch {
            onWarning?(String(describing: error))
            return nil
        }
        workspaces.append(added)
        runtimes[added.id] = Runtime(url: url, hasAccess: url.startAccessingSecurityScopedResource())
        await fullScan(added.id)
        return workspaces.first { $0.id == added.id } ?? added
    }

    @MainActor
    func rename(_ id: String, to name: String) async {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let i = workspaces.firstIndex(where: { $0.id == id }) else { return }
        do {
            try await store.renameWorkspace(id: id, name: name)
            workspaces[i].name = name
        } catch {
            onWarning?(String(describing: error))
        }
    }

    /// Stops watching and forgets the workspace. Files on disk are never touched.
    @MainActor
    func remove(_ id: String) async {
        if let runtime = runtimes.removeValue(forKey: id) {
            runtime.watcher?.stop()
            runtime.progress?.cancel()
            if runtime.hasAccess { runtime.url.stopAccessingSecurityScopedResource() }
        }
        do {
            try await store.removeWorkspace(id: id)
        } catch {
            onWarning?(String(describing: error))
            return
        }
        workspaces.removeAll { $0.id == id }
        activity.scanStatus[id] = nil
        errors[id] = nil
        if activeWorkspaceID == id {
            activeWorkspaceID = nil
            index = .empty
        }
    }

    @MainActor
    func rescan(_ id: String) async {
        await fullScan(id)
    }

    @MainActor
    func cancelScan(_ id: String) {
        runtimes[id]?.progress?.cancel()
    }

    // MARK: - Indexing

    @MainActor
    private func activate(_ workspace: Workspace) async {
        var url = workspace.url
        if let bookmark = workspace.bookmark {
            do {
                var isStale = false
                url = try URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale)
                if isStale {
                    let fresh = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
                    try await store.setWorkspaceBookmark(id: workspace.id, bookmark: fresh)
                }
            } catch {
                errors[workspace.id] = "accessLost|\(error.localizedDescription)"
                return
            }
        }
        runtimes[workspace.id] = Runtime(url: url, hasAccess: url.startAccessingSecurityScopedResource())

        let device = FileWatcher.deviceUUID(for: workspace.path)
        if let eventID = workspace.eventID, workspace.itemCount != nil, device != nil, device == workspace.deviceUUID {
            startWatcher(workspace.id, since: eventID)
        } else {
            await fullScan(workspace.id)
        }
    }

    @MainActor
    private func fullScan(_ id: String) async {
        guard var runtime = runtimes[id], runtime.progress == nil,
              let workspace = workspaces.first(where: { $0.id == id }) else { return }
        let url = workspace.url
        let scanner = self.scanner
        guard scanner.isAvailable(url) else {
            errors[id] = "unreachable"
            return
        }
        errors[id] = nil

        // Changes made while scanning are replayed from here afterwards, so nothing slips through.
        let startEventID = FileWatcher.currentEventID
        runtime.watcher?.stop()
        runtime.watcher = nil
        let progress = ScanProgress()
        runtime.progress = progress
        runtime.pending = []
        runtimes[id] = runtime

        let started = Date()
        let expected = workspace.itemCount
        activity.scanStatus[id] = ScanStatus.estimate(itemCount: 0, elapsed: 0, expected: expected, foldersDone: 0, foldersQueued: 1)
        let poller = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled else { return }
                let snapshot = progress.snapshot
                self.activity.scanStatus[id] = ScanStatus.estimate(
                    itemCount: snapshot.itemCount, elapsed: Date().timeIntervalSince(started), expected: expected,
                    foldersDone: snapshot.foldersDone, foldersQueued: snapshot.foldersQueued
                )
            }
        }
        defer {
            poller.cancel()
            activity.scanStatus[id] = nil
            runtimes[id]?.progress = nil
        }

        do {
            let scoped = runtime.url
            let items = try await Task.detached(priority: .userInitiated) {
                let held = scoped.startAccessingSecurityScopedResource()
                let heldStored = url.startAccessingSecurityScopedResource()
                defer {
                    if held { scoped.stopAccessingSecurityScopedResource() }
                    if heldStored { url.stopAccessingSecurityScopedResource() }
                }
                let listed = try scanner.scan(root: url, progress: progress)
                let scopedRoot = scoped.standardizedFileURL.path
                guard listed.count <= 1, scopedRoot != url.path else { return listed }
                let alternate = try scanner.scan(root: scoped, progress: progress)
                guard alternate.count > listed.count else { return listed }
                return Self.rehome(alternate, from: scopedRoot, to: url.path)
            }.value
            let changed = try await store.reconcile(.subtree(workspace.path), items: items)
            let seconds = Date().timeIntervalSince(started)
            let device = FileWatcher.deviceUUID(for: workspace.path)
            try await store.recordFullScan(id: id, eventID: startEventID, deviceUUID: device, itemCount: items.count, seconds: seconds)
            if let i = workspaces.firstIndex(where: { $0.id == id }) {
                workspaces[i].eventID = startEventID
                workspaces[i].deviceUUID = device
                workspaces[i].itemCount = items.count
                workspaces[i].scanSeconds = seconds
            }
            if id == activeWorkspaceID {
                // A full scan replaces the index. Merging would mix this workspace into whichever was showing.
                await loadIndex()
            } else if !changed.isEmpty {
                await onVisibleIndexChanged?()
            }
        } catch is CancellationError {
            // The previous index stays as it was.
        } catch {
            errors[id] = "scanFailed|\(error)"
        }
        guard runtimes[id] != nil else { return }
        startWatcher(id, since: startEventID)
    }

    @MainActor
    private func startWatcher(_ id: String, since eventID: UInt64) {
        guard let workspace = workspaces.first(where: { $0.id == id }) else { return }
        runtimes[id]?.watcher?.stop()
        runtimes[id]?.watcher = FileWatcher(paths: [workspace.path], since: eventID) { [weak self] changes, lastID in
            Task { @MainActor in self?.enqueue(id, changes, lastID) }
        }
        if runtimes[id]?.watcher == nil {
            errors[id] = "watchUnavailable"
        }
    }

    @MainActor
    private func enqueue(_ id: String, _ changes: [FileChange], _ lastID: UInt64) {
        guard runtimes[id] != nil else { return }
        runtimes[id]!.pending += changes
        runtimes[id]!.pendingEventID = max(runtimes[id]!.pendingEventID, lastID)
        guard !runtimes[id]!.isProcessing, runtimes[id]!.progress == nil else { return }
        Task { await processPending(id) }
    }

    /// Each changed folder is listed again, or its subtree when the journal says so, and only that scope is reconciled.
    @MainActor
    private func processPending(_ id: String) async {
        guard let workspace = workspaces.first(where: { $0.id == id }), var runtime = runtimes[id],
              !runtime.isProcessing else { return }
        runtime.isProcessing = true
        runtimes[id] = runtime
        activity.syncing.insert(id)
        defer {
            runtimes[id]?.isProcessing = false
            activity.syncing.remove(id)
        }

        let root = workspace.url
        let scanner = self.scanner
        while let current = runtimes[id], current.progress == nil, !current.pending.isEmpty || current.pendingEventID > 0 {
            let batch = FileChange.normalize(current.pending).filter { Workspace.overlaps($0.path, workspace.path) }
            let eventID = current.pendingEventID
            runtimes[id]?.pending = []
            runtimes[id]?.pendingEventID = 0

            if batch.contains(where: { $0.recursive && workspace.path.hasPrefix($0.path) }) || !scanner.isAvailable(root) {
                Task { await fullScan(id) }
                return
            }

            do {
                var changed: [FileNode] = []
                for change in batch where change.path.hasPrefix(workspace.path) {
                    let folder = URL(fileURLWithPath: change.path, isDirectory: true)
                    let recursive = change.recursive
                    let items = try await Task.detached(priority: .utility) {
                        recursive ? try scanner.scan(folder, root: root, progress: nil) : try scanner.scanFolder(folder, root: root)
                    }.value
                    let scope: ScanScope = recursive ? .subtree(change.path) : .folder(change.path)
                    changed += try await store.reconcile(scope, items: items)
                }
                if eventID > 0 {
                    try await store.recordEventID(id: id, eventID: eventID)
                    if let i = workspaces.firstIndex(where: { $0.id == id }) { workspaces[i].eventID = eventID }
                }
                await apply(changed, to: id)
            } catch {
                errors[id] = "changesFailed|\(error)"
            }
        }
    }

    @MainActor
    private func loadIndex() async {
        guard let workspace = activeWorkspace else {
            index = .empty
            return
        }
        pendingIndexChanges = []
        indexLoad += 1
        let load = indexLoad
        do {
            let nodes = try await store.assets(under: workspace.url)
            let built = await Task.detached(priority: .userInitiated) {
                FileIndex(nodes: Dictionary(nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), rootPath: workspace.path)
            }.value
            guard load == indexLoad, activeWorkspaceID == workspace.id else { return }
            index = built
        } catch {
            errors[workspace.id] = "indexFailed|\(error)"
        }
    }

    @MainActor
    private func apply(_ changed: [FileNode], to id: String) async {
        guard id == activeWorkspaceID, !changed.isEmpty else {
            if !changed.isEmpty { await onVisibleIndexChanged?() }
            return
        }
        pendingIndexChanges += changed
        guard !isBuildingIndex else { return }
        isBuildingIndex = true
        defer { isBuildingIndex = false }
        while !pendingIndexChanges.isEmpty, id == activeWorkspaceID {
            let batch = pendingIndexChanges
            pendingIndexChanges = []
            let base = index
            let rootPath = activeWorkspace?.path
            let load = indexLoad
            let next = await Task.detached(priority: .userInitiated) { base.applying(batch, rootPath: rootPath) }.value
            guard load == indexLoad, id == activeWorkspaceID else { return }
            index = next
        }
        await onVisibleIndexChanged?()
    }

    @MainActor
    private func adoptLegacyRoot() async throws {
        guard let bookmark = try await store.data(forKey: Self.legacyRootBookmarkKey) else { return }
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale) else {
            return
        }
        let fresh = (try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)) ?? bookmark
        let workspace = try await store.addWorkspace(path: Self.canonicalPath(url), name: url.lastPathComponent, bookmark: fresh)
        try await store.setData(nil, forKey: Self.legacyRootBookmarkKey)
        workspaces = [workspace]
    }

    /// The security-scoped folder and the stored path can differ for iCloud and Drive. Children keep the stored root.
    private static func rehome(_ items: [ScannedItem], from source: String, to stored: String) -> [ScannedItem] {
        items.map { item in
            let path = Self.rehome(item.path, from: source, to: stored)
            return ScannedItem(
                url: URL(fileURLWithPath: path, isDirectory: item.kind != .file),
                kind: item.kind, name: item.name, path: path,
                parentPath: item.parentPath.map { Self.rehome($0, from: source, to: stored) },
                fileID: item.fileID, modifiedAt: item.modifiedAt, sizeBytes: item.sizeBytes, createdAt: item.createdAt
            )
        }
    }

    private static func rehome(_ path: String, from source: String, to stored: String) -> String {
        if path == source { return stored }
        let prefix = source.hasSuffix("/") ? source : source + "/"
        guard path.hasPrefix(prefix) else { return path }
        let base = stored.hasSuffix("/") ? String(stored.dropLast()) : stored
        return base + "/" + path.dropFirst(prefix.count)
    }

    /// Symlinks resolved, because FSEvents reports real paths.
    static func canonicalPath(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }
}

/// Indexing activity, observed only by the small views that display it.
final class Activity: ObservableObject {
    @Published var scanStatus: [String: ScanStatus] = [:]
    @Published var syncing: Set<String> = []
}
