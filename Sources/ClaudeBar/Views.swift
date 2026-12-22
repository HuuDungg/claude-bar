import AppKit

private func truncating(_ s: String, font: NSFont, color: NSColor) -> NSAttributedString {
    let p = NSMutableParagraphStyle()
    p.lineBreakMode = .byTruncatingTail
    return NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
}

private func clock(_ seconds: TimeInterval) -> String {
    let s = Int(max(0, seconds))
    if s < 60 { return "\(s)s" }
    if s < 3600 { return "\(s / 60)m" }
    return "\(s / 3600)h\(String(format: "%02d", (s % 3600) / 60))m"
}

/// Thanh đo dạng viên thuốc: nền tô theo %, trái là nhãn + %, phải là chi tiết.
final class GaugeView: NSView {
    var title = "5H"
    var detail = "--"
    var fraction = 0.0
    /// Tỉ lệ thời gian đã trôi qua của chu kỳ (0...1). Vạch trắng đánh dấu "nhịp chuẩn":
    /// thanh nằm trước vạch = đang dùng nhanh hơn nhịp, nằm sau vạch = còn dư.
    var pace: Double?
    /// false khi số liệu chỉ là ước tính: không chấm badge.
    var judged = true
    /// Chỉ chu kỳ 7 ngày mới tính "xài chưa hết" là kém hiệu quả.
    var flagsUnder = false
    var cfg: Config

    var isFast: Bool { verdict?.label == "FAST" }

    /// Dự báo lúc reset = % đã dùng / % thời gian đã trôi.
    private var verdict: (label: String, color: NSColor)? {
        if judged && fraction >= 1 { return ("FAST", cfg.danger) }
        // Đầu chu kỳ (< 10%) dự báo nhảy lung tung nên chưa chấm.
        guard judged, let p = pace, p >= 0.1 else { return nil }
        let projected = fraction / p
        if projected > 1.05 { return ("FAST", cfg.danger) }
        if flagsUnder && projected < 0.75 { return ("UNDER", cfg.warn) }
        return ("PACE", cfg.doneColor)
    }
    var onTap: (() -> Void)?

    init(cfg: Config) {
        self.cfg = cfg
        super.init(frame: .zero)
        addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(tapped)))
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func tapped() { onTap?() }
    override var intrinsicContentSize: NSSize { NSSize(width: cfg.gaugeWidth, height: 30) }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        // Thanh thấp hơn khung 30pt để vạch nhịp chuẩn có chỗ nhô lên/xuống.
        let bar = NSRect(x: 0, y: 3, width: b.width, height: b.height - 6)
        let shape = NSBezierPath(roundedRect: bar, xRadius: cfg.cornerRadius, yRadius: cfg.cornerRadius)
        cfg.background.setFill()
        shape.fill()

        let tint = cfg.tint(for: fraction)
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        tint.withAlphaComponent(0.34).setFill()
        NSRect(x: 0, y: bar.minY, width: b.width * CGFloat(min(1, max(0, fraction))), height: bar.height).fill()
        NSGraphicsContext.restoreGraphicsState()

        if let p = pace {
            let x = min(b.width - 2, max(1, b.width * CGFloat(p)))
            let tick = NSRect(x: x - 1, y: 1, width: 2, height: b.height - 2)
            NSColor.white.setFill()
            NSBezierPath(roundedRect: tick, xRadius: 1, yRadius: 1).fill()
        }

        let left = NSMutableAttributedString(
            string: title + "  ",
            attributes: [.font: NSFont.systemFont(ofSize: cfg.fontSize - 2, weight: .bold), .foregroundColor: tint])
        left.append(NSAttributedString(
            string: "\(Int((fraction * 100).rounded()))%",
            attributes: [.font: serifFont(cfg.fontSize + 3, .semibold), .foregroundColor: cfg.text]))
        let right = NSAttributedString(
            string: detail,
            attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: cfg.fontSize - 2, weight: .medium),
                         .foregroundColor: cfg.muted])
        let ls = left.size(), rs = right.size()
        left.draw(at: NSPoint(x: 10, y: (b.height - ls.height) / 2))
        guard let badge = verdict else {
            right.draw(at: NSPoint(x: b.width - rs.width - 10, y: (b.height - rs.height) / 2))
            return
        }
        // Có badge: badge nằm góc trên phải, đếm ngược lùi xuống dưới.
        right.draw(at: NSPoint(x: b.width - rs.width - 8, y: 3))
        let tag = NSAttributedString(
            string: badge.label,
            attributes: [.font: NSFont.systemFont(ofSize: 8, weight: .heavy),
                         .foregroundColor: NSColor.black.withAlphaComponent(0.85), .kern: 0.5])
        let ts = tag.size()
        let pill = NSRect(x: b.width - ts.width - 12, y: b.height - 12, width: ts.width + 10, height: 12)
        badge.color.setFill()
        NSBezierPath(roundedRect: pill, xRadius: 4, yRadius: 4).fill()
        tag.draw(at: NSPoint(x: pill.minX + 5, y: pill.minY + (pill.height - ts.height) / 2))
    }
}

