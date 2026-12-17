import Foundation

/// Builds the IPP Everywhere printer description for a virtual printer.
enum PrinterAttributes {
    struct Context {
        var printer: VirtualPrinter
        var port: UInt16
        var state: Int
        var reasons: [String]
        var queuedJobs: Int
        var upTime: Int
        var startDate: Date
    }

    static let documentFormats = ["application/pdf", "image/pwg-raster", "image/jpeg", "application/octet-stream"]

    static let jobCreationAttributes = [
        "copies", "finishings", "media", "media-col", "multiple-document-handling", "number-up",
        "orientation-requested", "output-bin", "page-ranges", "print-color-mode", "print-content-optimize",
        "print-quality", "print-scaling", "printer-resolution", "sides",
    ]

    static func mediaCol(_ s: MediaSize, margin: Int, source: String? = nil, type: String? = nil) -> [IPPAttribute] {
        var members: [IPPAttribute] = [
            .collection("media-size", [[.integer("x-dimension", s.width), .integer("y-dimension", s.height)]]),
            .keyword("media-size-name", s.pwgName),
            .integer("media-top-margin", margin),
            .integer("media-bottom-margin", margin),
            .integer("media-left-margin", margin),
            .integer("media-right-margin", margin),
        ]
        if let source { members.append(.keyword("media-source", source)) }
        if let type { members.append(.keyword("media-type", type)) }
        return members
    }

