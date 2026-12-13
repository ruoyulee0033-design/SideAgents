import AppKit
import QuartzCore
import SQLite3

enum Agents {
    static let codex = "com.openai.codex"
    static let anti = "com.google.antigravity"
}

struct Balance: Equatable, Sendable {
    let short: Int?
    let week: Int?
    init(_ short: Int?, _ week: Int?) {
        self.short = short.flatMap { (0...100).contains($0) ? $0 : nil }
        self.week = week.flatMap { (0...100).contains($0) ? $0 : nil }
    }
    var level: Int? { short ?? week }
    enum Band { case high, medium, low, unknown }
    var band: Band {
        guard let week else { return .unknown }
        return week >= 50 ? .high : (week >= 20 ? .medium : .low)
    }
    var text: String {
        let details = [short.map { "\(L(.shortWindow)) \($0)%" }, week.map { "\(L(.weekly)) \($0)%" }].compactMap {
            $0
        }
        return details.isEmpty ? L(.empty) : details.joined(separator: " · ")
    }
    static let empty = Balance(nil, nil)
}

final class BalanceView: NSView {
    var bars: [Balance] = [] {
        didSet { if oldValue != bars { needsDisplay = true } }
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard !bars.isEmpty else { return }
        let gap: CGFloat = 3
        let h = (bounds.height - gap * CGFloat(bars.count - 1)) / CGFloat(bars.count)
        guard h > 0 else { return }
        for (i, item) in bars.enumerated() {
            let y = bounds.maxY - h - CGFloat(i) * (gap + h)
            let r = NSRect(x: 0, y: y, width: bounds.width, height: h)
            let path = NSBezierPath(roundedRect: r, xRadius: 2.5, yRadius: 2.5)
            NSColor.black.withAlphaComponent(0.28).setFill()
            path.fill()
            guard let value = item.level else { continue }
            let color: NSColor
            switch item.band {
            case .high: color = NSColor(srgbRed: 0.15, green: 0.82, blue: 0.43, alpha: 1)
            case .medium: color = NSColor(srgbRed: 1, green: 0.78, blue: 0.07, alpha: 1)
            case .low: color = NSColor(srgbRed: 1, green: 0.24, blue: 0.20, alpha: 1)
            case .unknown: color = NSColor.lightGray
            }
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            color.setFill()
            let height = max(1, h * CGFloat(value) / 100)
            NSRect(x: r.minX, y: r.minY, width: r.width, height: height).fill()
            NSGraphicsContext.restoreGraphicsState()
            if value == 0 {
                color.setStroke()
                let edge = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 2, yRadius: 2)
                edge.lineWidth = 1
                edge.stroke()
            }
        }
    }
}

// Only the existing Cockpit indexes and samples are read. No credentials or provider calls.
private final class Reader {
    private let db: OpaquePointer
    init?(_ url: URL) {
        func attempt(_ name: String) -> OpaquePointer? {
            var conn: OpaquePointer?
            let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX | SQLITE_OPEN_URI
            guard sqlite3_open_v2(name, &conn, flags, nil) == SQLITE_OK, let conn else {
                sqlite3_close(conn)
                return nil
            }
            sqlite3_busy_timeout(conn, 100)
            guard sqlite3_exec(conn, "PRAGMA schema_version", nil, nil, nil) == SQLITE_OK else {
                sqlite3_close(conn)
                return nil
            }
            return conn
        }
        // macOS SQLite may fail to open a checkpointed WAL database read-only
        // when the companion shared-memory file has already been removed.
        if let conn = attempt(url.path) {
            db = conn
            return
        }
        let fm = FileManager.default
        guard !fm.fileExists(atPath: url.path + "-wal"), !fm.fileExists(atPath: url.path + "-journal"),
            let conn = attempt(url.absoluteString + "?mode=ro&immutable=1")
        else { return nil }
        db = conn
    }
    deinit { sqlite3_close(db) }
    @discardableResult
    func rows(_ sql: String, _ args: [String] = [], _ handle: (OpaquePointer) -> Void) -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return false }
        defer { sqlite3_finalize(statement) }
        for (index, arg) in args.enumerated() {
            guard
                sqlite3_bind_text(
                    statement, Int32(index + 1), arg, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                    == SQLITE_OK
            else { return false }
        }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: handle(statement)
            case SQLITE_DONE: return true
            default: return false
            }
        }
    }
    static func number(_ row: OpaquePointer, _ i: Int32) -> Int? {
        sqlite3_column_type(row, i) == SQLITE_INTEGER ? Int(sqlite3_column_int64(row, i)) : nil
    }
}

