import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var cfg = Config.load()
    private var cfgMTime = Date.distantPast
    private let store = UsageStore()
    private let quotaFetcher = QuotaFetcher()
    private var controller: TouchBarController!
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private var lastRefresh = Date.distantPast
    private let queue = DispatchQueue(label: "claude-bar.refresh")
    private var busy = false
    private let menu = NSMenu()
    private var wasIdle = false
    private var appSwitchWork: DispatchWorkItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = TouchBarController(cfg: cfg)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // Icon menu bar tĩnh, dạng template: macOS tự tô trắng/đen theo giao diện menu bar.
        statusItem.button?.image = Icons.clawdImage(phase: 0, active: false, color: .black, template: true)
        statusItem.button?.imagePosition = .imageOnly
        menu.addItem(withTitle: "Show / Hide Touch Bar", action: #selector(toggle), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Open Config", action: #selector(openConfig), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(quit), keyEquivalent: "q").target = self
        // Bấm trái = bật/tắt thanh ngay; bấm phải (hoặc Ctrl+bấm) = mở menu.
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusClicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        // Giành lại Touch Bar sau khi máy thức dậy, và (tuỳ chọn) sau khi đổi app.
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.controller.reassert() }
        }
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.cfg.reassertOnAppSwitch else { return }
            self.appSwitchWork?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.controller.reassert() }
            self.appSwitchWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
        }

        refresh()
        if cfg.startExpanded { controller.setExpanded(true) }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    private func tick() {
        controller.tick()
        checkIdle()
        reloadConfigIfNeeded()
        if Date().timeIntervalSince(lastRefresh) >= cfg.refreshSeconds { refresh() }
    }

    private func reloadConfigIfNeeded() {
        let m = (try? Config.url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        guard m != cfgMTime else { return }
        if cfgMTime != .distantPast {            // lần đầu chỉ ghi nhớ mtime
            cfg = Config.load()
            controller.apply(config: cfg)
            refresh()
        }
        cfgMTime = m
    }

    private func refresh() {
        guard !busy else { return }
        busy = true
        lastRefresh = Date()
        let c = cfg
        queue.async { [weak self] in
            guard let self else { return }
            let snap = self.store.refresh(cfg: c)
            let quota = self.quotaFetcher.current()
            let tasks = Sessions.visible(cfg: c)
            DispatchQueue.main.async {
                self.busy = false
                self.controller.update(snapshot: snap, quota: quota, tasks: tasks)
            }
        }
    }

    /// Rảnh tay (không phím/chuột) đủ `idleSeconds` thì tự mở thanh, hoặc giành lại nếu đã mở mà bị đè.
    private func checkIdle() {
        let secs = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: UInt32.max)!)
        let idle = secs >= cfg.idleSeconds
        if idle && !wasIdle && cfg.autoShow {
            if controller.expanded { controller.reassert() } else { controller.setExpanded(true) }
        }
        wasIdle = idle
    }

    @objc private func statusClicked() {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true {
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            controller.toggle()
        }
    }

    @objc private func toggle() { controller.toggle() }
    @objc private func openConfig() { Config.ensureFile(); NSWorkspace.shared.open(Config.url) }
    @objc private func quit() { controller.setExpanded(false); NSApp.terminate(nil) }
}

if CommandLine.arguments.contains("--dump") {
    let cfg = Config.load()
    let snap = UsageStore().refresh(cfg: cfg)
    let f = QuotaFetcher()
    if let q = f.current() {
        print(String(format: "REAL  5h: %.1f%% (resets %@)   7d: %.1f%% (resets %@)", q.fiveHour, "\(q.fiveHourReset)", q.sevenDay, "\(q.sevenDayReset)"))
    } else { print("REAL  unavailable: \(f.lastError)") }
    if let b = snap.block { print(String(format: "EST   5h: $%.2f / $%.0f (fallback only)", b.cost, cfg.limit5h)) }
    for t in Sessions.visible(cfg: cfg) {
        print("\(t.state == .running ? "RUNNING" : "DONE   ") \(t.name) | \(t.step) | \(t.done)/\(t.total)")
    }
    exit(0)
}

if let i = CommandLine.arguments.firstIndex(of: "--app-icon"), i + 1 < CommandLine.arguments.count {
    // Xuất bộ AppIcon.iconset (mỗi cỡ vẽ vector riêng cho sắc nét) để iconutil gộp thành .icns.
    let dir = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                       ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
        try? Icons.appIconPNG(px: px)?.write(to: dir.appendingPathComponent("icon_\(name).png"))
    }
    exit(0)
}

