import Foundation

/// A paper size. Dimensions are in hundredths of millimetres (IPP units).
struct MediaSize: Codable, Hashable, Identifiable {
    enum Category: String, Codable, CaseIterable {
        case iso, us, envelope, photo, label, custom

        var label: String {
            switch self {
            case .iso: return String(localized: "ISO / DIN")
            case .us: return String(localized: "US sizes")
            case .envelope: return String(localized: "Envelopes")
            case .photo: return String(localized: "Photo")
            case .label: return String(localized: "Labels & rolls")
            case .custom: return String(localized: "Custom sizes")
            }
        }
    }

    var pwgName: String
    var width: Int
    var height: Int
    var category: Category

    var id: String { pwgName }

    /// Localized name, derived from the catalog (not persisted, so it follows the UI language).
    var displayName: String {
        if let name = MediaCatalog.names[pwgName] { return name() }
        return String(localized: "Custom \(MediaCatalog.mm(width))×\(MediaCatalog.mm(height)) mm")
    }

    var widthPoints: Double { Double(width) / 2540.0 * 72.0 }
    var heightPoints: Double { Double(height) / 2540.0 * 72.0 }

    var dimensionText: String { "\(MediaCatalog.mm(width)) × \(MediaCatalog.mm(height)) mm" }
    var fullDescription: String { "\(displayName) (\(dimensionText))" }
}

enum MediaCatalog {
    static let all: [MediaSize] = [
        // ISO
        .init(pwgName: "iso_a3_297x420mm", width: 29700, height: 42000, category: .iso),
        .init(pwgName: "iso_a4_210x297mm", width: 21000, height: 29700, category: .iso),
        .init(pwgName: "iso_a5_148x210mm", width: 14800, height: 21000, category: .iso),
        .init(pwgName: "iso_a6_105x148mm", width: 10500, height: 14800, category: .iso),
        .init(pwgName: "iso_b5_176x250mm", width: 17600, height: 25000, category: .iso),
        .init(pwgName: "jis_b5_182x257mm", width: 18200, height: 25700, category: .iso),
        // US
        .init(pwgName: "na_letter_8.5x11in", width: 21590, height: 27940, category: .us),
        .init(pwgName: "na_legal_8.5x14in", width: 21590, height: 35560, category: .us),
        .init(pwgName: "na_ledger_11x17in", width: 27940, height: 43180, category: .us),
        .init(pwgName: "na_executive_7.25x10.5in", width: 18415, height: 26670, category: .us),
        .init(pwgName: "na_invoice_5.5x8.5in", width: 13970, height: 21590, category: .us),
        // Envelopes
        .init(pwgName: "iso_dl_110x220mm", width: 11000, height: 22000, category: .envelope),
        .init(pwgName: "iso_c5_162x229mm", width: 16200, height: 22900, category: .envelope),
        .init(pwgName: "iso_c6_114x162mm", width: 11400, height: 16200, category: .envelope),
        .init(pwgName: "na_number-10_4.125x9.5in", width: 10478, height: 24130, category: .envelope),
        .init(pwgName: "na_monarch_3.875x7.5in", width: 9843, height: 19050, category: .envelope),
        // Photo
        .init(pwgName: "na_index-4x6_4x6in", width: 10160, height: 15240, category: .photo),
        .init(pwgName: "om_small-photo_100x150mm", width: 10000, height: 15000, category: .photo),
        .init(pwgName: "na_5x7_5x7in", width: 12700, height: 17780, category: .photo),
        .init(pwgName: "oe_photo-l_3.5x5in", width: 8890, height: 12700, category: .photo),
        .init(pwgName: "om_photo-13x18_130x180mm", width: 13000, height: 18000, category: .photo),
        // Labels / rolls
        .init(pwgName: "oe_4x6-label_4x6in", width: 10160, height: 15240, category: .label),
        .init(pwgName: "om_label-62x100_62x100mm", width: 6200, height: 10000, category: .label),
        .init(pwgName: "om_label-57x32_57x32mm", width: 5700, height: 3200, category: .label),
        .init(pwgName: "om_receipt-80_80x200mm", width: 8000, height: 20000, category: .label),
    ]

