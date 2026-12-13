import Foundation

protocol FolderScanning: Sendable {
    /// `folder` and everything below it; `root` is the workspace it belongs to. Reports into `progress`
    /// and throws `CancellationError` once it is cancelled.
    func scan(_ folder: URL, root: URL, progress: ScanProgress?) throws -> [ScannedItem]
    /// `folder` itself and its direct children. Used for incremental updates.
    func scanFolder(_ folder: URL, root: URL) throws -> [ScannedItem]
    /// False when the folder cannot be reached, e.g. an unmounted drive. Nothing is marked missing then.
    func isAvailable(_ root: URL) -> Bool
}

extension FolderScanning {
    func scan(root: URL, progress: ScanProgress? = nil) throws -> [ScannedItem] {
        try scan(root, root: root, progress: progress)
    }

    func isAvailable(_ root: URL) -> Bool {
        FileManager.default.fileExists(atPath: root.path)
    }
}

/// Shared between a running scan and whoever displays it. Polled rather than pushed, so a fast scan
/// never floods the main thread.
final class ScanProgress: @unchecked Sendable {
    struct Snapshot: Sendable {
        let itemCount: Int
        let foldersDone: Int
        let foldersQueued: Int
    }

    private let lock = NSLock()
    private var itemCount = 0
    private var foldersDone = 0
    private var foldersQueued = 0
    private var cancelled = false

    var snapshot: Snapshot {
        lock.withLock { Snapshot(itemCount: itemCount, foldersDone: foldersDone, foldersQueued: foldersQueued) }
    }

    var isCancelled: Bool { lock.withLock { cancelled } }

    func cancel() { lock.withLock { cancelled = true } }

    fileprivate func record(items: Int, foldersQueued queued: Int, foldersDone done: Int) {
        lock.withLock {
            itemCount += items
            foldersQueued += queued - done
            foldersDone += done
        }
    }
}

struct DefaultFolderScanner: FolderScanning {
    private static let keys: [URLResourceKey] = [
        .isDirectoryKey,
        .isRegularFileKey,
        .isPackageKey,
        .contentModificationDateKey,
        .creationDateKey,
        .fileSizeKey,
        .fileIdentifierKey,
        .volumeUUIDStringKey,
        .isUbiquitousItemKey,
        .isAliasFileKey
    ]
    private static let keySet = Set(keys)

    func scan(_ folder: URL, root: URL, progress: ScanProgress?) throws -> [ScannedItem] {
        let rootPath = root.path
        guard let rootItem = Self.item(for: folder, rootPath: rootPath, isRoot: folder.path == rootPath) else { return [] }
        guard rootItem.kind == .folder else { return [rootItem] }

        // Work-stealing over folders: each worker lists one folder at a time and queues its subfolders,
        // so one huge subtree is shared between cores instead of pinning a single one.
        let queue = FolderQueue(root: folder)
        let workers = max(1, min(ProcessInfo.processInfo.activeProcessorCount, 8))
        var buckets = [[ScannedItem]](repeating: [], count: workers)
        let bucketLock = NSLock()
        progress?.record(items: 1, foldersQueued: 1, foldersDone: 0)

        DispatchQueue.concurrentPerform(iterations: workers) { worker in
            var local: [ScannedItem] = []
            while let folder = queue.next() {
                if progress?.isCancelled == true {
                    queue.finish(folder, subfolders: [])
                    continue
                }
                let (items, subfolders) = Self.list(folder, rootPath: rootPath)
                local.append(contentsOf: items)
                queue.finish(folder, subfolders: subfolders)
                progress?.record(items: items.count, foldersQueued: subfolders.count, foldersDone: 1)
            }
            bucketLock.withLock { buckets[worker] = local }
        }

        if progress?.isCancelled == true { throw CancellationError() }
        var results = [rootItem]
        results.reserveCapacity(buckets.reduce(1) { $0 + $1.count })
        for bucket in buckets { results.append(contentsOf: bucket) }
        return results
    }

    func scanFolder(_ folder: URL, root: URL) throws -> [ScannedItem] {
        let rootPath = root.path
        guard let item = Self.item(for: folder, rootPath: rootPath, isRoot: folder.path == rootPath) else {
            return []
        }
        guard item.kind == .folder else { return [item] }
        return [item] + Self.list(folder, rootPath: rootPath).items
    }

    /// Direct children of `folder` and the subfolders to descend into. Unreadable folders yield nothing.
    private static func list(_ folder: URL, rootPath: String) -> (items: [ScannedItem], subfolders: [URL]) {
        let urls = directory(folder)

        var items: [ScannedItem] = []
        var subfolders: [URL] = []
        items.reserveCapacity(urls.count)
        for url in urls {
            guard let item = item(for: url, rootPath: rootPath, isRoot: false) else { continue }
            items.append(item)
            if item.kind == .folder { subfolders.append(url) }
        }
        return (items, subfolders)
    }

    /// Cloud folders reject a prefetched key list. A second read without keys still sees iCloud and Drive.
    private static func directory(_ folder: URL) -> [URL] {
        if let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: []) {
            return urls
        }
        return (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [])) ?? []
    }

    /// Returns nil for anything that is gone or is neither a folder nor a regular file (symlinks, sockets, ...).
    /// iCloud and Google Drive placeholders often omit both flags until they are opened.
    private static func item(for url: URL, rootPath: String, isRoot: Bool) -> ScannedItem? {
        let values = try? url.resourceValues(forKeys: keySet)
        var isDir = values?.isDirectory ?? false
        var isFile = values?.isRegularFile ?? false
        if !isDir && !isFile && (values?.isUbiquitousItem == true || values?.isAliasFile == true) {
            var directory = ObjCBool(false)
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) {
                isDir = directory.boolValue
                isFile = !directory.boolValue
            } else {
                isFile = true
            }
        }
        guard isDir || isFile else { return nil }

        var fileID: String?
        if let volume = values?.volumeUUIDString, let identifier = values?.fileIdentifier {
            fileID = "\(volume):\(identifier)"
        }

        let kind: NodeKind = !isDir ? .file : (!isRoot && values?.isPackage == true ? .package : .folder)
        let path = url.path
        return ScannedItem(
            url: url,
            kind: kind,
            name: url.lastPathComponent,
            path: path,
            parentPath: isRoot ? nil : (path as NSString).deletingLastPathComponent,
            fileID: fileID,
            modifiedAt: values?.contentModificationDate,
            sizeBytes: values?.fileSize.map { Int64($0) },
            createdAt: values?.creationDate
        )
    }
}

/// Folders waiting to be listed. `next()` blocks while other workers may still add work and returns nil
/// once the queue is empty and nobody is busy.
private final class FolderQueue: @unchecked Sendable {
    private let condition = NSCondition()
    private var pending: [URL]
    private var busy = 0

    init(root: URL) {
        pending = [root]
    }

    func next() -> URL? {
        condition.lock()
        defer { condition.unlock() }
        while pending.isEmpty && busy > 0 {
            condition.wait()
        }
        guard let folder = pending.popLast() else {
            condition.broadcast()
            return nil
        }
        busy += 1
        return folder
    }

    func finish(_ folder: URL, subfolders: [URL]) {
        condition.lock()
        pending.append(contentsOf: subfolders)
        busy -= 1
        condition.broadcast()
        condition.unlock()
    }
}
