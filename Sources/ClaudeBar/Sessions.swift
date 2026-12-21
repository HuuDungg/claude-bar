import Foundation

enum TaskState { case running, done }

struct TaskInfo {
    let id: String
    let name: String
    let state: TaskState
    let step: String
    let done: Int
    let total: Int
    let since: Date
}

private struct Todo {
    var content: String
    var active: String
    var status: String
}

private struct Tail {
    var todos: [Todo] = []
    var lastTool = ""
}

/// Đọc ~/.claude/sessions/*.json (trạng thái busy/idle) và đuôi transcript (bước hiện tại, tiến độ todo).
enum Sessions {
    static let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/sessions")
    static let projects = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")

    private static var pathCache: [String: String] = [:]
    private static var tailCache: [String: (size: UInt64, tail: Tail)] = [:]

    /// Task đang chạy, cộng task vừa xong trong `doneVisibleSeconds`. Session rảnh lâu ngày bị ẩn.
    static func visible(cfg: Config, now: Date = Date()) -> [TaskInfo] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        var out: [TaskInfo] = []
        var liveIDs = Set<String>()
        for u in urls where u.pathExtension == "json" {
            guard let d = try? Data(contentsOf: u),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let pid = (o["pid"] as? NSNumber)?.int32Value,
                  let sid = o["sessionId"] as? String else { continue }
            if kill(pid, 0) != 0 && errno != EPERM { continue }
            liveIDs.insert(sid)

            let ms = (o["statusUpdatedAt"] as? NSNumber)?.doubleValue ?? (o["updatedAt"] as? NSNumber)?.doubleValue ?? 0
            let since = Date(timeIntervalSince1970: ms / 1000)
            let busy = (o["status"] as? String) == "busy"
            if !busy && now.timeIntervalSince(since) > cfg.doneVisibleSeconds { continue }

            let cwd = (o["cwd"] as? String) ?? ""
            let name = (o["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (cwd as NSString).lastPathComponent
            let t = tail(for: sid)
            let completed = t.todos.filter { $0.status == "completed" }.count
            let current = t.todos.first { $0.status == "in_progress" }
            let step = busy ? (current.map { $0.active.isEmpty ? $0.content : $0.active }
                               ?? (t.lastTool.isEmpty ? "Thinking" : t.lastTool)) : "Done"
            out.append(TaskInfo(id: sid, name: name, state: busy ? .running : .done, step: step,
                                done: completed, total: t.todos.count, since: since))
        }
        for k in tailCache.keys where !liveIDs.contains(k) { tailCache[k] = nil }
        return out.sorted {
            if ($0.state == .running) != ($1.state == .running) { return $0.state == .running }
            return $0.since > $1.since
        }
    }

    // MARK: Transcript tail

    private static func transcriptPath(_ sid: String) -> String? {
        if let p = pathCache[sid] { return p }
        let dirs = (try? FileManager.default.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? []
        for d in dirs {
            let f = d.appendingPathComponent("\(sid).jsonl")
            if FileManager.default.fileExists(atPath: f.path) { pathCache[sid] = f.path; return f.path }
        }
        return nil
    }

    private static func tail(for sid: String) -> Tail {
        guard let path = transcriptPath(sid),
              let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.uint64Value
        else { return Tail() }
        if let c = tailCache[sid], c.size == size { return c.tail }

        var t = Tail()
        if let h = FileHandle(forReadingAtPath: path) {
            defer { try? h.close() }
            let window: UInt64 = 1_500_000
            let start = size > window ? size - window : 0
            try? h.seek(toOffset: start)
            if let data = try? h.readToEnd() {
                var lines = data.split(separator: 0x0A, omittingEmptySubsequences: true)
                if start > 0, !lines.isEmpty { lines.removeFirst() }    // dòng đầu bị cắt dở
                let needle = Data("\"tool_use\"".utf8)
                for line in lines {
                    let l = Data(line)
                    guard l.range(of: needle) != nil,
                          let o = try? JSONSerialization.jsonObject(with: l) as? [String: Any],
                          let msg = o["message"] as? [String: Any],
                          let content = msg["content"] as? [[String: Any]] else { continue }
                    for item in content where (item["type"] as? String) == "tool_use" {
                        apply(name: (item["name"] as? String) ?? "", input: (item["input"] as? [String: Any]) ?? [:], to: &t)
                    }
                }
            }
        }
        tailCache[sid] = (size, t)
        return t
    }

    private static func apply(name: String, input: [String: Any], to t: inout Tail) {
        // Danh sách việc: TodoWrite ghi cả danh sách, update_plan ghi danh sách rồi advance/done/start.
        if name == "TodoWrite", let arr = input["todos"] as? [[String: Any]] {
            t.todos = arr.map(todo)
            return
        }
        if name.hasSuffix("update_plan") {
            if let arr = input["items"] as? [[String: Any]] { t.todos = arr.map(todo) }
            if (input["advance"] as? Bool) == true, let i = t.todos.firstIndex(where: { $0.status == "in_progress" }) {
                t.todos[i].status = "completed"
                if let n = t.todos[(i + 1)...].firstIndex(where: { $0.status == "pending" }) { t.todos[n].status = "in_progress" }
            }
            if let d = input["done"] as? [Int] { for n in d where t.todos.indices.contains(n - 1) { t.todos[n - 1].status = "completed" } }
            if let s = (input["start"] as? NSNumber)?.intValue, t.todos.indices.contains(s - 1) { t.todos[s - 1].status = "in_progress" }
            return
        }
        t.lastTool = describe(tool: name, input: input)
    }

    private static func todo(_ d: [String: Any]) -> Todo {
        Todo(content: (d["content"] as? String) ?? "", active: (d["activeForm"] as? String) ?? "",
             status: (d["status"] as? String) ?? "pending")
    }

    private static func describe(tool: String, input: [String: Any]) -> String {
        func file() -> String { ((input["file_path"] as? String) ?? (input["path"] as? String) ?? "").split(separator: "/").last.map(String.init) ?? "file" }
        switch tool {
        case "Bash": return (input["description"] as? String) ?? "Running command"
        case "Edit", "MultiEdit", "NotebookEdit": return "Editing \(file())"
        case "Write": return "Writing \(file())"
        case "Read": return "Reading \(file())"
        case "Grep", "Glob": return "Searching code"
        case "WebFetch", "WebSearch": return "Browsing the web"
        case "Agent", "Task": return "Running subagent"
        default:
            if tool.hasPrefix("mcp__") { return "Calling " + (tool.split(separator: "_").last.map(String.init) ?? tool) }
            return tool
        }
    }
}