final class Quotas {
    private(set) var recheck = Date.distantFuture
    let folder: URL
    let now: Int
    init(
        folder: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cockpit_tools"),
        date: Date = Date()
    ) {
        self.folder = folder
        now = Int(date.timeIntervalSince1970 * 1000)
    }
    private func current(_ provider: String) -> (id: String, created: String)? {
        guard let reader = Reader(folder.appendingPathComponent(provider + "_accounts.sqlite")) else { return nil }
        var pair: (String, String)?
        reader.rows(
            """
            SELECT s.account_id,s.created_at FROM summaries s
            JOIN account_index_state i ON s.account_id=json_extract(i.state,'$.current_id')
            WHERE i.singleton=1 LIMIT 1
            """
        ) { row in
            if let id = sqlite3_column_text(row, 0), let created = sqlite3_column_text(row, 1) {
                pair = (String(cString: id), String(cString: created))
            }
        }
        return pair
    }
    private func fresh(_ timestamp: Int) -> Bool {
        guard timestamp > now - 3_600_000 && timestamp <= now + 60000 else { return false }
        recheck = min(recheck, Date(timeIntervalSince1970: TimeInterval(timestamp) / 1000 + 3600))
        return true
    }
    func codex() -> Balance {
        guard let account = current("codex"),
            let reader = Reader(folder.appendingPathComponent("codex-quota-history-v1.sqlite"))
        else { return .empty }
        var result = Balance.empty
        reader.rows(
            """
            SELECT short_remaining,weekly_remaining,observed_at FROM quota_samples
            WHERE account_id=? ORDER BY observed_at DESC LIMIT 1
            """, [account.id]
        ) { row in
            if let t = Reader.number(row, 2), fresh(t) {
                result = Balance(Reader.number(row, 0), Reader.number(row, 1))
            }
        }
        return result
    }
    func anti() -> [Balance] {
        let none: [Balance] = [.empty, .empty]
        guard let account = current("antigravity"),
            let reader = Reader(folder.appendingPathComponent("platform-quota-history-v1.sqlite"))
        else { return none }
        var samples = [String: (value: Int, time: Int, reset: Int?)]()
        for key in ["gemini-5h", "gemini-weekly", "3p-5h", "3p-weekly"] {
            reader.rows(
                """
                SELECT remaining,observed_at,reset_at FROM quota_observations
                WHERE platform='antigravity' AND account_id=? AND account_created_at=? AND metric=?
                ORDER BY observed_at DESC LIMIT 1
                """, [account.id, account.created, key]
            ) { row in
                if let val = Reader.number(row, 0), let t = Reader.number(row, 1), fresh(t) {
                    samples[key] = (val, t, Reader.number(row, 2))
                }
            }
        }
        func pair(_ prefix: String) -> Balance {
            let short = samples[prefix + "-5h"]
            let week = samples[prefix + "-weekly"]
            let t = max(short?.time ?? 0, week?.time ?? 0)
            func valid(_ item: (value: Int, time: Int, reset: Int?)?) -> Int? {
                guard let item, t - item.time < 60_000, item.reset == nil || item.reset! <= 0 || item.reset! > now
                else { return nil }
                if let reset = item.reset, reset > now {
                    recheck = min(recheck, Date(timeIntervalSince1970: TimeInterval(reset) / 1000))
                }
                return item.value
            }
            return Balance(valid(short), valid(week))
        }
        return [pair("gemini"), pair("3p")]
    }
}