/// Ô tên gói (PRO / MAX 5x ...) với hoa tia Claude nhỏ.
final class PlanView: NSView {
    var cfg: Config
    var phase = 0.0
    var label = "PLAN" { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }

    init(cfg: Config) {
        self.cfg = cfg
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }

    private var text: NSAttributedString {
        NSAttributedString(string: label, attributes: [
            .font: NSFont.systemFont(ofSize: cfg.fontSize - 1, weight: .bold),
            .foregroundColor: cfg.text, .kern: 0.8])
    }
    override var intrinsicContentSize: NSSize { NSSize(width: 10 + 16 + 6 + text.size().width + 12, height: 30) }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        cfg.background.setFill()
        NSBezierPath(roundedRect: b, xRadius: cfg.cornerRadius, yRadius: cfg.cornerRadius).fill()
        Icons.drawBurst(in: NSRect(x: 10, y: 7, width: 16, height: 16), color: cfg.accent, phase: phase, active: true)
        let t = text
        t.draw(at: NSPoint(x: 32, y: (b.height - t.size().height) / 2))
    }
}

/// Thẻ tên người dùng: icon người + chữ (đặt ở config: "userTag").
final class TagView: NSView {
    var cfg: Config
    init(cfg: Config) {
        self.cfg = cfg
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }

    private var text: NSAttributedString {
        NSAttributedString(string: cfg.userTag, attributes: [
            .font: NSFont.systemFont(ofSize: cfg.fontSize - 1, weight: .bold),
            .foregroundColor: cfg.text, .kern: 0.8])
    }

    private var image: NSImage? {
        cfg.tagIcon == "image" ? NSImage(contentsOfFile: (cfg.tagImage as NSString).expandingTildeInPath) : nil
    }
    /// Khung icon: ảnh giữ đúng tỉ lệ, cao 24pt; icon vector vuông 16pt.
    private var iconSize: NSSize {
        if let im = image, im.size.height > 0 { return NSSize(width: 24 * im.size.width / im.size.height, height: 24) }
        return NSSize(width: 16, height: 16)
    }
    override var intrinsicContentSize: NSSize { NSSize(width: 10 + iconSize.width + 7 + text.size().width + 12, height: 30) }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        cfg.background.setFill()
        NSBezierPath(roundedRect: b, xRadius: cfg.cornerRadius, yRadius: cfg.cornerRadius).fill()
        let sz = iconSize
        let r = NSRect(x: 10, y: (b.height - sz.height) / 2, width: sz.width, height: sz.height)
        if let im = image { Icons.drawTinted(im, in: r, color: cfg.accent) }
        else { switch cfg.tagIcon {
        case "terminal": Icons.drawTerminal(in: r, color: cfg.accent)
        case "user": Icons.drawUser(in: r, color: cfg.accent)
        default: Icons.drawShield(in: r, color: cfg.accent, hole: cfg.background)
        } }
        let t = text
        t.draw(at: NSPoint(x: 10 + sz.width + 7, y: (b.height - t.size().height) / 2))
    }
}

/// Thẻ task đang xem (con Claude pixel, tên, bước hiện tại, tiến độ) + bộ đếm "1/3".
/// Nhiều task thì thẻ tự xoay vòng, chạm để chuyển ngay. Độ rộng khớp nội dung, không chừa khoảng trống thừa.
final class TasksView: NSView {
    var cfg: Config
    var phase = 0.0
    private(set) var tasks: [TaskInfo] = []
    private var focus = 0
    private var lastRotate = Date()
    private var cardW: CGFloat = 150
    private var rightW: CGFloat = 0
    private var counterW: CGFloat = 0

