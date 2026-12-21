import AppKit

struct Pricing {
    var input: Double, output: Double, cacheWrite: Double, cacheRead: Double
}

/// Cấu hình người dùng, nằm ở ~/.config/claude-bar/config.json (tự tạo lần đầu, tự nạp lại khi sửa file).
final class Config {
    static let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/claude-bar")
    static let url = dir.appendingPathComponent("config.json")

    static let defaultJSON = """
    {
      "refreshSeconds": 5,
      "startExpanded": true,
      "autoShow": true,
      "idleSeconds": 10,
      "reassertOnAppSwitch": false,
      "segments": ["5h", "7d", "tasks", "flex", "plan"],
      "userTag": "ME",
      "tagIcon": "shield",
      "tagImage": "~/.config/claude-bar/tag.png",

      "limit5hUSD": 50,
      "limit7dUSD": 400,
      "warnAt": 0.7,
      "dangerAt": 0.9,

      "taskWidth": 300,
      "maxDots": 8,
      "rotateSeconds": 4,
      "doneVisibleSeconds": 180,
      "gaugeWidth": 190,
      "cornerRadius": 8,
      "fontSize": 12,

      "colors": {
        "background": "#262624",
        "text": "#FAF9F5",
        "muted": "#9C9A92",
        "accent": "#D97757",
        "done": "#8DB580",
        "ok": "#D97757",
        "warn": "#E8B04B",
        "danger": "#E5484D"
      },

      "pricingPerMTok": {
        "opus":   { "input": 5,  "output": 25, "cacheWrite": 6.25,  "cacheRead": 0.5 },
        "sonnet": { "input": 3,  "output": 15, "cacheWrite": 3.75,  "cacheRead": 0.3 },
        "haiku":  { "input": 1,  "output": 5,  "cacheWrite": 1.25,  "cacheRead": 0.1 },
        "fable":  { "input": 15, "output": 75, "cacheWrite": 18.75, "cacheRead": 1.5 }
      }
    }
    """

    var refreshSeconds = 5.0
    var startExpanded = true
    var autoShow = true
    var idleSeconds = 10.0
    var reassertOnAppSwitch = false
    var segments = ["5h", "7d", "tasks", "flex", "plan"]
    var userTag = "ME"
    var tagIcon = "shield"      // image | shield | terminal | user
    var tagImage = "~/.config/claude-bar/tag.png"
    var limit5h = 50.0
    var limit7d = 400.0
    var warnAt = 0.7
    var dangerAt = 0.9
    var taskWidth: CGFloat = 300
    var maxDots = 8
    var rotateSeconds = 4.0
    var doneVisibleSeconds = 180.0
    var gaugeWidth: CGFloat = 190
    var cornerRadius: CGFloat = 8
    var fontSize: CGFloat = 12
    var background = NSColor(hex: "#262624")
    var text = NSColor(hex: "#FAF9F5")
    var muted = NSColor(hex: "#9C9A92")
    var doneColor = NSColor(hex: "#8DB580")
    var accent = NSColor(hex: "#D97757")
    var ok = NSColor(hex: "#D97757")
    var warn = NSColor(hex: "#E8B04B")
    var danger = NSColor(hex: "#E5484D")
    var pricing: [String: Pricing] = [:]

    func price(for model: String) -> Pricing {
        let m = model.lowercased()
        for (k, v) in pricing where m.contains(k) { return v }
        return pricing["sonnet"] ?? Pricing(input: 3, output: 15, cacheWrite: 3.75, cacheRead: 0.3)
    }

    func tint(for fraction: Double) -> NSColor {
        fraction >= dangerAt ? danger : (fraction >= warnAt ? warn : ok)
    }

    static func ensureFile() {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? defaultJSON.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    static func load() -> Config {
        ensureFile()
        let c = Config()
        // Nạp mặc định trước, rồi file người dùng đè lên → thiếu khoá nào vẫn chạy.
        for src in [defaultJSON.data(using: .utf8)!, (try? Data(contentsOf: url)) ?? Data()] {
            guard let d = try? JSONSerialization.jsonObject(with: src) as? [String: Any] else { continue }
            c.apply(d)
        }
        return c
    }

    private func apply(_ d: [String: Any]) {
        func num(_ k: String) -> Double? { (d[k] as? NSNumber)?.doubleValue }
        if let v = num("refreshSeconds") { refreshSeconds = max(1, v) }
        if let v = d["startExpanded"] as? Bool { startExpanded = v }
        if let v = d["autoShow"] as? Bool { autoShow = v }
        if let v = num("idleSeconds") { idleSeconds = max(1, v) }
        if let v = d["reassertOnAppSwitch"] as? Bool { reassertOnAppSwitch = v }
        if let v = d["segments"] as? [String] { segments = v }
        if let v = d["userTag"] as? String { userTag = v }
        if let v = d["tagIcon"] as? String { tagIcon = v }
        if let v = d["tagImage"] as? String { tagImage = v }
        if let v = num("limit5hUSD") { limit5h = max(0.01, v) }
        if let v = num("limit7dUSD") { limit7d = max(0.01, v) }
        if let v = num("warnAt") { warnAt = v }
        if let v = num("dangerAt") { dangerAt = v }
        if let v = num("taskWidth") { taskWidth = CGFloat(v) }
        if let v = num("maxDots") { maxDots = max(1, Int(v)) }
        if let v = num("rotateSeconds") { rotateSeconds = max(1, v) }
        if let v = num("doneVisibleSeconds") { doneVisibleSeconds = max(0, v) }
        if let v = num("gaugeWidth") { gaugeWidth = CGFloat(v) }
        if let v = num("cornerRadius") { cornerRadius = CGFloat(v) }
        if let v = num("fontSize") { fontSize = CGFloat(v) }
        if let c = d["colors"] as? [String: String] {
            if let h = c["background"] { background = NSColor(hex: h) }
            if let h = c["text"] { text = NSColor(hex: h) }
            if let h = c["muted"] { muted = NSColor(hex: h) }
            if let h = c["done"] { doneColor = NSColor(hex: h) }
            if let h = c["accent"] { accent = NSColor(hex: h) }
            if let h = c["ok"] { ok = NSColor(hex: h) }
            if let h = c["warn"] { warn = NSColor(hex: h) }
            if let h = c["danger"] { danger = NSColor(hex: h) }
        }
        if let p = d["pricingPerMTok"] as? [String: [String: Any]] {
            for (k, v) in p {
                func n(_ f: String) -> Double { (v[f] as? NSNumber)?.doubleValue ?? 0 }
                pricing[k.lowercased()] = Pricing(input: n("input"), output: n("output"),
                                                  cacheWrite: n("cacheWrite"), cacheRead: n("cacheRead"))
            }
        }
    }
}

extension NSColor {
    convenience init(hex: String) {
        var s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}

/// Chữ có chân (serif) cho tên task và con số, đúng chất Claude.
func serifFont(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    if let d = base.fontDescriptor.withDesign(.serif), let f = NSFont(descriptor: d, size: size) { return f }
    return base
}
