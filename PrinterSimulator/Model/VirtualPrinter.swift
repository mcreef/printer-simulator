import Foundation

/// Printer states that can be simulated to test how apps and macOS react.
enum SimulatedState: String, Codable, CaseIterable, Identifiable {
    case idle, tonerLow, mediaEmpty, mediaJam, tonerEmpty, coverOpen, paused

    var id: String { rawValue }

    var label: String {
        switch self {
        case .idle: return String(localized: "Ready")
        case .tonerLow: return String(localized: "Toner low (warning)")
        case .mediaEmpty: return String(localized: "Out of paper")
        case .mediaJam: return String(localized: "Paper jam")
        case .tonerEmpty: return String(localized: "Out of toner")
        case .coverOpen: return String(localized: "Cover open")
        case .paused: return String(localized: "Paused – not accepting jobs")
        }
    }

    var symbol: String {
        switch self {
        case .idle: return "checkmark.circle.fill"
        case .tonerLow: return "exclamationmark.triangle.fill"
        case .paused: return "pause.circle.fill"
        default: return "xmark.octagon.fill"
        }
    }

    var reasons: [String] {
        switch self {
        case .idle: return ["none"]
        case .tonerLow: return ["toner-low-warning"]
        case .mediaEmpty: return ["media-empty-error"]
        case .mediaJam: return ["media-jam-error"]
        case .tonerEmpty: return ["toner-empty-error"]
        case .coverOpen: return ["cover-open-error"]
        case .paused: return ["paused"]
        }
    }

    /// True if jobs should not finish while this state is active.
    var stopsPrinting: Bool {
        switch self {
        case .idle, .tonerLow: return false
        default: return true
        }
    }

    var acceptsJobs: Bool { self != .paused }
}

struct VirtualPrinter: Codable, Identifiable, Hashable {
    var id = UUID()
    var displayName: String
    var queueName: String
    var makeAndModel: String
    var location: String = "Printer Simulator"

    var mediaSizes: [MediaSize]
    var defaultMedia: String
    var mediaSources: [String]
    var mediaTypes: [String]

    var colorSupported: Bool
    var duplexSupported: Bool
    var resolutions: [Int]
    var defaultResolution: Int
    /// Hardware margin in hundredths of mm.
    var margin: Int
    var borderlessSupported: Bool

    // Simulation
    var processingSeconds: Double = 0
    var simulatedState: SimulatedState = .idle
    var tonerLevel: Int = 80

    var createdAt = Date()

    var defaultMediaSize: MediaSize {
        mediaSizes.first { $0.pwgName == defaultMedia } ?? mediaSizes.first ?? MediaCatalog.all[1]
    }

    func deviceURI(port: UInt16) -> String {
        "ipp://127.0.0.1:\(port)/ipp/print/\(queueName)"
    }

    var capabilitySummary: String {
        var parts = [String(localized: "\(mediaSizes.count) paper sizes")]
        parts.append(colorSupported ? String(localized: "Color") : String(localized: "Black & white"))
        if duplexSupported { parts.append(String(localized: "Duplex")) }
        if let max = resolutions.max() { parts.append(String(localized: "up to \(max) dpi")) }
        if borderlessSupported { parts.append(String(localized: "borderless")) }
        return parts.joined(separator: " · ")
    }

    /// Converts a display name into a CUPS-safe queue name, e.g. "Büro A4" → "Sim_Buero_A4".
    static func queueName(for displayName: String, existing: Set<String>) -> String {
        var s = displayName
        for (a, b) in [("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("Ä", "Ae"), ("Ö", "Oe"), ("Ü", "Ue"), ("ß", "ss")] {
            s = s.replacingOccurrences(of: a, with: b)
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-"))
        var cleaned = String(s.unicodeScalars.map { allowed.contains($0) && $0.isASCII ? Character($0) : "_" })
        while cleaned.contains("__") { cleaned = cleaned.replacingOccurrences(of: "__", with: "_") }
        cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        if cleaned.isEmpty { cleaned = "Printer" }
        var base = "Sim_" + cleaned
        if base.count > 60 { base = String(base.prefix(60)) }
        var candidate = base
        var n = 2
        let lowered = Set(existing.map { $0.lowercased() })
        while lowered.contains(candidate.lowercased()) {
            candidate = "\(base)_\(n)"
            n += 1
        }
        return candidate
    }

    static func isValidQueueName(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= 127 else { return false }
        return name.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "_-".unicodeScalars.contains($0)) }
    }
}

// MARK: - Templates

enum PrinterTemplate: String, CaseIterable, Identifiable {
    case office, laserMono, largeFormat, photo, label, receipt

    var id: String { rawValue }

    var label: String {
        switch self {
        case .office: return String(localized: "Office printer A4 (color, duplex)")
        case .laserMono: return String(localized: "US laser printer (b/w, Letter)")
        case .largeFormat: return String(localized: "A3 color printer")
        case .photo: return String(localized: "Photo printer (borderless)")
        case .label: return String(localized: "Label printer")
        case .receipt: return String(localized: "Receipt printer 80 mm")
        }
    }

