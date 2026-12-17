import Foundation

enum IPPParseError: Error, LocalizedError {
    case truncated
    case malformed(String)

    var errorDescription: String? {
        switch self {
        case .truncated: return String(localized: "IPP message is truncated")
        case .malformed(let s): return String(localized: "Malformed IPP message: \(s)")
        }
    }
}

/// Decodes binary IPP messages (RFC 8010), including nested collections.
struct IPPParser {
    private let bytes: [UInt8]
    private var pos = 0

    private init(_ bytes: [UInt8]) { self.bytes = bytes }

    /// Parses an IPP message. Returns the message and the offset at which document data starts.
    static func parse(_ bytes: [UInt8]) throws -> (message: IPPMessage, bodyOffset: Int) {
        var parser = IPPParser(bytes)
        let message = try parser.parseMessage()
        return (message, parser.pos)
    }

    private mutating func u8() throws -> UInt8 {
        guard pos < bytes.count else { throw IPPParseError.truncated }
        defer { pos += 1 }
        return bytes[pos]
    }

    private mutating func u16() throws -> Int {
        let a = try u8(), b = try u8()
        return Int(a) << 8 | Int(b)
    }

    private mutating func take(_ n: Int) throws -> [UInt8] {
        guard n >= 0, pos + n <= bytes.count else { throw IPPParseError.truncated }
        defer { pos += n }
        return Array(bytes[pos ..< pos + n])
    }

    private mutating func parseMessage() throws -> IPPMessage {
        let major = try u8(), minor = try u8()
        let code = UInt16(try u16())
        let requestID = Self.int32(try take(4))
        var groups: [IPPAttributeGroup] = []

        while true {
            let tag = try u8()
            if tag == IPPTag.end { break }
            if tag < 0x10 {
                groups.append(IPPAttributeGroup(tag: tag))
                continue
            }
            if groups.isEmpty { groups.append(IPPAttributeGroup(tag: IPPTag.operationGroup)) }

            let nameLength = try u16()
            let name = String(decoding: try take(nameLength), as: UTF8.self)
            let valueLength = try u16()
            let raw = try take(valueLength)
            let value: IPPValue = tag == IPPTag.begCollection
                ? .collection(try parseCollectionMembers())
                : try Self.decode(tag: tag, raw)

            var group = groups.removeLast()
            if nameLength == 0, !group.attributes.isEmpty {
                group.attributes[group.attributes.count - 1].values.append(value)
            } else {
                group.attributes.append(IPPAttribute(name: name, values: [value]))
            }
            groups.append(group)
        }

        return IPPMessage(versionMajor: major, versionMinor: minor, code: code, requestID: requestID, groups: groups)
    }

    private mutating func parseCollectionMembers() throws -> [IPPAttribute] {
        var members: [IPPAttribute] = []
        while true {
            let tag = try u8()
            let nameLength = try u16()
            _ = try take(nameLength)
            let valueLength = try u16()
            let raw = try take(valueLength)

            switch tag {
            case IPPTag.endCollection:
                return members
            case IPPTag.memberAttrName:
                members.append(IPPAttribute(name: String(decoding: raw, as: UTF8.self), values: []))
            default:
                let value: IPPValue = tag == IPPTag.begCollection
                    ? .collection(try parseCollectionMembers())
                    : try Self.decode(tag: tag, raw)
                guard !members.isEmpty else { throw IPPParseError.malformed("collection value without member name") }
                members[members.count - 1].values.append(value)
            }
        }
    }

    static func int32<C: Collection>(_ b: C) -> Int32 where C.Element == UInt8 {
        var v: UInt32 = 0
        for x in b { v = v << 8 | UInt32(x) }
        return Int32(bitPattern: v)
    }