    static func build(_ c: Context) -> [IPPAttribute] {
        let p = c.printer
        let base = p.deviceURI(port: c.port)
        let defaultSize = p.defaultMediaSize
        let defaultSource = p.mediaSources.first ?? "auto"
        let defaultType = p.mediaTypes.first ?? "stationery"
        let margins = p.borderlessSupported && p.margin != 0 ? [p.margin, 0] : [p.margin]
        let resolutions = p.resolutions.isEmpty ? [300] : p.resolutions.sorted()
        let defaultResolution = resolutions.contains(p.defaultResolution) ? p.defaultResolution : resolutions[0]

        var mediaDatabase: [[IPPAttribute]] = []
        for size in p.mediaSizes {
            mediaDatabase.append(mediaCol(size, margin: p.margin))
            if p.borderlessSupported && p.margin != 0 { mediaDatabase.append(mediaCol(size, margin: 0)) }
        }

        var colorModes = ["monochrome"]
        if p.colorSupported { colorModes = ["auto", "color", "monochrome"] }
        var rasterTypes = ["black_1", "sgray_8"]
        if p.colorSupported { rasterTypes.append("srgb_8") }
        var sides = ["one-sided"]
        if p.duplexSupported { sides += ["two-sided-long-edge", "two-sided-short-edge"] }

        var attrs: [IPPAttribute] = [
            // Identification
            .uri("printer-uri-supported", base),
            .keyword("uri-security-supported", "none"),
            .keyword("uri-authentication-supported", "none"),
            .nameValue("printer-name", [p.queueName]),
            .text("printer-info", p.displayName),
            .text("printer-location", p.location),
            .text("printer-make-and-model", p.makeAndModel),
            .text("printer-device-id", "MFG:Printer Simulator;MDL:\(p.makeAndModel);CMD:PDF,PWGRaster,JPEG;CLS:PRINTER;DES:\(p.displayName);"),
            .uri("printer-uuid", "urn:uuid:\(p.id.uuidString.lowercased())"),
            .uri("printer-more-info", "http://127.0.0.1:\(c.port)/"),
            .text("printer-organization", ""),
            .text("printer-organizational-unit", ""),
            .keyword("ipp-versions-supported", ["1.1", "2.0"]),
            .keyword("ipp-features-supported", ["ipp-everywhere"]),
            .enumeration("operations-supported", IPPOperation.supported.map(Int.init)),
            .charset("charset-configured", ["utf-8"]),
            .charset("charset-supported", ["utf-8"]),
            .language("natural-language-configured", ["en"]),
            .language("generated-natural-language-supported", ["en"]),
            .keyword("printer-kind", ["document", "envelope", "photo", "labels"].filter { kind in
                switch kind {
                case "envelope": return p.mediaSizes.contains { $0.category == .envelope }
                case "photo": return p.mediaSizes.contains { $0.category == .photo }
                case "labels": return p.mediaSizes.contains { $0.category == .label }
                default: return true
                }
            }),

            // State
            .enumeration("printer-state", c.state),
            .keyword("printer-state-reasons", c.reasons),
            .text("printer-state-message", p.simulatedState.label),
            .boolean("printer-is-accepting-jobs", p.simulatedState.acceptsJobs),
            .integer("printer-up-time", max(1, c.upTime)),
            .init(name: "printer-current-time", values: [IPPValue.dateTime(Date())]),
            .integer("printer-state-change-time", 1),
            .init(name: "printer-state-change-date-time", values: [IPPValue.dateTime(c.startDate)]),
            .integer("printer-config-change-time", 1),
            .init(name: "printer-config-change-date-time", values: [IPPValue.dateTime(c.startDate)]),
            .integer("queued-job-count", c.queuedJobs),
            .keyword("printer-get-attributes-supported", ["document-format"]),

            // Documents
            .mimeType("document-format-supported", documentFormats),
            .mimeType("document-format-default", ["application/octet-stream"]),
            .keyword("compression-supported", ["none"]),
            .keyword("pdl-override-supported", "attempted"),
            .boolean("multiple-document-jobs-supported", false),
            .integer("multiple-operation-time-out", 60),
            .keyword("multiple-operation-time-out-action", "abort-job"),
            .boolean("job-ids-supported", true),
            .boolean("preferred-attributes-supported", false),
            .boolean("page-ranges-supported", true),
            .keyword("job-creation-attributes-supported", jobCreationAttributes),
            .keyword("which-jobs-supported", ["completed", "not-completed", "all"]),
            .keyword("overrides-supported", ["document-number", "pages"]),
            .keyword("identify-actions-supported", ["display", "sound"]),
            .keyword("identify-actions-default", ["sound"]),

            // Raster
            .resolution("pwg-raster-document-resolution-supported", resolutions),
            .keyword("pwg-raster-document-type-supported", rasterTypes),
            .keyword("pwg-raster-document-sheet-back", "normal"),

            // Job template
            .range("copies-supported", 1, 999),
            .integer("copies-default", 1),
            .boolean("color-supported", p.colorSupported),
            .keyword("print-color-mode-supported", colorModes),
            .keyword("print-color-mode-default", p.colorSupported ? "auto" : "monochrome"),
            .keyword("output-mode-supported", p.colorSupported ? ["color", "monochrome"] : ["monochrome"]),
            .keyword("output-mode-default", p.colorSupported ? "color" : "monochrome"),
            .keyword("sides-supported", sides),
            .keyword("sides-default", "one-sided"),
            .enumeration("orientation-requested-supported", [3, 4, 5, 6]),
            .enumeration("orientation-requested-default", 3),
            .enumeration("print-quality-supported", [3, 4, 5]),
            .enumeration("print-quality-default", 4),
            .resolution("printer-resolution-supported", resolutions),
            .resolution("printer-resolution-default", [defaultResolution]),
            .keyword("print-content-optimize-supported", ["auto", "graphic", "photo", "text", "text-and-graphic"]),
            .keyword("print-content-optimize-default", "auto"),
            .keyword("print-rendering-intent-supported", ["auto", "perceptual", "relative"]),
            .keyword("print-rendering-intent-default", "auto"),
            .keyword("print-scaling-supported", ["auto", "auto-fit", "fill", "fit", "none"]),
            .keyword("print-scaling-default", "auto"),
            .integer("number-up-supported", [1, 2, 4, 6, 9, 16]),
            .integer("number-up-default", 1),
            .keyword("multiple-document-handling-supported", ["separate-documents-uncollated-copies", "separate-documents-collated-copies"]),
            .keyword("multiple-document-handling-default", "separate-documents-collated-copies"),
            .keyword("output-bin-supported", ["face-down"]),
            .keyword("output-bin-default", "face-down"),
            .enumeration("finishings-supported", [3]),
            .enumeration("finishings-default", 3),
            .integer("job-priority-supported", 100),
            .integer("job-priority-default", 50),
            .keyword("job-hold-until-supported", ["no-hold"]),
            .keyword("job-hold-until-default", "no-hold"),
            .keyword("job-sheets-supported", ["none"]),
            .keyword("job-sheets-default", "none"),

            // Media
            .keyword("media-supported", p.mediaSizes.map(\.pwgName)),
            .keyword("media-default", defaultSize.pwgName),
            .keyword("media-ready", [defaultSize.pwgName]),
            .collection("media-size-supported", p.mediaSizes.map {
                [.integer("x-dimension", $0.width), .integer("y-dimension", $0.height)]
            }),
            .keyword("media-col-supported", ["media-bottom-margin", "media-left-margin", "media-right-margin",
                                             "media-size", "media-size-name", "media-source", "media-top-margin", "media-type"]),
            .collection("media-col-default", [mediaCol(defaultSize, margin: p.margin, source: defaultSource, type: defaultType)]),
            .collection("media-col-ready", [mediaCol(defaultSize, margin: p.margin, source: defaultSource, type: defaultType)]),
            .collection("media-col-database", mediaDatabase),
            .keyword("media-source-supported", p.mediaSources.isEmpty ? ["auto"] : p.mediaSources),
            .keyword("media-type-supported", p.mediaTypes.isEmpty ? ["stationery"] : p.mediaTypes),
            .integer("media-top-margin-supported", margins),
            .integer("media-bottom-margin-supported", margins),
            .integer("media-left-margin-supported", margins),
            .integer("media-right-margin-supported", margins),
        ]

        // Supplies
        let markers: [(String, String)] = p.colorSupported
            ? [("Black", "#000000"), ("Cyan", "#00FFFF"), ("Magenta", "#FF00FF"), ("Yellow", "#FFFF00")]
            : [("Black", "#000000")]
        let level = max(0, min(100, p.simulatedState == .tonerEmpty ? 0 : (p.simulatedState == .tonerLow ? min(p.tonerLevel, 8) : p.tonerLevel)))
        let colorants = p.colorSupported ? ["black", "cyan", "magenta", "yellow"] : ["black"]
        attrs += [
            .integer("pages-per-minute", p.colorSupported ? 20 : 30),
            .uri("printer-icons", ["http://127.0.0.1:\(c.port)/icon.png"]),
            .init(name: "printer-geo-location", values: [.outOfBand(IPPTag.unknown)]),
            .init(name: "printer-supply", values: colorants.enumerated().map { i, colorant in
                .octets(IPPTag.octetString, Array("index=\(i + 1);class=supplyThatIsConsumed;type=toner;unit=percent;maxcapacity=100;level=\(level);colorantname=\(colorant);".utf8))
            }),
            .init(name: "printer-supply-description", values: markers.map { .string(IPPTag.text, "\($0.0) Toner") }),
            .uri("printer-supply-info-uri", "http://127.0.0.1:\(c.port)/"),
            .nameValue("marker-names", markers.map { "\($0.0) Toner" }),
            .nameValue("marker-colors", markers.map(\.1)),
            .keyword("marker-types", Array(repeating: "toner", count: markers.count)),
            .integer("marker-levels", Array(repeating: level, count: markers.count)),
            .integer("marker-low-levels", Array(repeating: 10, count: markers.count)),
            .integer("marker-high-levels", Array(repeating: 100, count: markers.count)),
        ]
        if p.colorSupported { attrs.append(.integer("pages-per-minute-color", 20)) }
        return attrs
    }

    /// Filters by `requested-attributes`, honoring the group names "all", "printer-description" and "job-template".
    static func filter(_ attrs: [IPPAttribute], requested: [String]) -> [IPPAttribute] {
        let set = Set(requested)
        if set.isEmpty || set.contains("all") || set.contains("printer-description") {
            return attrs
        }
        if set.contains("job-template") {
            return attrs.filter { a in
                set.contains(a.name) || a.name.hasSuffix("-supported") || a.name.hasSuffix("-default") || a.name.hasSuffix("-ready") || a.name == "media-col-database"
            }
        }
        return attrs.filter { set.contains($0.name) }
    }
}
