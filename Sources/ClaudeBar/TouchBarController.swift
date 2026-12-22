import AppKit
import CTouchBar

private extension NSTouchBarItem.Identifier {
    static let tray = NSTouchBarItem.Identifier("claude-bar.tray")
    static func seg(_ s: String) -> NSTouchBarItem.Identifier { .init("claude-bar.\(s)") }
}

/// Quản lý Touch Bar: nút nhỏ ở control strip (luôn hiện) + thanh đầy đủ bật/tắt khi bấm.
final class TouchBarController: NSObject, NSTouchBarDelegate {
    private var cfg: Config
    private let bar = NSTouchBar()
    private var items: [NSTouchBarItem.Identifier: NSTouchBarItem] = [:]
    private var gauge5h: GaugeView?
    private var gauge7d: GaugeView?
    private var tasksView: TasksView?
    private var planView: PlanView?
    private var tagView: TagView?
    private let pet = PetView(folder: PetView.folder)
    private var doneIDs: Set<String>?
    var onAnimate: ((Double, Bool) -> Void)?
    private let trayButton = NSButton()
    private var animTimer: Timer?
    private(set) var expanded = false
    private var snapshot = Snapshot()
    private var quota: Quota?
    private var plan: String?
    private var tasks: [TaskInfo] = []