// Read protobuf tags for the existing waiting_steps list only. Skip all string payloads.
struct StepFlags {
    private static func visit(
        _ bytes: UnsafeRawBufferPointer, _ field: (Int, UInt64?, UnsafeRawBufferPointer?) -> Bool
    ) -> Bool {
        var p = 0
        func varint() -> UInt64? {
            var n: UInt64 = 0
            for shift in stride(from: 0, through: 63, by: 7) {
                guard p < bytes.count else { return nil }
                let b = bytes[p]
                p += 1
                if shift == 63 && b > 1 { return nil }
                n |= UInt64(b & 127) << shift
                if b < 128 { return n }
            }
            return nil
        }
        while p < bytes.count {
            guard let tag = varint(), tag > 7, tag < 1 << 32 else { return false }
            let index = Int(tag >> 3)
            switch tag & 7 {
            case 0:
                guard let n = varint() else { return false }
                if field(index, n, nil) { return true }
            case 1: p += 8
            case 2:
                guard let length = varint(), length <= UInt64(bytes.count - p) else { return false }
                let end = p + Int(length)
                if field(index, nil, UnsafeRawBufferPointer(rebasing: bytes[p..<end])) { return true }
                p = end
            case 5: p += 4
            default: return false
            }
        }
        return false
    }
    static func needsAction(_ data: UnsafeRawBufferPointer) -> Bool {
        visit(data) { key, _, wrapper in
            guard key == 8, let wrapper else { return false }
            return visit(wrapper) { item, _, step in
                guard item == 1, let step else { return false }
                var kind: UInt64?
                var status: UInt64?
                _ = visit(step) { n, v, _ in
                    if n == 1 { kind = v }
                    if n == 4 { status = v }
                    return kind != nil && status != nil
                }
                // Question, review, command/file/tool approval, browser permission.
                guard let kind, status == 9 else { return false }
                return [138, 40, 41, 21, 112, 38, 82, 86, 24, 59, 103, 79, 100].contains(kind)
            }
        }
    }
}

