import AppKit

/// Thú cưng đi lại trên Touch Bar. Đọc khung hình kiểu shimeji (shime1.png …) từ
/// ~/.config/claude-bar/pet/ — thư mục trống thì không hiện gì. Ảnh không nằm trong repo.
final class PetView: NSView {
    static let folder = ("~/.config/claude-bar/pet" as NSString).expandingTildeInPath
    private static let side: CGFloat = 30

    private let frames: [Int: CGImage]
    private var current = 1
    private var x: CGFloat = 0
    private var direction: CGFloat = 1
    private var sleeping = false
    /// Ảnh shimeji quay mặt sang trái, đi sang phải thì phải lật.
    private var mirrored = false
    private lazy var widthConstraint = widthAnchor.constraint(equalToConstant: Self.side)

    private var rightEdge: CGFloat = 0
    private var placed = false
    /// Giữa khoảng trống nhìn thấy (vùng này chừa bên phải nhiều hơn bên trái ~20pt nên bù thêm).
    private var home: CGFloat { min(range, range / 2 + 10) }

    /// Kéo vùng đi lại ra gần cụm ô bên phải. Tính từ mép phải của thanh trừ đi cỡ "tự nhiên" của cụm đó,
    /// không dựa vào vị trí hiện tại của chúng (vị trí ấy bị chính vùng này đẩy đi, gây rung và chồng ô).
    func fill(upTo neighbors: [NSView]) {
        guard window != nil, let last = neighbors.last, last.window === window else { return }
        rightEdge = max(rightEdge, last.convert(last.bounds, to: nil).maxX)
        let taken = neighbors.reduce(CGFloat(0)) { $0 + $1.intrinsicContentSize.width + 8 }
        // Chừa dư 16pt cho chỗ đệm co giãn.
        let gap = rightEdge - taken - convert(bounds, to: nil).minX - 16
        let target = max(Self.side, gap.rounded(.down))
        if abs(target - widthConstraint.constant) >= 2 { widthConstraint.constant = target }
    }

    private var happyUntil = 0.0
    private var tappedUntil = 0.0
    private var dragging = false
    /// Vừa được thả xuống đâu thì ngồi yên ở đó một lúc rồi mới đi tiếp.
    private var stayUntil = 0.0

    var working = false
    var panicking = false

