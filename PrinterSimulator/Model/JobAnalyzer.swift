import Foundation
import ImageIO
import PDFKit

/// Turns raw IPP attributes and document data into readable job properties.
enum JobAnalyzer {
    static var notSpecified: String { String(localized: "not specified") }

    struct Input {
        var jobID: Int
        var printer: VirtualPrinter
        var operation: String
        var userAgent: String
        /// Attribute groups in the order they were received (later groups override earlier ones).
        var groups: [IPPAttributeGroup]
        var document: [UInt8]
        var documentFile: String?
    }

    static func detectFormat(declared: String?, data: [UInt8]) -> String {
        if let declared, declared != "application/octet-stream", !declared.isEmpty { return declared }
        if data.starts(with: Array("%PDF".utf8)) { return "application/pdf" }
        if data.starts(with: Array("RaS2".utf8)) { return "image/pwg-raster" }
        if data.starts(with: Array("UNIRAST".utf8)) { return "image/urf" }
        if data.starts(with: [0xFF, 0xD8, 0xFF]) { return "image/jpeg" }
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "image/png" }
        if data.starts(with: Array("%!".utf8)) { return "application/postscript" }
        return declared ?? "application/octet-stream"
    }

    static func fileExtension(for format: String) -> String {
        switch format {
        case "application/pdf": return "pdf"
        case "image/pwg-raster": return "pwg"
        case "image/urf": return "urf"
        case "image/jpeg": return "jpg"
        case "image/png": return "png"
        case "application/postscript": return "ps"
        case "text/plain": return "txt"
        default: return "bin"
        }
    }

    static func analyze(_ input: Input) -> PrintJob {
        // Flatten attributes, later groups win.
        var merged: [String: IPPAttribute] = [:]
        var raw: [RawAttribute] = []
        for group in input.groups {
            for a in group.attributes {
                merged[a.name] = a
                raw.append(RawAttribute(id: raw.count, group: IPPTag.groupName(group.tag), name: a.name,
                                        syntax: a.syntaxName, value: a.displayString))
            }
        }
        func string(_ n: String) -> String? { merged[n]?.first?.stringValue }
        func int(_ n: String) -> Int? { merged[n]?.first?.intValue }

        let declaredFormat = string("document-format")
        let format = detectFormat(declared: declaredFormat, data: input.document)
        let title = string("job-name") ?? string("document-name") ?? String(localized: "Untitled")
        let user = string("requesting-user-name") ?? String(localized: "unknown")

        var props: [JobProperty] = []
        func add(_ section: String, _ label: String, _ value: String?, _ source: String? = nil) {
            props.append(JobProperty(section: section, label: label, value: value ?? JobAnalyzer.notSpecified, source: source))
        }

        // Job
        let jobSection = String(localized: "Job")
        add(jobSection, String(localized: "Job name"), string("job-name"), "job-name")
        if let doc = string("document-name") { add(jobSection, String(localized: "Document name"), doc, "document-name") }
        add(jobSection, String(localized: "User"), string("requesting-user-name"), "requesting-user-name")
        if let host = string("job-originating-host-name") { add(jobSection, String(localized: "Originating host"), host, "job-originating-host-name") }
        add(jobSection, String(localized: "Sent by"), input.userAgent.isEmpty ? nil : input.userAgent, "HTTP User-Agent")
        add(jobSection, String(localized: "IPP operation"), input.operation)
        add(jobSection, String(localized: "Document format"), declaredFormat.map { $0 == format ? $0 : String(localized: "\($0) → detected: \(format)") } ?? String(localized: "\(format) (detected)"), "document-format")
        add(jobSection, String(localized: "Data size"), ByteCountFormatter.string(fromByteCount: Int64(input.document.count), countStyle: .file))
        if let c = string("compression"), c != "none" { add(jobSection, String(localized: "Compression"), c, "compression") }

        // Paper
        let paperSection = String(localized: "Paper")
        let mediaCol = merged["media-col"]
        var paperSummary = String(localized: "Paper: not specified")
        if let size = mediaCol?.member("media-size")?.first?.collectionValue,
           let w = size["x-dimension"]?.first?.intValue, let h = size["y-dimension"]?.first?.intValue {
            let text = MediaCatalog.describe(width: w, height: h)
            add(paperSection, String(localized: "Paper size"), text, "media-col.media-size")
            paperSummary = text
        }
        if let media = string("media") {
            let label: String
            if let known = MediaCatalog.size(named: media) {
                label = "\(known.fullDescription) – \(media)"
            } else if let d = MediaCatalog.dimensions(fromPWGName: media) {
                label = "\(MediaCatalog.describe(width: d.width, height: d.height)) – \(media)"
            } else {
                label = media
            }
            add(paperSection, mediaCol == nil ? String(localized: "Paper size") : String(localized: "Paper size (media)"), label, "media")
            if mediaCol == nil { paperSummary = label }
        }
        if mediaCol == nil && string("media") == nil {
            add(paperSection, String(localized: "Paper size"), String(localized: "not specified (default: \(input.printer.defaultMediaSize.fullDescription))"))
        }
        if let key = mediaCol?.member("media-size-name")?.first?.stringValue {
            add(paperSection, String(localized: "Size name"), key, "media-col.media-size-name")
        }
        let source = mediaCol?.member("media-source")?.first?.stringValue ?? string("media-source")
        add(paperSection, String(localized: "Paper source"), source.map { "\(IPPLabels.mediaSource($0)) (\($0))" }, "media-source")
        let type = mediaCol?.member("media-type")?.first?.stringValue ?? string("media-type")
        add(paperSection, String(localized: "Paper type"), type.map { "\(IPPLabels.mediaType($0)) (\($0))" }, "media-type")
        let marginNames = [("media-top-margin", String(localized: "top")), ("media-bottom-margin", String(localized: "bottom")),
                           ("media-left-margin", String(localized: "left")), ("media-right-margin", String(localized: "right"))]
        let margins = marginNames.compactMap { key, label -> (String, Int)? in
            guard let v = mediaCol?.member(key)?.first?.intValue else { return nil }
            return (label, v)
        }
        if !margins.isEmpty {
            let text = margins.allSatisfy({ $0.1 == 0 }) ? String(localized: "Borderless (0 mm)")
                : margins.map { "\($0.0) \(MediaCatalog.mm($0.1)) mm" }.joined(separator: ", ")
            add(paperSection, String(localized: "Margins"), text, "media-col.media-*-margin")
        }

        // Options
        let optSection = String(localized: "Print options")
        let copies = int("copies")
        add(optSection, String(localized: "Copies"), copies.map(String.init) ?? String(localized: "not specified (1)"), "copies")
        let sides = string("sides")
        add(optSection, String(localized: "Sides / duplex"), sides.map { "\(IPPLabels.sides($0)) (\($0))" }, "sides")
        let color = string("print-color-mode") ?? string("output-mode")
        add(optSection, String(localized: "Color mode"), color.map { "\(IPPLabels.colorMode($0)) (\($0))" }, "print-color-mode")
        if let o = int("orientation-requested") {
            add(optSection, String(localized: "Orientation"), "\(IPPLabels.orientation(o)) (\(o))", "orientation-requested")
        } else {
            add(optSection, String(localized: "Orientation"), nil, "orientation-requested")
        }
        if let q = int("print-quality") {
            add(optSection, String(localized: "Print quality"), "\(IPPLabels.quality(q)) (\(q))", "print-quality")
        } else {
            add(optSection, String(localized: "Print quality"), nil, "print-quality")
        }
        add(optSection, String(localized: "Resolution"), merged["printer-resolution"]?.displayString, "printer-resolution")
        if let r = merged["page-ranges"] { add(optSection, String(localized: "Page ranges"), r.displayString, "page-ranges") }
        if let n = int("number-up") { add(optSection, String(localized: "Pages per sheet"), String(n), "number-up") }
        if let h = string("multiple-document-handling") { add(optSection, String(localized: "Collation"), IPPLabels.collation(h), "multiple-document-handling") }
        if let b = string("output-bin") { add(optSection, String(localized: "Output bin"), b, "output-bin") }
        if let s = string("print-scaling") { add(optSection, String(localized: "Scaling"), "\(IPPLabels.scaling(s)) (\(s))", "print-scaling") }
        if let c = string("print-content-optimize") { add(optSection, String(localized: "Content optimization"), c, "print-content-optimize") }
        if let f = merged["finishings"] {
            let text = f.values.compactMap(\.intValue).map { "\(IPPLabels.finishing($0)) (\($0))" }.joined(separator: ", ")
            add(optSection, String(localized: "Finishing"), text, "finishings")
        }
        if let f = merged["finishings-col"] { add(optSection, String(localized: "Finishing"), f.displayString, "finishings-col") }
        if let p = int("job-priority") { add(optSection, String(localized: "Priority"), String(p), "job-priority") }
        if let h = string("job-hold-until"), h != "no-hold" { add(optSection, String(localized: "Hold until"), h, "job-hold-until") }

        // Document
        var pageCount: Int?
        let docSection = String(localized: "Document content")
        switch format {
        case "application/pdf":
            if let pdf = PDFDocument(data: Data(input.document)) {
                pageCount = pdf.pageCount
                add(docSection, String(localized: "Pages"), String(pdf.pageCount))
                add(docSection, String(localized: "PDF version"), "\(pdf.majorVersion).\(pdf.minorVersion)")
                for (label, text) in describePageSizes(pdf) { add(docSection, label, text) }
                let attrs = pdf.documentAttributes ?? [:]
                if let t = attrs[PDFDocumentAttribute.titleAttribute] as? String, !t.isEmpty { add(docSection, String(localized: "PDF title"), t) }
                if let c = attrs[PDFDocumentAttribute.creatorAttribute] as? String, !c.isEmpty { add(docSection, String(localized: "Created with"), c) }
                if let p = attrs[PDFDocumentAttribute.producerAttribute] as? String, !p.isEmpty { add(docSection, String(localized: "PDF producer"), p) }
                if let a = attrs[PDFDocumentAttribute.authorAttribute] as? String, !a.isEmpty { add(docSection, String(localized: "Author"), a) }
            } else {
                add(docSection, "PDF", String(localized: "Could not be read"))
            }
        case "image/pwg-raster":
            for (label, text) in describePWGRaster(input.document) { add(docSection, label, text) }
        case "image/jpeg", "image/png":
            if let src = CGImageSourceCreateWithData(Data(input.document) as CFData, nil),
               let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
               let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int {
                add(docSection, String(localized: "Image size"), String(localized: "\(w) × \(h) pixels"))
                pageCount = 1
            }
        default:
            break
        }

        var options: [String] = []
        if let copies, copies > 1 { options.append("\(copies)×") }
        if let sides, sides != "one-sided" { options.append(String(localized: "Duplex")) }
        if let color { options.append(color == "color" ? String(localized: "Color") : (color == "auto" ? String(localized: "Auto color") : String(localized: "B/W"))) }
        if let pageCount { options.insert(pageCount == 1 ? String(localized: "1 page") : String(localized: "\(pageCount) pages"), at: 0) }

        return PrintJob(
            id: input.jobID,
            printerID: input.printer.id,
            printerName: input.printer.displayName,
            queueName: input.printer.queueName,
            receivedAt: Date(),
            title: title,
            user: user,
            operation: input.operation,
            userAgent: input.userAgent,
            documentFormat: format,
            documentFile: input.documentFile,
            documentSize: input.document.count,
            pageCount: pageCount,
            paperSummary: paperSummary,
            optionsSummary: options.joined(separator: " · "),
            state: .processing,
            properties: props,
            rawAttributes: raw
        )
    }

    /// Groups consecutive pages with the same size: [("Page size", "A4 portrait (…)")] or per-range labels.
    private static func describePageSizes(_ pdf: PDFDocument) -> [(String, String)] {
        var runs: [(from: Int, to: Int, text: String)] = []
        for i in 0 ..< pdf.pageCount {
            guard let page = pdf.page(at: i) else { continue }
            var box = page.bounds(for: .mediaBox)
            if page.rotation % 180 != 0 { box = CGRect(x: 0, y: 0, width: box.height, height: box.width) }
            let w = Int((box.width / 72 * 2540).rounded()), h = Int((box.height / 72 * 2540).rounded())
            var text = MediaCatalog.describe(width: w, height: h)
            if page.rotation != 0 { text += String(localized: ", rotated \(page.rotation)°") }
            if let last = runs.last, last.text == text, last.to == i {
                runs[runs.count - 1].to = i + 1
            } else {
                runs.append((i + 1, i + 1, text))
            }
        }
        if runs.count == 1 { return [(String(localized: "Page size"), runs[0].text)] }
        return runs.prefix(20).map { run in
            (run.from == run.to ? String(localized: "Page \(run.from)") : String(localized: "Pages \(run.from)–\(run.to)"), run.text)
        }
    }

    /// Reads the first page header of a PWG raster stream.
    private static func describePWGRaster(_ d: [UInt8]) -> [(String, String)] {
        guard d.count >= 4 + 1796 else { return [("PWG Raster", String(localized: "Incomplete header"))] }
        func u32(_ off: Int) -> Int {
            let o = 4 + off
            return Int(d[o]) << 24 | Int(d[o + 1]) << 16 | Int(d[o + 2]) << 8 | Int(d[o + 3])
        }
        let xres = u32(276), yres = u32(280)
        let wPt = u32(352), hPt = u32(356)
        let width = u32(372), height = u32(376)
        let bpp = u32(388)
        let colorSpace = u32(400)
        let spaces = [18: "sGray", 19: "sRGB", 3: "Black", 1: "RGB", 6: "CMYK", 20: "Adobe RGB"]
        return [
            (String(localized: "Page size (page 1)"), MediaCatalog.describe(width: wPt * 2540 / 72, height: hPt * 2540 / 72)),
            (String(localized: "Raster resolution"), "\(xres)×\(yres) dpi"),
            (String(localized: "Pixels (page 1)"), "\(width) × \(height)"),
            (String(localized: "Color space"), String(localized: "\(spaces[colorSpace] ?? "Type \(colorSpace)"), \(bpp) bits/pixel")),
        ]
    }
}
