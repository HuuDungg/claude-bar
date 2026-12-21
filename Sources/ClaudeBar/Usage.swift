import Foundation

struct Entry {
    let t: Date
    let key: String
    let model: String
    let input: Int, output: Int, cacheWrite: Int, cacheRead: Int
}

struct Block {
    var start: Date
    var end: Date
    var cost: Double
    var tokens: Int
}

struct Snapshot {
    var block: Block?
    var cost7d = 0.0
    var tokens7d = 0
}

/// Đọc transcript của Claude Code (~/.claude/projects/**/*.jsonl), chỉ đọc phần mới thêm vào mỗi lần.
final class UsageStore {
    private struct FileState {
        var offset: UInt64 = 0
        var entries: [Entry] = []
    }

    private var files: [String: FileState] = [:]
    private let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
    private let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let isoPlain = ISO8601DateFormatter()
    private let needle = Data("\"usage\"".utf8)

    func refresh(now: Date = Date(), cfg: Config) -> Snapshot {
        scanFiles(now: now)
        return aggregate(now: now, cfg: cfg)
    }

    private func scanFiles(now: Date) {
        let cutoff = now.addingTimeInterval(-8 * 86400)
        guard let en = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]) else { return }
        var alive = Set<String>()
        for case let url as URL in en where url.pathExtension == "jsonl" {
            let rv = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            guard let mtime = rv?.contentModificationDate, mtime > cutoff, let size = rv?.fileSize else { continue }
            let path = url.path
            alive.insert(path)
            var st = files[path] ?? FileState()
            if UInt64(size) < st.offset { st = FileState() }   // file bị cắt/ghi lại
            if UInt64(size) > st.offset { read(url, into: &st) }
            files[path] = st
        }
        for k in files.keys where !alive.contains(k) { files[k] = nil }
    }

    private func read(_ url: URL, into st: inout FileState) {
        guard let h = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? h.close() }
        try? h.seek(toOffset: st.offset)
        guard let data = try? h.readToEnd(), !data.isEmpty else { return }
        // Chỉ nhận tới dấu xuống dòng cuối cùng, dòng dở dang để lần sau.
        guard let lastNL = data.lastIndex(of: 0x0A) else { return }
        let complete = data[data.startIndex...lastNL]
        st.offset += UInt64(complete.count)
        for line in complete.split(separator: 0x0A, omittingEmptySubsequences: true) {
            let l = Data(line)
            guard l.range(of: needle) != nil, let e = parse(l) else { continue }
            st.entries.append(e)
        }
    }

    private func parse(_ line: Data) -> Entry? {
        guard let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              (o["type"] as? String) == "assistant",
              let ts = o["timestamp"] as? String,
              let t = iso.date(from: ts) ?? isoPlain.date(from: ts),
              let msg = o["message"] as? [String: Any],
              let u = msg["usage"] as? [String: Any] else { return nil }
        let model = (msg["model"] as? String) ?? ""
        if model.hasPrefix("<") { return nil }   // "<synthetic>"
        func n(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }
        let key = "\((msg["id"] as? String) ?? UUID().uuidString)|\((o["requestId"] as? String) ?? "")"
        return Entry(t: t, key: key, model: model, input: n("input_tokens"), output: n("output_tokens"),
                     cacheWrite: n("cache_creation_input_tokens"), cacheRead: n("cache_read_input_tokens"))
    }

    private func cost(_ e: Entry, _ cfg: Config) -> Double {
        let p = cfg.price(for: e.model)
        return (Double(e.input) * p.input + Double(e.output) * p.output
                + Double(e.cacheWrite) * p.cacheWrite + Double(e.cacheRead) * p.cacheRead) / 1_000_000
    }

    private func aggregate(now: Date, cfg: Config) -> Snapshot {
        var seen = Set<String>()
        var all: [Entry] = []
        for f in files.values { for e in f.entries where seen.insert(e.key).inserted { all.append(e) } }
        all.sort { $0.t < $1.t }

        var snap = Snapshot()
        let weekAgo = now.addingTimeInterval(-7 * 86400)
        let window: TimeInterval = 5 * 3600
        var cur: Block?
        var last = Date.distantPast
        for e in all {
            let c = cost(e, cfg)
            let tok = e.input + e.output + e.cacheWrite   // cacheRead không tính vào "token"
            if e.t > weekAgo { snap.cost7d += c; snap.tokens7d += tok }
            if cur == nil || e.t >= cur!.end || e.t.timeIntervalSince(last) >= window {
                let s = Date(timeIntervalSince1970: (e.t.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
                cur = Block(start: s, end: s.addingTimeInterval(window), cost: 0, tokens: 0)
            }
            cur!.cost += c
            cur!.tokens += tok
            last = e.t
        }
        if let b = cur, now < b.end { snap.block = b }
        return snap
    }
}
