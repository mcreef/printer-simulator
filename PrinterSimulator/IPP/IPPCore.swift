import Foundation

// MARK: - Tags

/// IPP value and delimiter tags (RFC 8010).
enum IPPTag {
    // Delimiter tags
    static let operationGroup: UInt8 = 0x01
    static let jobGroup: UInt8 = 0x02
    static let end: UInt8 = 0x03
    static let printerGroup: UInt8 = 0x04
    static let unsupportedGroup: UInt8 = 0x05
    static let documentGroup: UInt8 = 0x09

    // Out-of-band
    static let unsupported: UInt8 = 0x10
    static let unknown: UInt8 = 0x12
    static let noValue: UInt8 = 0x13

    // Integer types
    static let integer: UInt8 = 0x21
    static let boolean: UInt8 = 0x22
    static let enumeration: UInt8 = 0x23

    // Octet string types
    static let octetString: UInt8 = 0x30
    static let dateTime: UInt8 = 0x31
    static let resolution: UInt8 = 0x32
    static let rangeOfInteger: UInt8 = 0x33
    static let begCollection: UInt8 = 0x34
    static let textWithLanguage: UInt8 = 0x35
    static let nameWithLanguage: UInt8 = 0x36
    static let endCollection: UInt8 = 0x37

    // Character string types
    static let text: UInt8 = 0x41
    static let name: UInt8 = 0x42
    static let keyword: UInt8 = 0x44
    static let uri: UInt8 = 0x45
    static let uriScheme: UInt8 = 0x46
    static let charset: UInt8 = 0x47
    static let naturalLanguage: UInt8 = 0x48
    static let mimeMediaType: UInt8 = 0x49
    static let memberAttrName: UInt8 = 0x4A

    static func syntaxName(_ tag: UInt8) -> String {
        switch tag {
        case unsupported: return "unsupported"
        case unknown: return "unknown"
        case noValue: return "no-value"
        case integer: return "integer"
        case boolean: return "boolean"
        case enumeration: return "enum"
        case octetString: return "octetString"
        case dateTime: return "dateTime"
        case resolution: return "resolution"
        case rangeOfInteger: return "rangeOfInteger"
        case begCollection: return "collection"
        case textWithLanguage: return "textWithLanguage"
        case nameWithLanguage: return "nameWithLanguage"
        case text: return "text"
        case name: return "name"
        case keyword: return "keyword"
        case uri: return "uri"
        case uriScheme: return "uriScheme"
        case charset: return "charset"
        case naturalLanguage: return "naturalLanguage"
        case mimeMediaType: return "mimeMediaType"
        default: return String(format: "0x%02X", tag)
        }
    }

    static func groupName(_ tag: UInt8) -> String {
        switch tag {
        case operationGroup: return "operation"
        case jobGroup: return "job"
        case printerGroup: return "printer"
        case unsupportedGroup: return "unsupported"
        case documentGroup: return "document"
        default: return String(format: "group-0x%02X", tag)
        }
    }
}

// MARK: - Operations & status codes

enum IPPOperation {
    static let printJob: UInt16 = 0x0002
    static let validateJob: UInt16 = 0x0004
    static let createJob: UInt16 = 0x0005
    static let sendDocument: UInt16 = 0x0006
    static let cancelJob: UInt16 = 0x0008
    static let getJobAttributes: UInt16 = 0x0009
    static let getJobs: UInt16 = 0x000A
    static let getPrinterAttributes: UInt16 = 0x000B
    static let cancelMyJobs: UInt16 = 0x0039
    static let closeJob: UInt16 = 0x003B
    static let identifyPrinter: UInt16 = 0x003C

    static let supported: [UInt16] = [
        printJob, validateJob, createJob, sendDocument, cancelJob,
        getJobAttributes, getJobs, getPrinterAttributes, cancelMyJobs, closeJob, identifyPrinter,
    ]

    static func name(_ code: UInt16) -> String {
        switch code {
        case printJob: return "Print-Job"
        case validateJob: return "Validate-Job"
        case createJob: return "Create-Job"
        case sendDocument: return "Send-Document"
        case cancelJob: return "Cancel-Job"
        case getJobAttributes: return "Get-Job-Attributes"
        case getJobs: return "Get-Jobs"
        case getPrinterAttributes: return "Get-Printer-Attributes"
        case cancelMyJobs: return "Cancel-My-Jobs"
        case closeJob: return "Close-Job"
        case identifyPrinter: return "Identify-Printer"
        default: return String(format: "Operation 0x%04X", code)
        }
    }
}