if let i = CommandLine.arguments.firstIndex(of: "--icon"), i + 1 < CommandLine.arguments.count {
    let big = Icons.image(size: 160) { Icons.drawBurst(in: $0.insetBy(dx: 8, dy: 8), color: .white, phase: 0, active: false, bold: true) }
    let small = Icons.image(size: 18) { Icons.drawBurst(in: $0.insetBy(dx: 0.5, dy: 0.5), color: .white, phase: 0, active: false, bold: true) }
    let img = NSImage(size: NSSize(width: 240, height: 160))
    img.lockFocus()
    NSColor(white: 0.15, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 240, height: 160).fill()
    big.draw(in: NSRect(x: 0, y: 0, width: 160, height: 160))
    small.draw(in: NSRect(x: 180, y: 70, width: 18, height: 18))
    img.unlockFocus()
    if let t = img.tiffRepresentation, let r = NSBitmapImageRep(data: t), let png = r.representation(using: .png, properties: [:]) {
        try? png.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
    }
    exit(0)
}

if let i = CommandLine.arguments.firstIndex(of: "--preview"), i + 1 < CommandLine.arguments.count {
    // Xuất ảnh các thành phần Touch Bar ra PNG để kiểm tra thiết kế (nhiều task giả).
    let cfg = Config.load()
    let now = Date()
    func mk(_ n: String, _ s: String, _ st: TaskState, _ d: Int, _ t: Int, _ ago: Double) -> TaskInfo {
        TaskInfo(id: n, name: n, state: st, step: s, done: d, total: t, since: now.addingTimeInterval(-ago))
    }
    let sample = [mk("Refactor billing module", "Editing invoice.py", .running, 3, 5, 754),
                  mk("Fix flaky CI tests", "Running command", .running, 0, 0, 95),
                  mk("Write release notes", "Done", .done, 4, 4, 70)]
    var many = sample
    for i in 0..<20 { many.append(mk("Task \(i)", "Reading file", .running, 0, 0, 30)) }
    let g1 = GaugeView(cfg: cfg); g1.title = "5H"; g1.fraction = 0.45; g1.pace = 0.62; g1.detail = "2h41m left"
    let g2 = GaugeView(cfg: cfg); g2.title = "7D"; g2.fraction = 0.93; g2.pace = 0.4; g2.detail = "resets Sat 4:00 AM"
    let t1 = TasksView(cfg: cfg); t1.update(sample); t1.phase = 1.3
    let t2 = TasksView(cfg: cfg); t2.update(many); t2.phase = 2.1
    let t3 = TasksView(cfg: cfg); t3.update([])
    let pv = PlanView(cfg: cfg); pv.label = "PRO"
    let pv2 = PlanView(cfg: cfg); pv2.label = "MAX 20x"
    let one = TasksView(cfg: cfg); one.update([sample[0]]); one.phase = 0.1
    let one2 = TasksView(cfg: cfg); one2.update([sample[0]]); one2.phase = 0.3
    let rows: [[NSView]] = [[pv, g1, g2, t1], [pv2, g1, g2, t2], [pv, g1, one, one2, t3]]
    let img = NSImage(size: NSSize(width: 1280, height: 3 * 46 + 8))
    img.lockFocus()
    NSColor.black.setFill(); NSRect(x: 0, y: 0, width: 1280, height: 200).fill()
    for (r, row) in rows.enumerated() {
        var x: CGFloat = 8
        let y = CGFloat(rows.count - 1 - r) * 46 + 10
        let bar = Icons.image(size: 22) { Icons.drawClose(in: $0, color: .white) }
        bar.draw(in: NSRect(x: x, y: y + 4, width: 22, height: 22)); x += 36
        for v in row {
            let size = v.intrinsicContentSize
            v.frame = NSRect(origin: .zero, size: size)
            if let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: rep)
                let im = NSImage(size: size); im.addRepresentation(rep)
                im.draw(in: NSRect(x: x, y: y, width: size.width, height: size.height))
            }
            x += size.width + 8
        }
    }
    img.unlockFocus()
    if let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
       let png = rep.representation(using: .png, properties: [:]) {
        try? png.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
    }
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