    init(cfg: Config) {
        self.cfg = cfg
        super.init(frame: .zero)
        addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(nextTask)))
    }
    required init?(coder: NSCoder) { fatalError() }

    private var nameFont: NSFont { serifFont(cfg.fontSize + 1, .semibold) }
    private var subFont: NSFont { NSFont.systemFont(ofSize: cfg.fontSize - 2.5) }

    func update(_ new: [TaskInfo]) {
        let focusedID = tasks.indices.contains(focus) ? tasks[focus].id : nil
        tasks = new
        focus = focusedID.flatMap { id in tasks.firstIndex { $0.id == id } } ?? 0
        measure()
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    private func measure() {
        guard !tasks.isEmpty else { cardW = 150; rightW = 0; counterW = 0; return }
        var widest: CGFloat = 0
        for t in tasks {
            let n = NSAttributedString(string: t.name, attributes: [.font: nameFont]).size().width
            let sub = t.state == .done ? "Done 99m ago" : t.step
            let st = NSAttributedString(string: sub, attributes: [.font: subFont]).size().width
            widest = max(widest, n, st)
        }
        rightW = tasks.contains { $0.total > 0 } ? 46 : 32
        let natural = 10 + 24 + 8 + widest + 10 + rightW + 10
        cardW = min(cfg.taskWidth, natural)
        counterW = tasks.count > 1 ? 40 : 0
    }

    @objc func nextTask() {
        guard tasks.count > 1 else { return }
        focus = (focus + 1) % tasks.count
        lastRotate = Date()
        needsDisplay = true
    }

    func tick() {
        if tasks.count > 1, Date().timeIntervalSince(lastRotate) >= cfg.rotateSeconds { nextTask() }
        needsDisplay = true
    }

    override var intrinsicContentSize: NSSize { NSSize(width: cardW + counterW, height: 30) }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        cfg.background.setFill()
        NSBezierPath(roundedRect: b, xRadius: cfg.cornerRadius, yRadius: cfg.cornerRadius).fill()

        let icon = NSRect(x: 10, y: 7, width: 24, height: 16)
        guard !tasks.isEmpty else {
            Icons.drawClawd(in: icon, color: cfg.muted.withAlphaComponent(0.7), eye: cfg.background, phase: 0, active: false)
            truncating("No active tasks", font: NSFont.systemFont(ofSize: cfg.fontSize), color: cfg.muted)
                .draw(in: NSRect(x: 42, y: 7, width: b.width - 50, height: 16))
            return
        }

        let t = tasks[min(focus, tasks.count - 1)]
        let now = Date()
        switch t.state {
        case .running: Icons.drawClawd(in: icon, color: cfg.accent, eye: cfg.background, phase: phase, active: true)
        case .done: Icons.drawCheck(in: NSRect(x: 14, y: 5, width: 20, height: 20), color: cfg.doneColor)
        }

        let textX: CGFloat = 42
        let textW = cardW - textX - rightW - 14
        truncating(t.name, font: nameFont, color: cfg.text).draw(in: NSRect(x: textX, y: 14, width: textW, height: 15))
        let sub = t.state == .done ? "Done \(clock(now.timeIntervalSince(t.since))) ago" : t.step
        truncating(sub, font: subFont, color: t.state == .done ? cfg.doneColor : cfg.muted)
            .draw(in: NSRect(x: textX, y: 2, width: textW, height: 13))

        // Phải: tiến độ n/m + thanh nếu có todo, không thì thời gian đã chạy.
        let rx = cardW - rightW - 10
        if t.total > 0 {
            let label = NSAttributedString(string: "\(t.done)/\(t.total)", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: cfg.fontSize - 1, weight: .semibold),
                .foregroundColor: cfg.text])
            label.draw(at: NSPoint(x: rx + rightW - label.size().width, y: 12))
            let track = NSRect(x: rx, y: 6, width: rightW, height: 3)
            cfg.muted.withAlphaComponent(0.3).setFill()
            NSBezierPath(roundedRect: track, xRadius: 1.5, yRadius: 1.5).fill()
            (t.state == .done ? cfg.doneColor : cfg.accent).setFill()
            let frac = CGFloat(t.done) / CGFloat(max(1, t.total))
            NSBezierPath(roundedRect: NSRect(x: track.minX, y: track.minY, width: track.width * frac, height: 3),
                         xRadius: 1.5, yRadius: 1.5).fill()
        } else if t.state == .running {
            let label = NSAttributedString(string: clock(now.timeIntervalSince(t.since)), attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: cfg.fontSize - 1, weight: .medium),
                .foregroundColor: cfg.muted])
            label.draw(at: NSPoint(x: rx + rightW - label.size().width, y: (b.height - label.size().height) / 2))
        }

        guard tasks.count > 1 else { return }
        let divider = NSBezierPath()
        divider.move(to: NSPoint(x: cardW, y: 7)); divider.line(to: NSPoint(x: cardW, y: 23))
        cfg.muted.withAlphaComponent(0.35).setStroke()
        divider.lineWidth = 1
        divider.stroke()
        let c = NSMutableAttributedString(string: "\(min(focus, tasks.count - 1) + 1)", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: cfg.fontSize, weight: .semibold), .foregroundColor: cfg.text])
        c.append(NSAttributedString(string: "/\(tasks.count)", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: cfg.fontSize, weight: .regular), .foregroundColor: cfg.muted]))
        c.draw(at: NSPoint(x: cardW + (counterW - c.size().width) / 2, y: (b.height - c.size().height) / 2))
    }
}