    static func decode(tag: UInt8, _ raw: [UInt8]) throws -> IPPValue {
        switch tag {
        case 0x10 ... 0x1F:
            return .outOfBand(tag)
        case IPPTag.integer:
            return .integer(int32(raw))
        case IPPTag.enumeration:
            return .enumeration(int32(raw))
        case IPPTag.boolean:
            return .boolean((raw.first ?? 0) != 0)
        case IPPTag.dateTime:
            return .dateTime(raw)
        case IPPTag.resolution:
            guard raw.count == 9 else { throw IPPParseError.malformed("resolution") }
            return .resolution(int32(raw[0 ..< 4]), int32(raw[4 ..< 8]), raw[8])
        case IPPTag.rangeOfInteger:
            guard raw.count == 8 else { throw IPPParseError.malformed("rangeOfInteger") }
            return .range(int32(raw[0 ..< 4]), int32(raw[4 ..< 8]))
        case IPPTag.textWithLanguage, IPPTag.nameWithLanguage:
            guard raw.count >= 4 else { throw IPPParseError.malformed("withLanguage") }
            let langLength = Int(raw[0]) << 8 | Int(raw[1])
            guard raw.count >= 4 + langLength else { throw IPPParseError.malformed("withLanguage") }
            let lang = String(decoding: raw[2 ..< 2 + langLength], as: UTF8.self)
            let textStart = 2 + langLength + 2
            let text = String(decoding: raw[min(textStart, raw.count)...], as: UTF8.self)
            return .stringWithLanguage(tag, language: lang, text)
        case 0x40 ... 0x4F:
            return .string(tag, String(decoding: raw, as: UTF8.self))
        default:
            return .octets(tag, raw)
        }
    }
}

/// Encodes IPP messages.
struct IPPEncoder {
    private var out: [UInt8] = []

    static func encode(_ message: IPPMessage) -> [UInt8] {
        var e = IPPEncoder()
        e.out.reserveCapacity(4096)
        e.out += [message.versionMajor, message.versionMinor]
        e.u16(Int(message.code))
        e.i32(message.requestID)
        for group in message.groups {
            e.out.append(group.tag)
            for attribute in group.attributes { e.write(attribute) }
        }
        e.out.append(IPPTag.end)
        return e.out
    }

    private mutating func u16(_ v: Int) { out += [UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)] }
    private mutating func i32(_ v: Int32) {
        let u = UInt32(bitPattern: v)
        out += [UInt8(u >> 24), UInt8((u >> 16) & 0xFF), UInt8((u >> 8) & 0xFF), UInt8(u & 0xFF)]
    }

    private mutating func write(_ attribute: IPPAttribute) {
        for (i, value) in attribute.values.enumerated() {
            writeValue(value, name: i == 0 ? attribute.name : "")
        }
    }

    private mutating func writeValue(_ value: IPPValue, name: String) {
        let nameBytes = Array(name.utf8)
        out.append(value.tag)
        u16(nameBytes.count)
        out += nameBytes

        switch value {
        case .integer(let i), .enumeration(let i):
            u16(4); i32(i)
        case .boolean(let b):
            u16(1); out.append(b ? 1 : 0)
        case .string(_, let s):
            let b = Array(s.utf8); u16(b.count); out += b
        case .stringWithLanguage(_, let lang, let s):
            let l = Array(lang.utf8), b = Array(s.utf8)
            u16(4 + l.count + b.count); u16(l.count); out += l; u16(b.count); out += b
        case .octets(_, let b), .dateTime(let b):
            u16(b.count); out += b
        case .resolution(let x, let y, let units):
            u16(9); i32(x); i32(y); out.append(units)
        case .range(let lo, let hi):
            u16(8); i32(lo); i32(hi)
        case .outOfBand:
            u16(0)
        case .collection(let members):
            u16(0)
            for member in members {
                let memberName = Array(member.name.utf8)
                out.append(IPPTag.memberAttrName); u16(0); u16(memberName.count); out += memberName
                for v in member.values { writeValue(v, name: "") }
            }
            out.append(IPPTag.endCollection); u16(0); u16(0)
        }
    }
}