    func makePrinter(existingQueues: Set<String>) -> VirtualPrinter {
        func sizes(_ names: [String]) -> [MediaSize] { names.compactMap(MediaCatalog.size(named:)) }
        let name: String
        var p: VirtualPrinter
        switch self {
        case .office:
            name = String(localized: "Office A4")
            p = VirtualPrinter(displayName: name, queueName: "", makeAndModel: "Simulator OfficeJet A4 Pro",
                               mediaSizes: sizes(["iso_a4_210x297mm", "iso_a5_148x210mm", "iso_a6_105x148mm", "na_letter_8.5x11in", "na_legal_8.5x14in", "iso_dl_110x220mm", "iso_c5_162x229mm"]),
                               defaultMedia: "iso_a4_210x297mm",
                               mediaSources: ["auto", "tray-1", "tray-2", "manual"],
                               mediaTypes: ["stationery", "stationery-recycled", "cardstock", "envelope", "labels"],
                               colorSupported: true, duplexSupported: true, resolutions: [300, 600, 1200], defaultResolution: 600,
                               margin: 423, borderlessSupported: false)
        case .laserMono:
            name = String(localized: "Laser Letter b/w")
            p = VirtualPrinter(displayName: name, queueName: "", makeAndModel: "Simulator LaserWriter 4000",
                               mediaSizes: sizes(["na_letter_8.5x11in", "na_legal_8.5x14in", "na_executive_7.25x10.5in", "iso_a4_210x297mm", "na_number-10_4.125x9.5in"]),
                               defaultMedia: "na_letter_8.5x11in",
                               mediaSources: ["auto", "main", "manual"],
                               mediaTypes: ["stationery", "transparency", "envelope"],
                               colorSupported: false, duplexSupported: true, resolutions: [600, 1200], defaultResolution: 600,
                               margin: 423, borderlessSupported: false)
        case .largeFormat:
            name = String(localized: "A3 Color")
            p = VirtualPrinter(displayName: name, queueName: "", makeAndModel: "Simulator ColorMax A3",
                               mediaSizes: sizes(["iso_a3_297x420mm", "iso_a4_210x297mm", "iso_a5_148x210mm", "na_ledger_11x17in", "na_letter_8.5x11in"]),
                               defaultMedia: "iso_a3_297x420mm",
                               mediaSources: ["auto", "tray-1", "tray-2", "tray-3", "by-pass-tray"],
                               mediaTypes: ["stationery", "cardstock", "photographic-matte"],
                               colorSupported: true, duplexSupported: true, resolutions: [600, 1200], defaultResolution: 600,
                               margin: 500, borderlessSupported: false)
        case .photo:
            name = String(localized: "Photo Printer")
            p = VirtualPrinter(displayName: name, queueName: "", makeAndModel: "Simulator PhotoPrint 10",
                               mediaSizes: sizes(["om_small-photo_100x150mm", "na_index-4x6_4x6in", "om_photo-13x18_130x180mm", "na_5x7_5x7in", "oe_photo-l_3.5x5in", "iso_a6_105x148mm", "iso_a4_210x297mm"]),
                               defaultMedia: "om_small-photo_100x150mm",
                               mediaSources: ["auto", "photo", "main"],
                               mediaTypes: ["photographic-glossy", "photographic-matte", "stationery"],
                               colorSupported: true, duplexSupported: false, resolutions: [300, 600, 1200], defaultResolution: 1200,
                               margin: 300, borderlessSupported: true)
        case .label:
            name = String(localized: "Labels")
            p = VirtualPrinter(displayName: name, queueName: "", makeAndModel: "Simulator LabelWriter 4XL",
                               mediaSizes: sizes(["oe_4x6-label_4x6in", "om_label-62x100_62x100mm", "om_label-57x32_57x32mm"]),
                               defaultMedia: "oe_4x6-label_4x6in",
                               mediaSources: ["main"],
                               mediaTypes: ["labels"],
                               colorSupported: false, duplexSupported: false, resolutions: [203, 300], defaultResolution: 203,
                               margin: 0, borderlessSupported: true)
        case .receipt:
            name = String(localized: "Receipt Printer")
            p = VirtualPrinter(displayName: name, queueName: "", makeAndModel: "Simulator Receipt 80",
                               mediaSizes: sizes(["om_receipt-80_80x200mm"]),
                               defaultMedia: "om_receipt-80_80x200mm",
                               mediaSources: ["roll"],
                               mediaTypes: ["stationery"],
                               colorSupported: false, duplexSupported: false, resolutions: [203], defaultResolution: 203,
                               margin: 300, borderlessSupported: false)
        }
        p.queueName = VirtualPrinter.queueName(for: name, existing: existingQueues)
        return p
    }
}