    init(cfg: Config) {
        self.cfg = cfg
        super.init()
        _ = CBLoadPrivateAPI()
        trayButton.bezelStyle = .rounded
        trayButton.target = self
        trayButton.action = #selector(toggle)
        trayButton.imagePosition = .imageLeft
        trayButton.font = serifFont(14, .semibold)
        let tray = NSCustomTouchBarItem(identifier: .tray)
        tray.view = trayButton
        CBAddTrayItem(tray)
        CBSetTrayPresence(NSTouchBarItem.Identifier.tray.rawValue, true)
        build()
        updateTray(phase: 0)
        // Hoạt ảnh ~10 khung/giây, chỉ vẽ lại khi có gì đang chạy.
        animTimer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.animate() }
        RunLoop.main.add(animTimer!, forMode: .common)
    }

    private func build() {
        items.removeAll()
        gauge5h = nil; gauge7d = nil; tasksView = nil; planView = nil; tagView = nil
        var ids: [NSTouchBarItem.Identifier] = []

        let close = NSButton(image: Icons.image(size: 22) { Icons.drawClose(in: $0, color: .white) },
                             target: self, action: #selector(toggle))
        close.bezelStyle = .rounded
        let closeItem = NSCustomTouchBarItem(identifier: .seg("close"))
        closeItem.view = close
        items[closeItem.identifier] = closeItem
        ids.append(closeItem.identifier)

        for s in cfg.segments {
            if s == "flex" { ids.append(.flexibleSpace); continue }
            let item = NSCustomTouchBarItem(identifier: .seg(s))
            switch s {
            case "5h", "7d":
                let g = GaugeView(cfg: cfg)
                g.title = s.uppercased()
                g.flagsUnder = s == "7d"
                g.onTap = { NSWorkspace.shared.open(URL(string: "https://claude.ai/settings/usage")!) }
                item.view = g
                if s == "5h" { gauge5h = g } else { gauge7d = g }
            case "plan":
                let p = PlanView(cfg: cfg)
                item.view = p
                planView = p
            case "tag":
                let g = TagView(cfg: cfg)
                item.view = g
                tagView = g
            case "tasks":
                let t = TasksView(cfg: cfg)
                t.update(tasks)
                item.view = t
                tasksView = t
            default: continue
            }
            items[item.identifier] = item
            ids.append(item.identifier)
        }
        if let pet {
            let item = NSCustomTouchBarItem(identifier: .seg("pet"))
            item.view = pet
            items[item.identifier] = item
            ids.insert(item.identifier, at: ids.firstIndex(of: .flexibleSpace) ?? ids.count)
        }
        bar.delegate = self
        bar.defaultItemIdentifiers = ids
        render()
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        items[identifier]
    }

    func apply(config: Config) {
        let changed = config.segments != cfg.segments
        cfg = config
        if changed { build() }
        gauge5h?.cfg = config; gauge7d?.cfg = config; tasksView?.cfg = config; planView?.cfg = config; tagView?.cfg = config; tagView?.needsDisplay = true; tagView?.invalidateIntrinsicContentSize()
        render()
    }

    func update(snapshot: Snapshot, quota: Quota?, plan: String?, tasks: [TaskInfo]) {
        if let plan { self.plan = plan }
        self.snapshot = snapshot
        self.quota = quota
        self.tasks = tasks
        tasksView?.update(tasks)
        let done = Set(tasks.filter { $0.state == .done }.map(\.id))
        if let doneIDs, !done.subtracting(doneIDs).isEmpty { pet?.celebrate() }
        doneIDs = done
        render()
        updateTray(phase: CACurrentMediaTime())
        onAnimate?(CACurrentMediaTime(), tasks.contains { $0.state == .running })
    }

    /// Gọi mỗi giây: xoay thẻ task, cập nhật đếm ngược.
    func tick() {
        tasksView?.tick()
        gauge5h?.detail = detail5h()
        gauge5h?.pace = elapsed(until: quota?.fiveHourReset ?? snapshot.block?.end, window: 5 * 3600)
        gauge5h?.needsDisplay = true
    }

    private func animate() {
        let phase = CACurrentMediaTime()
        planView?.phase = phase
        planView?.needsDisplay = true      // hoa tia ở ô gói luôn chuyển động
        let running = tasks.contains { $0.state == .running }
        if let pet, expanded {
            pet.working = running
            pet.panicking = gauge5h?.isFast == true || gauge7d?.isFast == true
            pet.fill(upTo: [planView, tagView].compactMap { $0 })
            pet.step(phase)
        }
        guard running else { return }
        if let v = tasksView { v.phase = phase; v.needsDisplay = true }
        updateTray(phase: phase)
        onAnimate?(phase, true)
    }

    private func updateTray(phase: Double) {
        let running = tasks.filter { $0.state == .running }.count
        let pct = Int((fraction5h() * 100).rounded())
        trayButton.image = Icons.clawdImage(phase: phase, active: running > 0, color: cfg.accent)
        trayButton.title = running > 0 ? "\(pct)%  \(running) running" : "\(pct)%"
    }

    /// Ưu tiên % thật từ API; mất mạng/khoá thì rơi về ước tính từ transcript.
    /// Phần trăm thời gian đã trôi qua của chu kỳ kết thúc lúc `end`.
    private func elapsed(until end: Date?, window: TimeInterval) -> Double? {
        guard let end else { return nil }
        return min(1, max(0, 1 - end.timeIntervalSinceNow / window))
    }

    private func fraction5h() -> Double {
        if let q = quota { return min(1, q.fiveHour / 100) }
        return min(1, (snapshot.block?.cost ?? 0) / cfg.limit5h)
    }

    private func fraction7d() -> Double {
        if let q = quota { return min(1, q.sevenDay / 100) }
        return min(1, snapshot.cost7d / cfg.limit7d)
    }

    private func detail5h() -> String {
        guard let end = quota?.fiveHourReset ?? snapshot.block?.end else { return "No active session" }
        let left = max(0, end.timeIntervalSinceNow)
        let h = Int(left) / 3600, m = (Int(left) % 3600) / 60
        let t = h > 0 ? "\(h)h\(String(format: "%02d", m))m" : "\(m)m"
        return quota == nil ? "est.  \(t) left" : "\(t) left"
    }

    private func render() {
        if let p = plan { planView?.label = p }
if let g = gauge5h {
            g.fraction = fraction5h(); g.detail = detail5h()
            g.judged = quota != nil
            g.pace = elapsed(until: quota?.fiveHourReset ?? snapshot.block?.end, window: 5 * 3600)
            g.needsDisplay = true
        }
        if let g = gauge7d {
            g.fraction = fraction7d()
            g.pace = elapsed(until: quota?.sevenDayReset, window: 7 * 86400)
            if let q = quota {
                let f = DateFormatter()
                f.dateFormat = "EEE h:mm a"
                g.detail = "resets " + f.string(from: q.sevenDayReset)
            } else { g.detail = "est.  last 7 days" }
            g.needsDisplay = true
        }
    }

    @objc func toggle() { setExpanded(!expanded) }

    /// Đang mở thì đóng rồi mở lại để giành lại quyền hiển thị nếu app khác đè lên.
    func reassert() {
        guard expanded else { return }
        CBDismissModal(bar)
        CBPresentModal(bar, NSTouchBarItem.Identifier.tray.rawValue)
    }

    func setExpanded(_ on: Bool) {
        guard on != expanded else { return }
        expanded = on
        if on { CBPresentModal(bar, NSTouchBarItem.Identifier.tray.rawValue) } else { CBDismissModal(bar) }
    }
}