// Only consumed on the launcher's serial utility queue.
final class RequestWatcher: @unchecked Sendable {
    private let home: URL
    private var files = [String: (inode: UInt64, offset: UInt64, rest: Data)]()
    private let start = Date()
    private var pending: Set<String> = []
    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }

    static func notification(_ line: String, since: Date) -> Bool {
        guard line.contains("[desktop-notifications] show notification actionCount="),
            line.contains(" kind=permission ") || line.contains(" kind=question "),
            let stamp = line.split(separator: " ", maxSplits: 1).first
        else { return false }
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let event = parser.date(from: String(stamp)) else { return false }
        return event >= since && event.timeIntervalSinceNow < 10
    }

    // Cache directory listings until rotation, PID change, or day boundary.
    private var logPID: Int32 = 0
    private var dirs: [String: FileStamp?] = [:]
    private var nextListing = Date.distantPast
    private var candidates = Set<String>()
    private var logStamps = [String: FileStamp]()
    private var lastAnti: DatabaseStamp?
    private var nextAnti = Date.distantPast
    private var codexQuota = QuotaGate()
    private var antiQuota = QuotaGate()
    private lazy var root = home.appendingPathComponent(".cockpit_tools").path + "/"
    private lazy var antiPath = home.appendingPathComponent(".gemini/antigravity/conversation_summaries.db").path
    func monitoredPaths(codex: Bool, anti: Bool) -> Set<String> {
        var result = codex ? candidates : []
        if anti {
            result.insert(antiPath)
            result.insert(antiPath + "-wal")
        }
        return result
    }
    func balances(codex: Bool, force: Bool) -> [Balance]? {
        if codex {
            return codexQuota.update(
                home: home, paths: [root + "codex_accounts.sqlite", root + "codex-quota-history-v1.sqlite"],
                now: Date(), force: force
            ) { [$0.codex()] }
        }
        return antiQuota.update(
            home: home, paths: [root + "antigravity_accounts.sqlite", root + "platform-quota-history-v1.sqlite"],
            now: Date(), force: force
        ) { $0.anti() }
    }
    private func refreshCandidates(pid: Int32, now: Date) {
        if now < nextListing, pid == logPID, dirs.allSatisfy({ FileStamp($0.key) == $0.value }) { return }
        logPID = pid
        var calendar = Calendar(identifier: .gregorian)
        var paths = Set<String>()
        var split = now.addingTimeInterval(60)
        for zone in [TimeZone.current, TimeZone(secondsFromGMT: 0)!] {
            calendar.timeZone = zone
            let c = calendar.dateComponents([.year, .month, .day], from: now)
            let day = String(format: "%04d/%02d/%02d", c.year!, c.month!, c.day!)
            paths.insert(home.appendingPathComponent("Library/Logs/com.openai.codex/" + day).path)
            if let tomorrow = calendar.dateInterval(of: .day, for: now)?.end { split = min(split, tomorrow) }
        }
        nextListing = split
        let fm = FileManager.default
        var fresh = Set<String>()
        dirs.removeAll(keepingCapacity: true)
        for dir in paths {
            dirs.updateValue(FileStamp(dir), forKey: dir)
            guard let names = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for name in names
            where name.hasPrefix("codex-desktop-") && name.contains("-\(pid)-t0-") && name.hasSuffix(".log") {
                fresh.insert(dir + "/" + name)
            }
        }
        candidates = fresh
        files = files.filter { fresh.contains($0.key) }
        logStamps = logStamps.filter { fresh.contains($0.key) }
    }
    func codex(pid: Int32) -> Bool {
        let now = Date()
        let cutoff = max(start, now.addingTimeInterval(-20))
        refreshCandidates(pid: pid, now: now)
        var found = false
        for path in candidates {
            guard let s = FileStamp(path), s != logStamps[path], s.size >= 0 else { continue }
            if s.sec < Int64(cutoff.timeIntervalSince1970) {
                logStamps[path] = s
                continue
            }
            let size = UInt64(s.size)
            let old = files[path]
            if let old, old.inode == s.inode, old.offset == size {
                logStamps[path] = s
                continue
            }
            let resume = old?.inode == s.inode && (old?.offset ?? 0) < size
            let initial: UInt64 = size > 131072 ? size - 131072 : 0
            let offset = resume ? max(old?.offset ?? 0, initial) : initial
            guard size > 0 else {
                files[path] = nil
                logStamps[path] = s
                continue
            }
            guard let f = FileHandle(forReadingAtPath: path) else { continue }
            defer { try? f.close() }
            guard (try? f.seek(toOffset: offset)) != nil,
                let data = try? f.read(upToCount: Int(size - offset))
            else { continue }
            var tail = resume && old?.offset == offset ? old!.rest : Data()
            tail.append(data)
            if let pos = tail.lastIndex(of: 10) {
                if tail.range(of: Self.noticeMarker) != nil {
                    for line in tail[...pos].split(separator: 10) where line.count < 4096 {
                        if Self.notification(String(decoding: line, as: UTF8.self), since: cutoff) { found = true }
                    }
                }
                tail = Data(tail[(pos + 1)...].prefix(4096))
            }
            files[path] = (s.inode, offset + UInt64(data.count), Data(tail.prefix(4096)))
            if offset + UInt64(data.count) == size { logStamps[path] = s }
        }
        return found
    }
    private static let noticeMarker = Data("[desktop-notifications] show notification actionCount=".utf8)
    func anti(force: Bool = false) -> Bool {
        let stamp = DatabaseStamp(antiPath)
        let now = Date()
        guard force || stamp != lastAnti || now >= nextAnti else { return false }
        guard let reader = Reader(URL(fileURLWithPath: antiPath)) else { return false }
        var active = Set<String>()
        let success = reader.rows(
            """
            SELECT conversation_id,step_count,raw_summary FROM conversation_summaries
            WHERE COALESCE(source,'')='' AND COALESCE(killed,0)=0
              AND status!='CASCADE_RUN_STATUS_CANCELING'
              AND datetime(last_modified_time) >= datetime('now','-30 minutes')
            """
        ) { row in
            guard let id = sqlite3_column_text(row, 0), let raw = sqlite3_column_blob(row, 2) else { return }
            let data = UnsafeRawBufferPointer(start: raw, count: Int(sqlite3_column_bytes(row, 2)))
            if StepFlags.needsAction(data) {
                active.insert(String(cString: id) + "-" + String(sqlite3_column_int64(row, 1)))
            }
        }
        guard success else { return false }
        lastAnti = stamp
        nextAnti = now.addingTimeInterval(120)
        let changed = !active.subtracting(pending).isEmpty
        pending = active
        return changed
    }
}