    /// Trả về nil nếu chưa có ảnh.
    init?(folder: String = PetView.folder) {
        var loaded: [Int: CGImage] = [:]
        for n in [1, 2, 3, 5, 6, 7, 8, 11, 20, 21, 28, 29, 31, 32, 33, 35, 37] {
            // Thu nhỏ một lần khi nạp (2x cho Retina) để mỗi lần vẽ không phải xử lý ảnh lớn.
            guard let big = NSImage(contentsOfFile: "\(folder)/shime\(n).png") else { continue }
            var rect = NSRect(x: 0, y: 0, width: Self.side * 2, height: Self.side * 2)
            guard let cg = big.cgImage(forProposedRect: &rect, context: nil, hints: nil),
                  let ctx = CGContext(data: nil, width: Int(rect.width), height: Int(rect.height), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: Self.side * 2, height: Self.side * 2))
            loaded[n] = ctx.makeImage()
        }
        guard loaded[1] != nil else { return nil }
        frames = loaded
        super.init(frame: .zero)
        addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(tapped)))
        let pan = NSPanGestureRecognizer(target: self, action: #selector(dragged))
        pan.allowedTouchTypes = .direct
        addGestureRecognizer(pan)
        // Bề rộng do TouchBarController đo theo chỗ trống thật. Ưu tiên thấp hơn các ô khác
        // nên khi thẻ task dài ra, vùng này co lại trước.
        translatesAutoresizingMaskIntoConstraints = false
        widthConstraint.priority = NSLayoutConstraint.Priority(700)
        NSLayoutConstraint.activate([widthConstraint, widthAnchor.constraint(greaterThanOrEqualToConstant: Self.side),
                                     heightAnchor.constraint(equalToConstant: 30)])
    }
    required init?(coder: NSCoder) { fatalError() }

    private var range: CGFloat { max(0, bounds.width - Self.side) }

    @objc private func tapped() { tappedUntil = CACurrentMediaTime() + 1.6 }

    @objc private func dragged(_ g: NSPanGestureRecognizer) {
        dragging = g.state == .began || g.state == .changed
        x = min(range, max(0, g.location(in: self).x - Self.side / 2))
        if !dragging { stayUntil = CACurrentMediaTime() + 30 }
        step(CACurrentMediaTime())
        needsDisplay = true
    }

    /// Một task vừa xong: thả tim vài giây.
    func celebrate() { happyUntil = CACurrentMediaTime() + 5 }

    /// Gọi ~10 lần/giây. Ưu tiên: chạm > task xong > xài quá nhanh > đang làm > rảnh.
    func step(_ t: Double) {
        let old = (current, x, sleeping)
        let oldMirrored = mirrored
        mirrored = false
        func pick(_ list: [Int], fps: Double) -> Int { list[Int(t * fps) % list.count] }
        // Lần đầu có chỗ rộng thì xuất hiện ngay ở giữa.
        if !placed && range > 0 { x = home; placed = true }
        func walk(_ speed: CGFloat, within reach: CGFloat) {
            let low = max(0, home - reach), high = min(range, home + reach)
            if x >= high { direction = -1 }
            if x <= low { direction = 1 }
            x = min(range, max(0, x + direction * speed))
            mirrored = direction > 0
        }
        /// Đang lệch khỏi giữa (vừa bị kéo đi, hoặc khoảng trống đổi cỡ) thì đi bộ về trước.
        func goHome() -> Bool {
            guard abs(x - home) > 1 else { return false }
            direction = home > x ? 1 : -1
            x += direction * min(1, abs(home - x))
            mirrored = direction > 0
            current = pick([1, 2, 1, 3], fps: 4)
            return true
        }
        sleeping = false
        if dragging { current = pick([5, 6], fps: 4) }
        else if t < tappedUntil { current = pick([37, 35], fps: 3) }
        else if t < happyUntil { current = pick([28, 29], fps: 2) }
        else if panicking { current = pick([7, 8], fps: 6); if t >= stayUntil { walk(4, within: range) } }
        else if working { if t < stayUntil || !goHome() { current = pick([31, 32, 33], fps: 1.5) } }
        else if t < stayUntil { current = 11 }
        else {
            // Chu kỳ rảnh 60s: đi dạo 20s, ngồi 10s, chui hộp ngủ 30s.
            let idle = t.truncatingRemainder(dividingBy: 60)
            if idle < 20 { current = pick([1, 2, 1, 3], fps: 4); walk(0.6, within: 36) }
            else if goHome() {}
            else if idle < 30 { current = 11 }
            else { current = pick([20, 21], fps: 0.8); sleeping = true }
        }
        if old != (current, x, sleeping) || oldMirrored != mirrored { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let image = frames[current] ?? frames[1] else { return }
        let px = min(x, range).rounded()
        ctx.saveGState()
        if mirrored {
            ctx.translateBy(x: px * 2 + Self.side, y: 0)
            ctx.scaleBy(x: -1, y: 1)
        }
        ctx.draw(image, in: CGRect(x: px, y: 0, width: Self.side, height: Self.side))
        ctx.restoreGState()
        if sleeping {
            NSAttributedString(string: "Zzz", attributes: [
                .font: NSFont.systemFont(ofSize: 10, weight: .bold),
                .foregroundColor: NSColor(white: 1, alpha: 0.6)])
                .draw(at: NSPoint(x: px + Self.side + 24 <= bounds.width ? px + Self.side + 3 : max(0, px - 20), y: 14))
        }
    }
}
