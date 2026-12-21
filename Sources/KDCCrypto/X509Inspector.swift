import Foundation

public enum X509ParseError: Error, Equatable, Sendable {
    case truncated
    case invalidLength
    case invalidStructure(String)
    case missingCommonName
    case invalidDate
}

/// Minimal DER TLV node used by the certificate inspector.
struct DERNode {
    let tag: UInt8
    let content: Data
    let raw: Data
}

enum DERReader {
    static func parse(_ data: Data) throws -> DERNode {
        var cursor = data.startIndex
        let node = try parseNode(data, cursor: &cursor)
        return node
    }

    static func parseChildren(_ node: DERNode) throws -> [DERNode] {
        var children: [DERNode] = []
        var cursor = node.content.startIndex
        while cursor < node.content.endIndex {
            children.append(try parseNode(node.content, cursor: &cursor))
        }
        return children
    }

    private static func parseNode(_ data: Data, cursor: inout Data.Index) throws -> DERNode {
        guard cursor < data.endIndex else { throw X509ParseError.truncated }
        let start = cursor
        let tag = data[cursor]
        cursor = data.index(after: cursor)
        guard cursor < data.endIndex else { throw X509ParseError.truncated }
        let firstLength = data[cursor]
        cursor = data.index(after: cursor)

        var length = 0
        if firstLength & 0x80 == 0 {
            length = Int(firstLength)
        } else {
            let count = Int(firstLength & 0x7F)
            guard count > 0, count <= 4 else { throw X509ParseError.invalidLength }
            guard data.distance(from: cursor, to: data.endIndex) >= count else {
                throw X509ParseError.truncated
            }
            for _ in 0..<count {
                length = (length << 8) | Int(data[cursor])
                cursor = data.index(after: cursor)
            }
        }
        guard data.distance(from: cursor, to: data.endIndex) >= length else {
            throw X509ParseError.truncated
        }
        let contentStart = cursor
        let contentEnd = data.index(cursor, offsetBy: length)
        cursor = contentEnd
        let raw = data.subdata(in: start..<contentEnd)
        let content = data.subdata(in: contentStart..<contentEnd)
        return DERNode(tag: tag, content: content, raw: raw)
    }
}

public struct X509Info: Sendable, Equatable {
    public let commonName: String
    public let tbsDER: Data
    public let signature: Data
    public let publicKeySPKI: Data
    public let notBefore: Date
    public let notAfter: Date
}

public enum X509Inspector {
    private static let commonNameOID: [UInt8] = [0x55, 0x04, 0x03]

    public static func inspect(certificateDER: Data) throws -> X509Info {
        let certificate = try DERReader.parse(certificateDER)
        guard certificate.tag == 0x30 else {
            throw X509ParseError.invalidStructure("certificate is not a SEQUENCE")
        }
        let certChildren = try DERReader.parseChildren(certificate)
        guard certChildren.count == 3 else {
            throw X509ParseError.invalidStructure("certificate must have 3 elements")
        }
        let tbs = certChildren[0]
        let signatureNode = certChildren[2]
        guard tbs.tag == 0x30, signatureNode.tag == 0x03 else {
            throw X509ParseError.invalidStructure("unexpected certificate layout")
        }

        let tbsChildren = try DERReader.parseChildren(tbs)
        let offset = tbsChildren.first?.tag == 0xA0 ? 1 : 0
        guard tbsChildren.count >= offset + 6 else {
            throw X509ParseError.invalidStructure("tbsCertificate too short")
        }
        let validityNode = tbsChildren[offset + 3]
        let subjectNode = tbsChildren[offset + 4]
        let spkiNode = tbsChildren[offset + 5]

        let commonName = try parseCommonName(subjectNode)
        let (notBefore, notAfter) = try parseValidity(validityNode)
        guard signatureNode.content.count > 1 else {
            throw X509ParseError.invalidStructure("empty signature")
        }
        let signature = signatureNode.content.dropFirst()
        return X509Info(
            commonName: commonName,
            tbsDER: tbs.raw,
            signature: Data(signature),
            publicKeySPKI: spkiNode.raw,
            notBefore: notBefore,
            notAfter: notAfter
        )
    }

    private static func parseCommonName(_ subject: DERNode) throws -> String {
        guard subject.tag == 0x30 else {
            throw X509ParseError.invalidStructure("subject is not a SEQUENCE")
        }
        let sets = try DERReader.parseChildren(subject)
        for setNode in sets where setNode.tag == 0x31 {
            let attributeSequences = try DERReader.parseChildren(setNode)
            for attribute in attributeSequences where attribute.tag == 0x30 {
                let pair = try DERReader.parseChildren(attribute)
                guard pair.count == 2, pair[0].tag == 0x06 else { continue }
                if Array(pair[0].content) == commonNameOID {
                    guard pair[1].tag == 0x0C || pair[1].tag == 0x13 || pair[1].tag == 0x16,
                          let value = String(data: pair[1].content, encoding: .utf8) else {
                        throw X509ParseError.invalidStructure("unsupported CN string type")
                    }
                    return value
                }
            }
        }
        throw X509ParseError.missingCommonName
    }

    private static func parseValidity(_ node: DERNode) throws -> (Date, Date) {
        guard node.tag == 0x30 else {
            throw X509ParseError.invalidStructure("validity is not a SEQUENCE")
        }
        let children = try DERReader.parseChildren(node)
        guard children.count == 2 else {
            throw X509ParseError.invalidStructure("validity must have two dates")
        }
        return (try parseDate(children[0]), try parseDate(children[1]))
    }

    private static func parseDate(_ node: DERNode) throws -> Date {
        guard let string = String(data: node.content, encoding: .ascii) else {
            throw X509ParseError.invalidDate
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        switch node.tag {
        case 0x17:
            formatter.dateFormat = "yyMMddHHmmss'Z'"
        case 0x18:
            formatter.dateFormat = "yyyyMMddHHmmss'Z'"
        default:
            throw X509ParseError.invalidDate
        }
        guard let date = formatter.date(from: string) else {
            throw X509ParseError.invalidDate
        }
        return date
    }
}
