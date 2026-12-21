import AppKit

/// Toàn bộ icon vẽ bằng đường vector, không dùng emoji hay ký tự đặc biệt.
enum Icons {
    // Độ dài tia lệch nhau để ra dáng hoa tia của Claude.
    private static let rays: [CGFloat] = [1, 0.6, 0.9, 0.56, 0.98, 0.64, 0.92, 0.58, 1, 0.62, 0.86, 0.58]

    // Bản đậm cho menu bar (icon nhỏ, cần tia ít và dày).
    private static let boldRays: [CGFloat] = [1, 0.6, 0.88, 0.68, 1, 0.58, 0.92, 0.66, 0.98, 0.6, 0.86, 0.7]

    private static func point(_ c: NSPoint, _ angle: Double, _ r: CGFloat) -> NSPoint {
        NSPoint(x: c.x + CGFloat(cos(angle)) * r, y: c.y + CGFloat(sin(angle)) * r)
    }

    /// Hoa tia Claude. `active` = xoay chậm và các tia co giãn như đang thở.
    static func drawBurst(in rect: NSRect, color: NSColor, phase: Double, active: Bool, bold: Bool = false) {
        let rays = bold ? boldRays : Icons.rays
        let c = NSPoint(x: rect.midX, y: rect.midY)
        let lineFactor: CGFloat = bold ? 0.22 : 0.19
        let full = min(rect.width, rect.height) / 2
        let radius = full / (1 + lineFactor / 2)   // chừa chỗ cho đầu tròn, không bị cắt mép
        color.setStroke()
        let rotation = active ? phase * 0.9 : 0
        for (i, base) in rays.enumerated() {
            let angle = rotation + Double(i) * 2 * Double.pi / Double(rays.count)
            var length = base
            if active { length *= CGFloat(0.84 + 0.16 * sin(phase * 3.2 + Double(i) * 0.9)) }
            let p = NSBezierPath()
            p.lineWidth = radius * lineFactor
            p.lineCapStyle = .round
            p.move(to: point(c, angle, radius * 0.08))
            p.line(to: point(c, angle, radius * length))
            p.stroke()
        }
    }