    static let names: [String: () -> String] = [
        "iso_a3_297x420mm": { "A3" },
        "iso_a4_210x297mm": { "A4" },
        "iso_a5_148x210mm": { "A5" },
        "iso_a6_105x148mm": { "A6" },
        "iso_b5_176x250mm": { "B5 (ISO)" },
        "jis_b5_182x257mm": { "B5 (JIS)" },
        "na_letter_8.5x11in": { "US Letter" },
        "na_legal_8.5x14in": { "US Legal" },
        "na_ledger_11x17in": { "Tabloid / Ledger" },
        "na_executive_7.25x10.5in": { "Executive" },
        "na_invoice_5.5x8.5in": { "Statement" },
        "iso_dl_110x220mm": { String(localized: "Envelope DL") },
        "iso_c5_162x229mm": { String(localized: "Envelope C5") },
        "iso_c6_114x162mm": { String(localized: "Envelope C6") },
        "na_number-10_4.125x9.5in": { String(localized: "Envelope #10") },
        "na_monarch_3.875x7.5in": { String(localized: "Envelope Monarch") },
        "na_index-4x6_4x6in": { String(localized: "Photo 4×6\"") },
        "om_small-photo_100x150mm": { String(localized: "Photo 10×15 cm") },
        "na_5x7_5x7in": { String(localized: "Photo 5×7\"") },
        "oe_photo-l_3.5x5in": { String(localized: "Photo L (3.5×5\")") },
        "om_photo-13x18_130x180mm": { String(localized: "Photo 13×18 cm") },
        "oe_4x6-label_4x6in": { String(localized: "Shipping label 4×6\"") },
        "om_label-62x100_62x100mm": { String(localized: "Label 62×100 mm") },
        "om_label-57x32_57x32mm": { String(localized: "Label 57×32 mm") },
        "om_receipt-80_80x200mm": { String(localized: "Receipt 80 mm") },
    ]

    static func size(named name: String) -> MediaSize? {
        all.first { $0.pwgName == name }
    }

    /// Finds a known size that matches the dimensions (±1 mm, either orientation).
    static func match(width: Int, height: Int, in candidates: [MediaSize] = all) -> (size: MediaSize, landscape: Bool)? {
        func close(_ a: Int, _ b: Int) -> Bool { abs(a - b) <= 100 }
        for s in candidates {
            if close(s.width, width), close(s.height, height) { return (s, false) }
        }
        for s in candidates {
            if close(s.width, height), close(s.height, width) { return (s, true) }
        }
        return nil
    }

    static func custom(widthMM: Double, heightMM: Double) -> MediaSize {
        let w = Int((widthMM * 100).rounded()), h = Int((heightMM * 100).rounded())
        let ws = mmToken(w), hs = mmToken(h)
        return MediaSize(pwgName: "om_custom-\(ws)x\(hs)mm_\(ws)x\(hs)mm", width: w, height: h, category: .custom)
    }

    private static func mmToken(_ hundredths: Int) -> String {
        hundredths % 100 == 0 ? String(hundredths / 100) : String(format: "%.2f", Double(hundredths) / 100)
            .replacingOccurrences(of: "0+$", with: "", options: .regularExpression)
    }

    /// Formats hundredths of mm as a localized decimal string ("210", "4.2" / "4,2").
    static func mm(_ hundredths: Int) -> String {
        let value = Double(hundredths) / 100
        return value.formatted(.number.precision(.fractionLength(0 ... 1)))
    }

    /// Describes a size like "A4 portrait (210 × 297 mm)".
    static func describe(width: Int, height: Int) -> String {
        let dims = "\(mm(width)) × \(mm(height)) mm"
        if let (s, landscape) = match(width: width, height: height) {
            return landscape
                ? String(localized: "\(s.displayName) landscape (\(dims))")
                : String(localized: "\(s.displayName) portrait (\(dims))")
        }
        return String(localized: "Custom (\(dims))")
    }

    /// Parses dimensions out of a PWG self-describing media name such as `iso_a4_210x297mm`.
    static func dimensions(fromPWGName name: String) -> (width: Int, height: Int)? {
        guard let last = name.split(separator: "_").last else { return nil }
        let unitIsInch = last.hasSuffix("in")
        guard unitIsInch || last.hasSuffix("mm") else { return nil }
        let parts = last.dropLast(2).split(separator: "x")
        guard parts.count == 2, let w = Double(parts[0]), let h = Double(parts[1]) else { return nil }
        let factor = unitIsInch ? 2540.0 : 100.0
        return (Int((w * factor).rounded()), Int((h * factor).rounded()))
    }
}

