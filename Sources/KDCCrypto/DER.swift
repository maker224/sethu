import Foundation

/// Minimal ASN.1 DER encoder used to build the self-signed device certificate
/// without pulling in an external package.
enum DER {
    static func encodeLength(_ length: Int) -> Data {
        precondition(length >= 0)
        if length < 0x80 {
            return Data([UInt8(length)])
        }
        var bytes: [UInt8] = []
        var value = length
        while value > 0 {
            bytes.insert(UInt8(value & 0xFF), at: 0)
            value >>= 8
        }
        return Data([0x80 | UInt8(bytes.count)] + bytes)
    }

    static func tlv(_ tag: UInt8, _ content: Data) -> Data {
        var out = Data([tag])
        out.append(encodeLength(content.count))
        out.append(content)
        return out
    }

    static func sequence(_ items: [Data]) -> Data {
        var content = Data()
        for item in items { content.append(item) }
        return tlv(0x30, content)
    }

    static func set(_ items: [Data]) -> Data {
        var content = Data()
        for item in items { content.append(item) }
        return tlv(0x31, content)
    }

    static func integer(_ value: Int) -> Data {
        if value == 0 { return tlv(0x02, Data([0])) }
        var v = value
        var bytes: [UInt8] = []
        while v > 0 {
            bytes.insert(UInt8(v & 0xFF), at: 0)
            v >>= 8
        }
        if bytes.first.map({ $0 & 0x80 != 0 }) == true {
            bytes.insert(0, at: 0)
        }
        return tlv(0x02, Data(bytes))
    }

    /// Positive INTEGER from random bytes (high bit cleared, never zero).
    static func positiveInteger(_ randomBytes: Data) -> Data {
        var bytes = [UInt8](randomBytes)
        guard !bytes.isEmpty else { return tlv(0x02, Data([1])) }
        bytes[0] &= 0x7F
        if bytes[0] == 0 { bytes[0] = 1 }
        return tlv(0x02, Data(bytes))
    }

    static func oid(_ content: [UInt8]) -> Data {
        tlv(0x06, Data(content))
    }

    static func utf8String(_ string: String) -> Data {
        tlv(0x0C, Data(string.utf8))
    }

    static func bitString(_ bytes: Data, unusedBits: UInt8 = 0) -> Data {
        var content = Data([unusedBits])
        content.append(bytes)
        return tlv(0x03, content)
    }

    static func octetString(_ bytes: Data) -> Data {
        tlv(0x04, bytes)
    }

    static func null() -> Data {
        tlv(0x05, Data())
    }

    static func boolean(_ value: Bool) -> Data {
        tlv(0x01, Data([value ? 0xFF : 0x00]))
    }

    static func explicit(_ tagNumber: UInt8, _ content: Data) -> Data {
        tlv(0xA0 | tagNumber, content)
    }

    static func time(_ date: Date) -> Data {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        let year = Calendar(identifier: .gregorian).component(.year, from: date)
        if year >= 1950 && year <= 2049 {
            formatter.dateFormat = "yyMMddHHmmss'Z'"
            return tlv(0x17, Data(formatter.string(from: date).utf8))
        }
        formatter.dateFormat = "yyyyMMddHHmmss'Z'"
        return tlv(0x18, Data(formatter.string(from: date).utf8))
    }
}
