import AppKit
import CoreGraphics

/// Renders a one-page PDF test page for a printer: border at the hardware margin, mm rulers and info text.
enum TestPage {
    static func render(for printer: VirtualPrinter, to url: URL) throws {
        let size = printer.defaultMediaSize
        var box = CGRect(x: 0, y: 0, width: size.widthPoints, height: size.heightPoints)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, [kCGPDFContextTitle as String: String(localized: "Test page \(printer.displayName)")] as CFDictionary) else {
            throw CUPSError.command(String(localized: "Could not create the PDF"))
        }
        ctx.beginPDFPage(nil)
        let ns = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ns

        let mmPt = 72.0 / 25.4
        let margin = Double(printer.margin) / 100 * mmPt
        let printable = box.insetBy(dx: margin, dy: margin)

        // Margin frame
        ctx.setStrokeColor(NSColor.systemBlue.cgColor)
        ctx.setLineWidth(1)
        ctx.setLineDash(phase: 0, lengths: [4, 3])
        ctx.stroke(printable)
        ctx.setLineDash(phase: 0, lengths: [])

        // Diagonals
        ctx.setStrokeColor(NSColor.lightGray.cgColor)
        ctx.setLineWidth(0.5)
        ctx.move(to: CGPoint(x: printable.minX, y: printable.minY)); ctx.addLine(to: CGPoint(x: printable.maxX, y: printable.maxY))
        ctx.move(to: CGPoint(x: printable.minX, y: printable.maxY)); ctx.addLine(to: CGPoint(x: printable.maxX, y: printable.minY))
        ctx.strokePath()

        // Rulers (top and left edge of printable area)
        ctx.setStrokeColor(NSColor.black.cgColor)
        ctx.setLineWidth(0.4)
        let small = [NSAttributedString.Key.font: NSFont.systemFont(ofSize: 5), .foregroundColor: NSColor.darkGray]
        var mm = 0
        while Double(mm) * mmPt <= printable.width {
            let x = printable.minX + Double(mm) * mmPt
            let len = mm % 10 == 0 ? 8.0 : (mm % 5 == 0 ? 5.0 : 2.5)
            ctx.move(to: CGPoint(x: x, y: printable.maxY)); ctx.addLine(to: CGPoint(x: x, y: printable.maxY - len))
            if mm % 10 == 0, mm > 0 { ("\(mm / 10)" as NSString).draw(at: CGPoint(x: x + 1, y: printable.maxY - 15), withAttributes: small) }
            mm += 1
        }
        mm = 0
        while Double(mm) * mmPt <= printable.height {
            let y = printable.maxY - Double(mm) * mmPt
            let len = mm % 10 == 0 ? 8.0 : (mm % 5 == 0 ? 5.0 : 2.5)
            ctx.move(to: CGPoint(x: printable.minX, y: y)); ctx.addLine(to: CGPoint(x: printable.minX + len, y: y))
            if mm % 10 == 0, mm > 0 { ("\(mm / 10)" as NSString).draw(at: CGPoint(x: printable.minX + 10, y: y - 3), withAttributes: small) }
            mm += 1
        }
        ctx.strokePath()

        // Info text
        let scale = min(1.0, box.width / 595)
        let title = [NSAttributedString.Key.font: NSFont.boldSystemFont(ofSize: 20 * scale)]
        let body = [NSAttributedString.Key.font: NSFont.systemFont(ofSize: 10 * scale)]
        let lines: [(String, [NSAttributedString.Key: Any])] = [
            (String(localized: "Printer Simulator – Test Page"), title),
            (printer.displayName, body),
            (String(localized: "Model: \(printer.makeAndModel)"), body),
            (String(localized: "Queue: \(printer.queueName)"), body),
            (String(localized: "Paper size: \(size.fullDescription)"), body),
            (String(localized: "Margin: \(MediaCatalog.mm(printer.margin)) mm (dashed blue)"), body),
            (String(localized: "Created: \(Date().formatted(date: .abbreviated, time: .standard))"), body),
        ]
        var y = box.midY + 40 * scale
        for (text, attrs) in lines {
            let s = NSAttributedString(string: text, attributes: attrs)
            let w = s.size().width
            s.draw(at: CGPoint(x: box.midX - w / 2, y: y))
            y -= s.size().height + 4 * scale
        }

        // Colour swatches
        let colors: [NSColor] = printer.colorSupported ? [.cyan, .magenta, .yellow, .black] : [.black, .darkGray, .gray, .lightGray]
        let sw = 18.0 * scale
        let startX = box.midX - Double(colors.count) * sw / 2
        for (i, c) in colors.enumerated() {
            ctx.setFillColor(c.cgColor)
            ctx.fill(CGRect(x: startX + Double(i) * sw, y: y - sw - 6, width: sw, height: sw))
        }

        NSGraphicsContext.restoreGraphicsState()
        ctx.endPDFPage()
        ctx.closePDF()
    }
}