enum IPPStatus {
    static let ok: UInt16 = 0x0000
    static let badRequest: UInt16 = 0x0400
    static let notFound: UInt16 = 0x0406
    static let notPossible: UInt16 = 0x0404
    static let operationNotSupported: UInt16 = 0x0501
    static let versionNotSupported: UInt16 = 0x0503
    static let notAcceptingJobs: UInt16 = 0x0506
}

// MARK: - Values & attributes

indirect enum IPPValue: Equatable {
    case integer(Int32)
    case enumeration(Int32)
    case boolean(Bool)
    case string(UInt8, String)
    case stringWithLanguage(UInt8, language: String, String)
    case octets(UInt8, [UInt8])
    case dateTime([UInt8])
    case resolution(Int32, Int32, UInt8)
    case range(Int32, Int32)
    case collection([IPPAttribute])
    case outOfBand(UInt8)

    var tag: UInt8 {
        switch self {
        case .integer: return IPPTag.integer
        case .enumeration: return IPPTag.enumeration
        case .boolean: return IPPTag.boolean
        case .string(let t, _): return t
        case .stringWithLanguage(let t, _, _): return t
        case .octets(let t, _): return t
        case .dateTime: return IPPTag.dateTime
        case .resolution: return IPPTag.resolution
        case .range: return IPPTag.rangeOfInteger
        case .collection: return IPPTag.begCollection
        case .outOfBand(let t): return t
        }
    }

    var stringValue: String? {
        switch self {
        case .string(_, let s): return s
        case .stringWithLanguage(_, _, let s): return s
        default: return nil
        }
    }

    var intValue: Int? {
        switch self {
        case .integer(let i), .enumeration(let i): return Int(i)
        default: return nil
        }
    }

    var boolValue: Bool? {
        if case .boolean(let b) = self { return b }
        return nil
    }

    var collectionValue: [IPPAttribute]? {
        if case .collection(let c) = self { return c }
        return nil
    }

    var displayString: String {
        switch self {
        case .integer(let i), .enumeration(let i): return String(i)
        case .boolean(let b): return b ? "true" : "false"
        case .string(_, let s): return s
        case .stringWithLanguage(_, let lang, let s): return "\(s) [\(lang)]"
        case .octets(_, let b):
            let hex = b.prefix(32).map { String(format: "%02x", $0) }.joined()
            return b.count > 32 ? "0x\(hex)… (\(b.count) bytes)" : "0x\(hex)"
        case .dateTime(let b): return IPPValue.formatDateTime(b)
        case .resolution(let x, let y, let units):
            let u = units == 4 ? "dpcm" : "dpi"
            return x == y ? "\(x)\(u)" : "\(x)x\(y)\(u)"
        case .range(let a, let b): return "\(a)-\(b)"
        case .collection(let members):
            let inner = members.map { m in
                "\(m.name)=\(m.values.map(\.displayString).joined(separator: ","))"
            }.joined(separator: " ")
            return "{\(inner)}"
        case .outOfBand(let t): return IPPTag.syntaxName(t)
        }
    }

    static func formatDateTime(_ b: [UInt8]) -> String {
        guard b.count >= 11 else { return "(invalid dateTime)" }
        let year = Int(b[0]) << 8 | Int(b[1])
        let dir = b[8] == UInt8(ascii: "-") ? "-" : "+"
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02d%@%02d%02d",
                      year, b[2], b[3], b[4], b[5], b[6], dir, b[9], b[10])
    }

    static func dateTime(_ date: Date) -> IPPValue {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second, .nanosecond], from: date)
        let year = c.year ?? 1970
        return .dateTime([
            UInt8(year >> 8), UInt8(year & 0xFF), UInt8(c.month ?? 1), UInt8(c.day ?? 1),
            UInt8(c.hour ?? 0), UInt8(c.minute ?? 0), UInt8(c.second ?? 0),
            UInt8((c.nanosecond ?? 0) / 100_000_000), UInt8(ascii: "+"), 0, 0,
        ])
    }
}

