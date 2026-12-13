import CoreServices
import Foundation

/// A folder that changed according to FSEvents.
struct FileChange: Hashable, Sendable {
    let path: String
    /// Events were coalesced or dropped below this folder; its whole subtree must be rescanned.
    let recursive: Bool
}

/// Watches folders with FSEvents at directory granularity. Can start from a stored event id, in which case
/// macOS first replays everything that changed since then, even across app launches.
final class FileWatcher: @unchecked Sendable {
    typealias Handler = @Sendable (_ changes: [FileChange], _ lastEventID: UInt64) -> Void

    private let handler: Handler
    private let queue = DispatchQueue(label: "Contextera.FileWatcher", qos: .utility)
    private let stopLock = NSLock()
    private var stream: FSEventStreamRef?
    /// Marks `queue` so `stop()` can tell it is already running there and must not sync.
    private static let queueToken = DispatchSpecificKey<UInt8>()

    /// Fires `handler` on a background queue with batches coalesced over `latency` seconds.
    init?(paths: [String], since eventID: UInt64?, latency: TimeInterval = 0.5, handler: @escaping Handler) {
        self.handler = handler
        queue.setSpecific(key: Self.queueToken, value: 1)
        guard !paths.isEmpty else { return nil }

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let flags = UInt32(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot)
        let since = eventID.map { FSEventStreamEventId($0) } ?? FSEventStreamEventId(kFSEventStreamEventIdSinceNow)

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            FileWatcher.callback,
            &context,
            paths as CFArray,
            since,
            latency,
            flags
        ) else { return nil }

        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
            return nil
        }
    }

    deinit {
        stop()
    }

    func stop() {
        stopLock.lock()
        let current = stream
        stream = nil
        stopLock.unlock()
        guard let current else { return }
        FSEventStreamStop(current)
        FSEventStreamInvalidate(current)
        // A callback may already be on `queue`. Wait for it before releasing the stream, unless this
        // call is that callback: syncing the serial queue from itself would deadlock.
        if DispatchQueue.getSpecific(key: Self.queueToken) != 1 {
            queue.sync {}
        }
        FSEventStreamRelease(current)
    }

    /// The id of the most recent event on this machine. Taken before a full scan so changes made during
    /// the scan are replayed afterwards rather than lost.
    static var currentEventID: UInt64 {
        UInt64(FSEventsGetCurrentEventId())
    }

    /// Identifies the FSEvents database of the volume holding `path`. Event ids are only comparable
    /// while this stays the same.
    static func deviceUUID(for path: String) -> String? {
        var info = stat()
        guard stat(path, &info) == 0, let uuid = FSEventsCopyUUIDForDevice(info.st_dev) else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    private static let callback: FSEventStreamCallback = { _, info, count, paths, flags, ids in
        guard let info else { return }
        let unmanaged = Unmanaged<FileWatcher>.fromOpaque(info)
        // The stream does not retain us. Hold one retain until this delivery returns, including when
        // the handler drops the last external owner and `stop()` runs on this queue.
        let held = unmanaged.retain()
        defer { held.release() }
        let watcher = held.takeUnretainedValue()
        guard let paths = unsafeBitCast(paths, to: NSArray.self) as? [String] else { return }

        let recursiveFlags = UInt32(
            kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped |
            kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagRootChanged
        )
        let ignoredFlags = UInt32(kFSEventStreamEventFlagHistoryDone | kFSEventStreamEventFlagEventIdsWrapped)

        var changes: [FileChange] = []
        var lastID: UInt64 = 0
        for i in 0..<count {
            lastID = max(lastID, UInt64(ids[i]))
            let flag = flags[i]
            if flag & ignoredFlags != 0 && flag & recursiveFlags == 0 { continue }
            changes.append(FileChange(path: paths[i], recursive: flag & recursiveFlags != 0))
        }
        watcher.handler(changes, lastID)
    }
}

extension FileChange {
    /// Removes duplicates and anything already covered by a recursive change of an ancestor.
    static func normalize(_ changes: [FileChange]) -> [FileChange] {
        var byPath: [String: Bool] = [:]
        for change in changes {
            let path = change.path.count > 1 && change.path.hasSuffix("/") ? String(change.path.dropLast()) : change.path
            byPath[path] = (byPath[path] ?? false) || change.recursive
        }
        let recursiveRoots = byPath.filter(\.value).keys.sorted()
        func coveredByAncestor(_ path: String) -> Bool {
            recursiveRoots.contains { root in root != path && path.hasPrefix(root == "/" ? "/" : root + "/") }
        }
        return byPath
            .filter { !coveredByAncestor($0.key) }
            .map { FileChange(path: $0.key, recursive: $0.value) }
            .sorted { $0.path < $1.path }
    }
}