/// Human-readable labels for common IPP keywords and enums.
enum IPPLabels {
    static let mediaSourceKeys = ["auto", "main", "tray-1", "tray-2", "tray-3", "manual", "by-pass-tray", "envelope", "photo", "roll"]
    static let mediaTypeKeys = ["stationery", "stationery-letterhead", "stationery-recycled", "cardstock",
                                "photographic-glossy", "photographic-matte", "labels", "envelope", "transparency"]

    static func mediaSource(_ k: String) -> String {
        switch k {
        case "auto": return String(localized: "Automatic")
        case "main": return String(localized: "Main tray")
        case "tray-1": return String(localized: "Tray 1")
        case "tray-2": return String(localized: "Tray 2")
        case "tray-3": return String(localized: "Tray 3")
        case "manual": return String(localized: "Manual feed")
        case "by-pass-tray": return String(localized: "Bypass tray")
        case "envelope": return String(localized: "Envelope feeder")
        case "photo": return String(localized: "Photo tray")
        case "roll": return String(localized: "Roll")
        default: return k
        }
    }

    static func mediaType(_ k: String) -> String {
        switch k {
        case "stationery": return String(localized: "Plain paper")
        case "stationery-letterhead": return String(localized: "Letterhead")
        case "stationery-recycled": return String(localized: "Recycled paper")
        case "cardstock": return String(localized: "Cardstock")
        case "photographic-glossy": return String(localized: "Photo paper, glossy")
        case "photographic-matte": return String(localized: "Photo paper, matte")
        case "labels": return String(localized: "Labels")
        case "envelope": return String(localized: "Envelope")
        case "transparency": return String(localized: "Transparency")
        default: return k
        }
    }

    static func sides(_ k: String) -> String {
        switch k {
        case "one-sided": return String(localized: "One-sided")
        case "two-sided-long-edge": return String(localized: "Two-sided, long edge")
        case "two-sided-short-edge": return String(localized: "Two-sided, short edge")
        default: return k
        }
    }

    static func colorMode(_ k: String) -> String {
        switch k {
        case "color": return String(localized: "Color")
        case "monochrome": return String(localized: "Black & white (grayscale)")
        case "auto": return String(localized: "Automatic")
        case "auto-monochrome": return String(localized: "Automatic black & white")
        case "bi-level", "process-bi-level": return String(localized: "Black & white (1 bit)")
        case "process-monochrome": return String(localized: "Black & white (process)")
        case "highlight": return String(localized: "Highlight color")
        default: return k
        }
    }

    static func orientation(_ v: Int) -> String {
        switch v {
        case 3: return String(localized: "Portrait")
        case 4: return String(localized: "Landscape")
        case 5: return String(localized: "Reverse landscape")
        case 6: return String(localized: "Reverse portrait")
        case 7: return String(localized: "None (automatic)")
        default: return String(localized: "Unknown")
        }
    }

    static func quality(_ v: Int) -> String {
        switch v {
        case 3: return String(localized: "Draft")
        case 4: return String(localized: "Normal")
        case 5: return String(localized: "High")
        default: return String(localized: "Unknown")
        }
    }

    static func finishing(_ v: Int) -> String {
        switch v {
        case 3: return String(localized: "None")
        case 4: return String(localized: "Staple")
        case 5: return String(localized: "Punch")
        case 6: return String(localized: "Cover")
        case 7: return String(localized: "Bind")
        case 8: return String(localized: "Saddle stitch")
        case 20: return String(localized: "Staple top left")
        case 21: return String(localized: "Staple bottom left")
        case 22: return String(localized: "Staple top right")
        case 23: return String(localized: "Staple bottom right")
        default: return String(localized: "Finishing")
        }
    }

    static func collation(_ k: String) -> String {
        switch k {
        case "separate-documents-collated-copies": return String(localized: "Collated")
        case "separate-documents-uncollated-copies": return String(localized: "Uncollated")
        case "single-document": return String(localized: "Single document")
        case "single-document-new-sheet": return String(localized: "Single document, new sheet")
        default: return k
        }
    }

    static func scaling(_ k: String) -> String {
        switch k {
        case "auto": return String(localized: "Automatic")
        case "auto-fit": return String(localized: "Auto fit")
        case "fill": return String(localized: "Fill")
        case "fit": return String(localized: "Fit")
        case "none": return String(localized: "None (actual size)")
        default: return k
        }
    }
}
