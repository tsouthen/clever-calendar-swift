import AppKit

/// Draws the app icon: a calendar page with a blue header, in the macOS icon grid
/// (824 × 824 body with rounded corners on a 1024 canvas, with a soft shadow).
///
/// - Without a date (the static icon in Finder and Launchpad): colored event bars, for several
///   calendars shown together.
/// - With a date (the Dock icon while running): the weekday in the header and the day number.
///
/// Also compiled into `scripts/generate-app-icon.swift`, which writes the asset catalog PNGs.
nonisolated enum AppIconRenderer {
    static let canvas: CGFloat = 1024

    /// The colors of the event bars and date dots (from `CalendarColor.presets`).
    private static let eventColors: [NSColor] = [
        NSColor(srgbRed: 0x63 / 255, green: 0xDA / 255, blue: 0x38 / 255, alpha: 1),  // green
        NSColor(srgbRed: 0xFF / 255, green: 0x29 / 255, blue: 0x68 / 255, alpha: 1),  // red
        NSColor(srgbRed: 0xFF / 255, green: 0x95 / 255, blue: 0x00 / 255, alpha: 1),  // orange
    ]

    /// Light: white page, bright blue header. Dark: charcoal page, deeper header, light text.
    struct Palette {
        var pageTop: NSColor
        var pageBottom: NSColor
        var headerTop: NSColor
        var headerBottom: NSColor
        var number: NSColor
        var barFill: CGFloat
        var edge: NSColor

        static let light = Palette(
            pageTop: .white,
            pageBottom: NSColor(white: 0.93, alpha: 1),
            headerTop: NSColor(srgbRed: 0x2F / 255, green: 0x8C / 255, blue: 0xF8 / 255, alpha: 1),
            headerBottom: NSColor(srgbRed: 0x4F / 255, green: 0x5B / 255, blue: 0xE6 / 255, alpha: 1),
            number: NSColor(white: 0.18, alpha: 1),
            barFill: 0.25,
            edge: NSColor.black.withAlphaComponent(0.12)
        )

        static let dark = Palette(
            pageTop: NSColor(white: 0.20, alpha: 1),
            pageBottom: NSColor(white: 0.12, alpha: 1),
            headerTop: NSColor(srgbRed: 0x1F / 255, green: 0x5F / 255, blue: 0xC8 / 255, alpha: 1),
            headerBottom: NSColor(srgbRed: 0x35 / 255, green: 0x36 / 255, blue: 0xA8 / 255, alpha: 1),
            number: NSColor(white: 0.92, alpha: 1),
            barFill: 0.32,
            edge: NSColor.white.withAlphaComponent(0.14)
        )
    }

    static func image(date: Date?, dark: Bool = false, calendar: Calendar = .current) -> NSImage {
        NSImage(size: NSSize(width: canvas, height: canvas), flipped: true) { rect in
            draw(in: rect, date: date, palette: dark ? .dark : .light, fullBleed: false, calendar: calendar)
            return true
        }
    }

    /// PNG of the icon at `pixels` × `pixels`.
    /// - Parameter fullBleed: square artwork filling the canvas, with no shape, shadow or edge,
    ///   for an Icon Composer `.icon`, where the system applies the macOS shape and glass.
    static func pngData(pixels: Int, date: Date?, dark: Bool = false, fullBleed: Bool = false, calendar: Calendar = .current) -> Data? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }
        rep.size = NSSize(width: pixels, height: pixels)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.current = context
        // Flip to a top-left origin and scale the 1024 design to the pixel size.
        let cg = context.cgContext
        cg.translateBy(x: 0, y: CGFloat(pixels))
        cg.scaleBy(x: CGFloat(pixels) / canvas, y: -CGFloat(pixels) / canvas)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        if fullBleed {
            // Scale the 824 body up to fill the canvas.
            let scale = canvas / 824
            cg.translateBy(x: canvas / 2, y: canvas / 2)
            cg.scaleBy(x: scale, y: scale)
            cg.translateBy(x: -canvas / 2, y: -canvas / 2)
        }
        draw(in: CGRect(x: 0, y: 0, width: canvas, height: canvas), date: date, palette: dark ? .dark : .light,
             fullBleed: fullBleed, calendar: calendar)
        return rep.representation(using: .png, properties: [:])
    }

    /// Draws in a flipped (top-left origin) 1024 × 1024 space.
    private static func draw(in rect: CGRect, date: Date?, palette: Palette, fullBleed: Bool, calendar: Calendar) {
        let body = CGRect(x: 100, y: 100, width: 824, height: 824)
        let radius: CGFloat = fullBleed ? 0 : 185
        let shape = NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius)

        // Soft shadow, as macOS icons have (the system adds its own to full-bleed artwork).
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
        shadow.shadowBlurRadius = 24
        shadow.shadowOffset = NSSize(width: 0, height: -10)
        if !fullBleed { shadow.set() }
        palette.pageTop.setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        shape.addClip()

        // Page.
        NSGradient(starting: palette.pageTop, ending: palette.pageBottom)?.draw(in: body, angle: 90)

        // Header band.
        let header = CGRect(x: body.minX, y: body.minY, width: body.width, height: 236)
        NSGradient(starting: palette.headerTop, ending: palette.headerBottom)?.draw(in: header, angle: 90)
        NSColor.black.withAlphaComponent(0.08).setFill()
        CGRect(x: body.minX, y: header.maxY - 4, width: body.width, height: 4).fill()

        if let date {
            drawDate(date, header: header, body: body, palette: palette, calendar: calendar)
        } else {
            drawEvents(header: header, body: body, palette: palette)
        }
        NSGraphicsContext.restoreGraphicsState()
        if fullBleed { return }

        // Fine edge, so the page stands out against a background of similar color.
        palette.edge.setStroke()
        let edge = NSBezierPath(roundedRect: body.insetBy(dx: 1, dy: 1), xRadius: radius - 1, yRadius: radius - 1)
        edge.lineWidth = 2
        edge.stroke()
    }

    /// Three overlapping event bars in different calendar colors, plus binder rings in the header.
    private static func drawEvents(header: CGRect, body: CGRect, palette: Palette) {
        // Two rings at the top of the page, like a desk calendar.
        NSColor.white.withAlphaComponent(0.9).setFill()
        for x in [body.minX + 250, body.maxX - 250] {
            let ring = CGRect(x: x - 34, y: header.midY - 34, width: 68, height: 68)
            NSBezierPath(ovalIn: ring).fill()
        }

        let left = body.minX + 120
        let widths: [CGFloat] = [560, 420, 500]
        let top = header.maxY + 90
        for (index, color) in eventColors.enumerated() {
            let bar = CGRect(x: left + CGFloat(index) * 30, y: top + CGFloat(index) * 140, width: widths[index], height: 104)
            let path = NSBezierPath(roundedRect: bar, xRadius: 30, yRadius: 30)
            color.withAlphaComponent(palette.barFill).setFill()
            path.fill()
            color.setFill()
            NSBezierPath(roundedRect: CGRect(x: bar.minX, y: bar.minY, width: 34, height: bar.height), xRadius: 17, yRadius: 17).fill()
            CGRect(x: bar.minX + 17, y: bar.minY, width: 17, height: bar.height).fill()
        }
    }

    /// Weekday in the header, the day number, and a row of calendar-colored dots.
    private static func drawDate(_ date: Date, header: CGRect, body: CGRect, palette: Palette, calendar: Calendar) {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated)
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        let weekday = date.formatted(style).uppercased()
        drawCentered(weekday, font: .systemFont(ofSize: 150, weight: .semibold), color: .white, centerY: header.midY + 4, in: body)

        let day = String(calendar.component(.day, from: date))
        let numberFont = NSFont.systemFont(ofSize: 430, weight: .regular)
        drawCentered(day, font: numberFont, color: palette.number, centerY: header.maxY + 245, in: body)

        let dot: CGFloat = 52
        let gap: CGFloat = 34
        let total = dot * 3 + gap * 2
        for (index, color) in eventColors.enumerated() {
            color.setFill()
            NSBezierPath(ovalIn: CGRect(x: body.midX - total / 2 + CGFloat(index) * (dot + gap), y: body.maxY - 120, width: dot, height: dot)).fill()
        }
    }

    private static func drawCentered(_ text: String, font: NSFont, color: NSColor, centerY: CGFloat, in body: CGRect) {
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let string = NSAttributedString(string: text, attributes: attributes)
        let size = string.size()
        // Center on cap height rather than the line box, so digits sit visually centered.
        let capOffset = (font.ascender - font.capHeight) - (size.height - font.capHeight) / 2
        let origin = CGPoint(x: body.midX - size.width / 2, y: centerY - size.height / 2 - capOffset / 2)
        string.draw(at: origin)
    }
}
