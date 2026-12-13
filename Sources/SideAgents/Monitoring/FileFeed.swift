import Darwin
import Foundation

// stat() catches atomic replacement, truncation and WAL writes without opening SQLite.
struct FileStamp: Equatable {
    let inode: UInt64
    let size, sec, ns: Int64
    init?(_ path: String) {
        var s = stat()
        guard stat(path, &s) == 0 else { return nil }
        inode = s.st_ino
        size = s.st_size
        sec = Int64(s.st_mtimespec.tv_sec)
        ns = Int64(s.st_mtimespec.tv_nsec)
    }
}

struct DatabaseStamp: Equatable {
    let base, wal: FileStamp?
    init(_ path: String) {
        base = FileStamp(path)
        wal = FileStamp(path + "-wal")
    }
}

// Owned exclusively by the agent queue. Deliver a bounded, coalesced hint for
// rapid user requests. A separate two-second metadata check handles rotation,
// missing files, and unsupported filesystems.
final class ChangeFeed: @unchecked Sendable {
    private let queue: DispatchQueue
    private let signal: @Sendable () -> Void
    private var feeds = [String: (inode: UInt64, source: DispatchSourceFileSystemObject)]()
    private var pending: DispatchWorkItem?
    private var last: TimeInterval = 0
    init(queue: DispatchQueue, signal: @escaping @Sendable () -> Void) {
        self.queue = queue
        self.signal = signal
    }
    private func noticed() {
        guard pending == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pending = nil
            self.last = ProcessInfo.processInfo.systemUptime
            self.signal()
        }
        pending = work
        queue.asyncAfter(
            deadline: .now() + max(0.22, last + 1.0 - ProcessInfo.processInfo.systemUptime), execute: work)
    }
    func observe(_ paths: Set<String>) {
        for (path, entry) in feeds where !paths.contains(path) || FileStamp(path)?.inode != entry.inode {
            entry.source.cancel()
            feeds[path] = nil
        }
        for path in paths where feeds[path] == nil {
            guard let stamp = FileStamp(path) else { continue }
            let fd = open(path, O_EVTONLY | O_CLOEXEC)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .extend, .rename, .delete, .revoke], queue: queue)
            source.setEventHandler { [weak self] in self?.noticed() }
            source.setCancelHandler { close(fd) }
            feeds[path] = (stamp.inode, source)
            source.resume()
        }
    }
    func stop() {
        pending?.cancel()
        pending = nil
        for e in feeds.values { e.source.cancel() }
        feeds.removeAll()
    }
    deinit { stop() }
}

struct QuotaGate {
    private var last: [DatabaseStamp] = []
    private var deadline = Date.distantPast
    mutating func update(
        home: URL = FileManager.default.homeDirectoryForCurrentUser, paths: [String], now: Date, force: Bool,
        read: (Quotas) -> [Balance]
    ) -> [Balance]? {
        let stamp = paths.map(DatabaseStamp.init)
        guard force || last != stamp || now >= deadline else { return nil }
        let q = Quotas(folder: home.appendingPathComponent(".cockpit_tools"), date: now)
        let bars = read(q)
        last = stamp
        let timeout: TimeInterval = bars.contains(where: { $0.level != nil }) ? 120 : 15
        deadline = min(now.addingTimeInterval(timeout), q.recheck)
        return bars
    }
}
