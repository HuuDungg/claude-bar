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
    private var plan = "PLAN"

    /// Gọi từ luồng nền. Tối đa 1 request/phút; lỗi thì giữ giá trị tốt gần nhất.
    func current(now: Date = Date()) -> Quota? {
        if now.timeIntervalSince(lastTry) >= interval {
            lastTry = now
            if let q = fetch() { last = q; lastError = ""; interval = 60 }
        }
        return last
    }

    private func token() -> String? {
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
        if type.isEmpty { plan = "PLAN" }
        else if type == "max" { plan = tier.contains("20x") ? "MAX 20x" : (tier.contains("5x") ? "MAX 5x" : "MAX") }
        else { plan = type.uppercased() }
        return o["accessToken"] as? String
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
                     sevenDay: pct(s), sevenDayReset: date(s["resets_at"]) ?? Date().addingTimeInterval(7 * 86400), plan: plan)
    }
}