    /// Khiên có lỗ khóa (bảo mật). `hole` là màu nền để khoét lỗ khóa.
    static func drawShield(in rect: NSRect, color: NSColor, hole: NSColor) {
        func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y) }
        let s = NSBezierPath()
        s.move(to: p(0.5, 1.0))
        s.line(to: p(0.92, 0.86)); s.line(to: p(0.92, 0.52))
        s.curve(to: p(0.5, 0.0), controlPoint1: p(0.92, 0.22), controlPoint2: p(0.7, 0.08))
        s.curve(to: p(0.08, 0.52), controlPoint1: p(0.3, 0.08), controlPoint2: p(0.08, 0.22))
        s.line(to: p(0.08, 0.86))
        s.close()
        color.setFill(); s.fill()
        hole.setFill()
        let d = rect.width * 0.24
        NSBezierPath(ovalIn: NSRect(x: rect.midX - d / 2, y: rect.minY + rect.height * 0.48, width: d, height: d)).fill()
        let k = NSBezierPath()
        k.move(to: p(0.45, 0.54)); k.line(to: p(0.55, 0.54)); k.line(to: p(0.61, 0.24)); k.line(to: p(0.39, 0.24)); k.close()
        k.fill()
    }

    /// Vẽ ảnh PNG có kênh alpha, tô một màu duy nhất (dùng cho icon ảnh tuỳ chọn).
    static func drawTinted(_ img: NSImage, in rect: NSRect, color: NSColor) {
        let tinted = NSImage(size: rect.size, flipped: false) { r in
            img.draw(in: r)
            color.set()
            r.fill(using: .sourceAtop)
            return true
        }
        tinted.draw(in: rect)
    }

    /// Dấu nhắc terminal ">_".
    static func drawTerminal(in rect: NSRect, color: NSColor) {
        func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y) }
        let a = NSBezierPath()
        a.lineWidth = rect.width * 0.14
        a.lineCapStyle = .round; a.lineJoinStyle = .round
        a.move(to: p(0.12, 0.76)); a.line(to: p(0.46, 0.5)); a.line(to: p(0.12, 0.24))
        a.move(to: p(0.54, 0.2)); a.line(to: p(0.9, 0.2))
        color.setStroke(); a.stroke()
    }

    /// Icon người: đầu tròn + vai.
    static func drawUser(in rect: NSRect, color: NSColor) {
        color.setFill()
        let d = rect.width * 0.38
        NSBezierPath(ovalIn: NSRect(x: rect.midX - d / 2, y: rect.minY + rect.height * 0.56, width: d, height: d)).fill()
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * 0.46)).addClip()
        NSBezierPath(ovalIn: NSRect(x: rect.minX + rect.width * 0.1, y: rect.minY - rect.height * 0.2,
                                    width: rect.width * 0.8, height: rect.height * 0.66)).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    static func drawCheck(in rect: NSRect, color: NSColor) {
        let p = NSBezierPath()
        p.lineWidth = rect.width * 0.14
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y) }
        p.move(to: pt(0.16, 0.5))
        p.line(to: pt(0.4, 0.26))
        p.line(to: pt(0.84, 0.74))
        color.setStroke()
        p.stroke()
    }

    static func drawClose(in rect: NSRect, color: NSColor) {
        let p = NSBezierPath()
        p.lineWidth = rect.width * 0.13
        p.lineCapStyle = .round
        let i = rect.insetBy(dx: rect.width * 0.22, dy: rect.height * 0.22)
        p.move(to: NSPoint(x: i.minX, y: i.minY)); p.line(to: NSPoint(x: i.maxX, y: i.maxY))
        p.move(to: NSPoint(x: i.minX, y: i.maxY)); p.line(to: NSPoint(x: i.maxX, y: i.minY))
        color.setStroke()
        p.stroke()
    }

    static func image(size: CGFloat, template: Bool = false, _ draw: @escaping (NSRect) -> Void) -> NSImage {
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { r in draw(r); return true }
        img.isTemplate = template
        return img
    }

    /// Con Claude pixel (lưới 16x10): thân, 2 mắt, 2 tay, 4 chân.
    /// active = nhảy nhẹ, vẫy tay, chân bước, thỉnh thoảng chớp mắt. `eye` nil = đục lỗ trong suốt (dùng cho icon ảnh).
    static func drawClawd(in rect: NSRect, color: NSColor, eye: NSColor?, phase: Double, active: Bool) {
        let cols: CGFloat = 16, rows: CGFloat = 10
        var cell = min(rect.width / cols, rect.height / rows)
        cell = max(0.5, (cell * 2).rounded(.down) / 2)          // bám lưới 0.5pt cho nét sắc
        let w = cols * cell, h = rows * cell
        let frame = active ? Int(phase * 4) % 2 : 0
        let ox = rect.midX - w / 2
        let oy = rect.midY - h / 2 + (active ? (frame == 1 ? 0.5 : -0.5) * cell : 0)   // nhảy 1 ô

        func r(_ c: CGFloat, _ row: CGFloat, _ cw: CGFloat, _ rh: CGFloat) -> NSRect {
            NSRect(x: ox + c * cell, y: oy + h - (row + rh) * cell, width: cw * cell, height: rh * cell)
        }
        let body = NSBezierPath()
        body.append(NSBezierPath(rect: r(2, 0, 12, 8)))
        // Tay: frame 1 tay trái giơ lên, tay phải hạ xuống.
        body.append(NSBezierPath(rect: r(0, frame == 0 ? 3 : 4, 2.1, 2)))
        body.append(NSBezierPath(rect: r(13.9, frame == 1 ? 3 : 4, 2.1, 2)))
        // Chân: frame 1 các chân dịch vào trong như đang bước.
        let legs: [CGFloat] = frame == 1 ? [4, 6, 9, 11] : [3, 5, 10, 12]
        for c in legs { body.append(NSBezierPath(rect: r(c, 7.9, 1, 2.1))) }
        color.setFill()
        body.fill()

        let blink = active && phase.truncatingRemainder(dividingBy: 3.4) < 0.14
        for c in [CGFloat(4), 11] {
            let e = blink ? r(c, 3, 1, 1) : r(c, 2, 1, 2)
            if let eye = eye {
                eye.setFill(); e.fill()
            } else if let ctx = NSGraphicsContext.current {
                ctx.saveGraphicsState()
                ctx.compositingOperation = .clear
                e.fill()
                ctx.restoreGraphicsState()
            }
        }
    }

    static func clawdImage(phase: Double, active: Bool, color: NSColor, template: Bool = false) -> NSImage {
        let img = NSImage(size: NSSize(width: 24, height: 16), flipped: false) { r in
            drawClawd(in: r, color: color, eye: nil, phase: phase, active: active)
            return true
        }
        img.isTemplate = template
        return img
    }

    /// Icon app: ô vuông bo góc kiểu macOS, nền xám ấm, con Claude pixel màu cam ở giữa.
    static func appIconPNG(px: Int) -> Data? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

        let s = CGFloat(px)
        let inset = s * 0.098
        let tile = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
        let path = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
        shadow.shadowBlurRadius = s * 0.02
        shadow.shadowOffset = NSSize(width: 0, height: -s * 0.012)
        shadow.set()
        NSColor(hex: "#2B2A28").setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGradient(starting: NSColor(hex: "#35332F"), ending: NSColor(hex: "#242321"))?.draw(in: path, angle: -90)

        let box = tile.insetBy(dx: tile.width * 0.15, dy: tile.height * 0.15)
        drawClawd(in: box, color: NSColor(hex: "#D97757"), eye: NSColor(hex: "#2B2A28"), phase: 0, active: false)
        return rep.representation(using: .png, properties: [:])
    }
}
