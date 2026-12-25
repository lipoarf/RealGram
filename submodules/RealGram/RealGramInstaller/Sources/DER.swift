import Foundation

/// The little of ASN.1 a code signature needs.
enum DER {
    static func encode(_ tag: UInt8, _ content: Data) -> Data {
        var result = Data([tag])
        if content.count < 0x80 {
            result.append(UInt8(content.count))
        } else {
            var length: [UInt8] = []
            var rest = content.count
            while rest > 0 {
                length.insert(UInt8(rest & 0xff), at: 0)
                rest >>= 8
            }
            result.append(0x80 | UInt8(length.count))
            result.append(contentsOf: length)
        }
        result.append(content)
        return result
    }

    static func sequence(_ items: [Data]) -> Data {
        return self.encode(0x30, self.joined(items))
    }

    /// DER wants a set's members in the order of their bytes.
    static func setContent(_ items: [Data]) -> Data {
        return self.joined(items.sorted(by: { $0.lexicographicallyPrecedes($1) }))
    }

    static func set(_ items: [Data]) -> Data {
        return self.encode(0x31, self.setContent(items))
    }

    static func integer(_ value: Int) -> Data {
        var bytes: [UInt8] = []
        var rest = value
        repeat {
            bytes.insert(UInt8(truncatingIfNeeded: rest), at: 0)
            rest >>= 8
        } while !((rest == 0 && bytes[0] < 0x80) || (rest == -1 && bytes[0] >= 0x80))
        return self.encode(0x02, Data(bytes))
    }

    static func octets(_ value: Data) -> Data {
        return self.encode(0x04, value)
    }

    static func string(_ value: String) -> Data {
        return self.encode(0x0c, Data(value.utf8))
    }

    static let null = Data([0x05, 0x00])

    static func objectIdentifier(_ value: String) -> Data {
        return self.encode(0x06, self.objectIdentifierContent(value))
    }

    static func objectIdentifierContent(_ value: String) -> Data {
        let parts = value.split(separator: ".").compactMap { Int($0) }
        var result = Data([UInt8(parts[0] * 40 + parts[1])])
        for part in parts.dropFirst(2) {
            var bytes = [UInt8(part & 0x7f)]
            var rest = part >> 7
            while rest > 0 {
                bytes.insert(UInt8(rest & 0x7f) | 0x80, at: 0)
                rest >>= 7
            }
            result.append(contentsOf: bytes)
        }
        return result
    }

    private static func joined(_ items: [Data]) -> Data {
        var result = Data()
        for item in items {
            result.append(item)
        }
        return result
    }

    struct Element {
        var tag: UInt8
        /// The element with its header.
        var full: Data
        var content: Data

        var children: [Element] {
            return (try? DER.parse(self.content)) ?? []
        }
    }

    /// The elements `data` consists of. Reads lengths left open too: Apple's codesign writes them in a signature.
    static func parse(_ data: Data) throws -> [Element] {
        let bytes = [UInt8](data)
        var result: [Element] = []
        var offset = 0
        while offset < bytes.count {
            let element = try self.element(bytes, at: offset, depth: 0)
            result.append(Element(tag: bytes[offset], full: Data(bytes[offset ..< element.end]), content: Data(bytes[element.content])))
            offset = element.end
        }
        return result
    }

    private static func element(_ bytes: [UInt8], at start: Int, depth: Int) throws -> (content: Range<Int>, end: Int) {
        // Tags of more than one byte do not occur in what this reads.
        guard depth < 32, start + 2 <= bytes.count, bytes[start] & 0x1f != 0x1f else {
            throw RealGramInstallerError.damagedPackage("asn1")
        }
        let first = bytes[start + 1]
        var offset = start + 2
        if first == 0x80 {
            let content = offset
            while true {
                guard offset + 2 <= bytes.count else {
                    throw RealGramInstallerError.damagedPackage("asn1")
                }
                if bytes[offset] == 0 && bytes[offset + 1] == 0 {
                    return (content ..< offset, offset + 2)
                }
                offset = try self.element(bytes, at: offset, depth: depth + 1).end
            }
        }
        var length = Int(first)
        if first > 0x80 {
            let count = Int(first & 0x7f)
            guard count <= 4, offset + count <= bytes.count else {
                throw RealGramInstallerError.damagedPackage("asn1")
            }
            length = bytes[offset ..< offset + count].reduce(0, { $0 << 8 | Int($1) })
            offset += count
        }
        guard offset + length <= bytes.count else {
            throw RealGramInstallerError.damagedPackage("asn1")
        }
        return (offset ..< offset + length, offset + length)
    }
}

/// What a signature needs to know of an X.509 certificate.
struct CertificateFields {
    var serial: Data
    var issuer: Data
    var commonName: String
    /// The team's identifier in a certificate from Apple.
    var organizationalUnit: String
    var isFromApple: Bool

    init(certificate: Data) throws {
        guard let root = try DER.parse(certificate).first, let body = root.children.first else {
            throw RealGramInstallerError.unreadableCertificate("x509")
        }
        var fields = body.children
        if fields.first?.tag == 0xa0 {
            fields.removeFirst()
        }
        // serial, algorithm, issuer, validity, subject
        guard fields.count >= 5 else {
            throw RealGramInstallerError.unreadableCertificate("x509")
        }
        self.serial = fields[0].full
        self.issuer = fields[2].full
        self.commonName = CertificateFields.name(fields[4], "2.5.4.3") ?? ""
        self.organizationalUnit = CertificateFields.name(fields[4], "2.5.4.11") ?? ""
        self.isFromApple = CertificateFields.name(fields[2], "2.5.4.10") == "Apple Inc."
    }

    private static func name(_ element: DER.Element, _ identifier: String) -> String? {
        let wanted = DER.objectIdentifierContent(identifier)
        for part in element.children {
            for pair in part.children {
                let values = pair.children
                if values.count == 2, values[0].content == wanted {
                    return String(decoding: values[1].content, as: UTF8.self)
                }
            }
        }
        return nil
    }
}