struct IPPAttribute: Equatable {
    var name: String
    var values: [IPPValue]

    var first: IPPValue? { values.first }

    /// Finds a member of a collection value (first value only).
    func member(_ name: String) -> IPPAttribute? {
        first?.collectionValue?.first { $0.name == name }
    }

    var displayString: String { values.map(\.displayString).joined(separator: ", ") }
    var syntaxName: String {
        let tags = Array(Set(values.map(\.tag)))
        return tags.count == 1 ? IPPTag.syntaxName(tags[0]) : tags.map(IPPTag.syntaxName).sorted().joined(separator: "|")
    }
}

extension Array where Element == IPPAttribute {
    subscript(_ name: String) -> IPPAttribute? { first { $0.name == name } }
}

struct IPPAttributeGroup: Equatable {
    var tag: UInt8
    var attributes: [IPPAttribute] = []
    subscript(_ name: String) -> IPPAttribute? { attributes[name] }
}

struct IPPMessage: Equatable {
    var versionMajor: UInt8 = 2
    var versionMinor: UInt8 = 0
    /// Operation id (request) or status code (response).
    var code: UInt16
    var requestID: Int32
    var groups: [IPPAttributeGroup] = []

    func group(_ tag: UInt8) -> IPPAttributeGroup? { groups.first { $0.tag == tag } }

    var operationAttributes: [IPPAttribute] { group(IPPTag.operationGroup)?.attributes ?? [] }
    var jobAttributes: [IPPAttribute] { group(IPPTag.jobGroup)?.attributes ?? [] }
}

// MARK: - Convenience builders

extension IPPAttribute {
    static func keyword(_ n: String, _ v: [String]) -> IPPAttribute { .init(name: n, values: v.map { .string(IPPTag.keyword, $0) }) }
    static func keyword(_ n: String, _ v: String) -> IPPAttribute { keyword(n, [v]) }
    static func text(_ n: String, _ v: String) -> IPPAttribute { .init(name: n, values: [.string(IPPTag.text, v)]) }
    static func nameValue(_ n: String, _ v: [String]) -> IPPAttribute { .init(name: n, values: v.map { .string(IPPTag.name, $0) }) }
    static func uri(_ n: String, _ v: [String]) -> IPPAttribute { .init(name: n, values: v.map { .string(IPPTag.uri, $0) }) }
    static func uri(_ n: String, _ v: String) -> IPPAttribute { uri(n, [v]) }
    static func charset(_ n: String, _ v: [String]) -> IPPAttribute { .init(name: n, values: v.map { .string(IPPTag.charset, $0) }) }
    static func language(_ n: String, _ v: [String]) -> IPPAttribute { .init(name: n, values: v.map { .string(IPPTag.naturalLanguage, $0) }) }
    static func mimeType(_ n: String, _ v: [String]) -> IPPAttribute { .init(name: n, values: v.map { .string(IPPTag.mimeMediaType, $0) }) }
    static func integer(_ n: String, _ v: [Int]) -> IPPAttribute { .init(name: n, values: v.map { .integer(Int32($0)) }) }
    static func integer(_ n: String, _ v: Int) -> IPPAttribute { integer(n, [v]) }
    static func enumeration(_ n: String, _ v: [Int]) -> IPPAttribute { .init(name: n, values: v.map { .enumeration(Int32($0)) }) }
    static func enumeration(_ n: String, _ v: Int) -> IPPAttribute { enumeration(n, [v]) }
    static func boolean(_ n: String, _ v: Bool) -> IPPAttribute { .init(name: n, values: [.boolean(v)]) }
    static func range(_ n: String, _ lo: Int, _ hi: Int) -> IPPAttribute { .init(name: n, values: [.range(Int32(lo), Int32(hi))]) }
    static func resolution(_ n: String, _ dpis: [Int]) -> IPPAttribute { .init(name: n, values: dpis.map { .resolution(Int32($0), Int32($0), 3) }) }
    static func collection(_ n: String, _ v: [[IPPAttribute]]) -> IPPAttribute { .init(name: n, values: v.map { .collection($0) }) }
    static func noValue(_ n: String) -> IPPAttribute { .init(name: n, values: [.outOfBand(IPPTag.noValue)]) }
}
