import Foundation

struct Quota {
    var fiveHour: Double      // 0...100
    var fiveHourReset: Date
    var sevenDay: Double
    var sevenDayReset: Date
    var plan: String          // "PRO", "MAX 5x", ...
}

/// Lấy % hạn mức thật từ cùng API mà trang claude.ai/settings/usage dùng.
/// Token Claude Code đọc từ Keychain, chỉ giữ trong RAM và chỉ gửi tới api.anthropic.com.
final class QuotaFetcher {
    private var last: Quota?
    private var lastTry = Date.distantPast
    private var interval: TimeInterval = 60     // giãn ra khi bị giới hạn tần suất
    private(set) var lastError = ""
    /// Tên gói đọc từ Keychain, có được cả khi chưa lấy được số usage.
    private(set) var plan: String?
    private var lastGood = Date.distantPast
    private var lastCLIRefresh = Date.distantPast

    /// Số thật gần nhất được lưu lại (chỉ %, giờ reset và tên gói, không có token) để khởi động lại app
    /// không phải quay về số ước tính khi API đang chặn tần suất.
    private static let cacheKey = "quotaCache"

    init() {
        guard let d = UserDefaults.standard.dictionary(forKey: Self.cacheKey),
              let at = d["at"] as? Double, Date().timeIntervalSince1970 - at < 1800,
              let h = d["fiveHour"] as? Double, let hr = d["fiveHourReset"] as? Double,
              let w = d["sevenDay"] as? Double, let wr = d["sevenDayReset"] as? Double,
              let name = d["plan"] as? String else { return }
        last = Quota(fiveHour: h, fiveHourReset: Date(timeIntervalSince1970: hr),
                     sevenDay: w, sevenDayReset: Date(timeIntervalSince1970: wr), plan: name)
        plan = name
        lastGood = Date(timeIntervalSince1970: at)
        lastTry = lastGood
    }

    private func save(_ q: Quota, at: Date) {
        UserDefaults.standard.set([
            "at": at.timeIntervalSince1970, "plan": q.plan,
            "fiveHour": q.fiveHour, "fiveHourReset": q.fiveHourReset.timeIntervalSince1970,
            "sevenDay": q.sevenDay, "sevenDayReset": q.sevenDayReset.timeIntervalSince1970,
        ], forKey: Self.cacheKey)
    }

    /// Gọi từ luồng nền. Tối đa 1 request/phút; lỗi thì giữ giá trị tốt gần nhất.
    func current(now: Date = Date()) -> Quota? {
        if now.timeIntervalSince(lastTry) >= interval {
            lastTry = now
            if let q = fetch() { last = q; lastGood = now; lastError = ""; interval = 60; save(q, at: now) }
        }
        // Số quá cũ (30 phút không cập nhật được) thì bỏ, để giao diện ghi rõ là ước tính.
        if now.timeIntervalSince(lastGood) > 1800 { last = nil }
        return last
    }

    /// Token Claude Code chỉ sống vài giờ và do CLI tự gia hạn. Ai chỉ dùng Claude Desktop thì token
    /// trong Keychain sẽ hết hạn, nên nhờ CLI chạy `/usage` (không gọi model, không tốn hạn mức).
    private func refreshViaCLI() {
        guard Date().timeIntervalSince(lastCLIRefresh) >= 600 else { return }
        lastCLIRefresh = Date()
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let dirs = ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin", "\(home)/.claude/local"]
        guard let exe = dirs.map({ $0 + "/claude" }).first(where: { FileManager.default.isExecutableFile(atPath: $0) })
        else { return }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = ["-p", "/usage", "--no-session-persistence", "--strict-mcp-config"]
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = (dirs + ["/usr/bin", "/bin"]).joined(separator: ":")   // launchd có PATH rất ngắn
        p.environment = env
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        do { try p.run() } catch { return }
        if done.wait(timeout: .now() + 60) == .timedOut { p.terminate() }
    }

    /// Token còn hạn; hết hạn thì thử gia hạn một lần qua CLI.
    private func token() -> String? {
        guard var c = credentials() else { return nil }
        if c.expires < Date().addingTimeInterval(60) {
            refreshViaCLI()
            guard let fresh = credentials() else { return nil }
            c = fresh
        }
        if c.expires < Date() {
            lastError = "login expired, run `claude` once"
            return nil
        }
        return c.token
    }

    private func credentials() -> (token: String, expires: Date)? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        do { try p.run() } catch { lastError = "keychain: \(error.localizedDescription)"; return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0,
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            lastError = "keychain: no credentials"
            return nil
        }
        let o = (j["claudeAiOauth"] as? [String: Any]) ?? j
        let type = ((o["subscriptionType"] as? String) ?? "").lowercased()
        let tier = ((o["rateLimitTier"] as? String) ?? "").lowercased()
        if type.isEmpty { plan = nil }
        else if type == "max" { plan = tier.contains("20x") ? "MAX 20x" : (tier.contains("5x") ? "MAX 5x" : "MAX") }
        else { plan = type.uppercased() }
        guard let t = o["accessToken"] as? String else { return nil }
        let ms = (o["expiresAt"] as? NSNumber)?.doubleValue
        return (t, ms.map { Date(timeIntervalSince1970: $0 / 1000) } ?? .distantFuture)
    }

    private func date(_ v: Any?) -> Date? {
        guard let s = v as? String else { return nil }
        let a = ISO8601DateFormatter()
        if let d = a.date(from: s) { return d }
        a.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return a.date(from: s)
    }

    private func fetch() -> Quota? {
        guard let t = token() else { return nil }
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!, timeoutInterval: 10)
        req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")

        var body: Data?
        let sem = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: req) { d, resp, err in
            if let http = resp as? HTTPURLResponse, http.statusCode == 200 { body = d }
            else {
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                // Bị chặn (429) thì chờ 5 phút, lỗi khác thì 90 giây.
                self.interval = code == 429 ? 300 : 90
                self.lastError = err?.localizedDescription ?? "HTTP \(code)"
            }
            sem.signal()
        }.resume()
        sem.wait()

        guard let b = body, let j = try? JSONSerialization.jsonObject(with: b) as? [String: Any],
              let f = j["five_hour"] as? [String: Any], let s = j["seven_day"] as? [String: Any] else { return nil }
        func pct(_ d: [String: Any]) -> Double {
            ((d["utilization_precise"] as? NSNumber) ?? (d["utilization"] as? NSNumber))?.doubleValue ?? 0
        }
        return Quota(fiveHour: pct(f), fiveHourReset: date(f["resets_at"]) ?? Date().addingTimeInterval(5 * 3600),
                     sevenDay: pct(s), sevenDayReset: date(s["resets_at"]) ?? Date().addingTimeInterval(7 * 86400), plan: plan ?? "PLAN")
    }
}
