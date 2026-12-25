import Foundation
import CryptoKit

/// Reads and writes the signature inside an executable, in the form Apple's codesign gives it: one code directory with
/// SHA-256 hashes, the requirement, the entitlements as a plist and as DER, and a CMS signature.
enum CodeSignature {
    private enum Magic {
        static let superBlob: UInt32 = 0xfade0cc0
        static let codeDirectory: UInt32 = 0xfade0c02
        static let requirements: UInt32 = 0xfade0c01
        static let requirement: UInt32 = 0xfade0c00
        static let entitlements: UInt32 = 0xfade7171
        static let entitlementsDER: UInt32 = 0xfade7172
        static let signature: UInt32 = 0xfade0b01
    }

    private enum Slot {
        static let codeDirectory: UInt32 = 0
        static let requirements: UInt32 = 2
        static let entitlements: UInt32 = 5
        static let entitlementsDER: UInt32 = 7
        static let signature: UInt32 = 0x10000
    }

    /// What the signature of one executable says.
    struct Contents {
        var identifier: String
        /// A plist, for what runs as a process of its own.
        var entitlements: Data?
        var infoPlist: Data?
        var codeResources: Data?
    }

    /// Who signs. `chain` is the certificates above the signer's own.
    struct Signer {
        var identity: RealGramSigningIdentity
        var chain: [Data]
        var date: Date = Date()
    }

    // MARK: Reading

    /// The parts of an executable's signature by slot, without their headers.
    static func parts(of image: Data) throws -> [UInt32: Data] {
        let layout = try MachOLayout(image)
        let blob = Data(image[(image.startIndex + layout.signatureOffset) ..< (image.startIndex + layout.signatureOffset + layout.signatureSize)])
        guard blob.count >= 12, blob.bigEndian32(0) == Magic.superBlob else {
            throw RealGramInstallerError.notSigned
        }
        var result: [UInt32: Data] = [:]
        for index in 0 ..< Int(blob.bigEndian32(8)) {
            guard 12 + index * 8 + 8 <= blob.count else {
                break
            }
            let slot = blob.bigEndian32(12 + index * 8)
            let offset = Int(blob.bigEndian32(16 + index * 8))
            guard offset + 8 <= blob.count else {
                continue
            }
            let length = Int(blob.bigEndian32(offset + 4))
            if length >= 8 && offset + length <= blob.count {
                result[slot] = Data(blob[(offset + 8) ..< (offset + length)])
            }
        }
        return result
    }

    static func entitlements(of image: Data) throws -> Data? {
        return try self.parts(of: image)[Slot.entitlements]
    }

    /// Every certificate in an executable's signature.
    static func certificates(of image: Data) throws -> [Data] {
        guard let signature = try self.parts(of: image)[Slot.signature], let content = try DER.parse(signature).first?.children, content.count == 2, let signedData = content[1].children.first else {
            return []
        }
        guard let certificates = signedData.children.first(where: { $0.tag == 0xa0 }) else {
            return []
        }
        return certificates.children.filter { $0.tag == 0x30 }.map { $0.full }
    }

    // MARK: Writing

    /// `image` signed anew.
    static func sign(_ image: Data, contents: Contents, signer: Signer) throws -> Data {
        let layout = try MachOLayout(image)
        let requirements = self.requirements(identifier: contents.identifier, identity: signer.identity)
        var entitlements: Data?
        var entitlementsDER: Data?
        var executableFlags: UInt64 = layout.isExecutable ? 1 : 0
        if let value = contents.entitlements {
            guard let plist = try? PropertyListSerialization.propertyList(from: value, options: [], format: nil) as? [String: Any] else {
                throw RealGramInstallerError.damagedPackage("entitlements")
            }
            entitlements = self.blob(Magic.entitlements, value)
            entitlementsDER = self.blob(Magic.entitlementsDER, try self.encodeEntitlements(plist))
            if (plist["get-task-allow"] as? Bool) == true {
                executableFlags |= 0x10
            }
        }

        // The header is hashed too, so the signature's place has to be final before the hashes: like codesign, room is
        // left for the CMS part.
        let codeLimit = layout.signatureOffset
        let pageCount = (codeLimit + 4095) / 4096
        var specialHashes: [Data] = [
            contents.infoPlist.map { Data(SHA256.hash(data: $0)) } ?? Data(count: 32),
            Data(SHA256.hash(data: requirements)),
            contents.codeResources.map { Data(SHA256.hash(data: $0)) } ?? Data(count: 32)
        ]
        if let entitlements, let entitlementsDER {
            specialHashes.append(Data(count: 32))
            specialHashes.append(Data(SHA256.hash(data: entitlements)))
            specialHashes.append(Data(count: 32))
            specialHashes.append(Data(SHA256.hash(data: entitlementsDER)))
        }
        let identifier = Data(contents.identifier.utf8) + [0]
        // Only Apple gives teams, so only its certificates name one.
        let teamIdentifier = signer.identity.fields.isFromApple ? signer.identity.fields.organizationalUnit : ""
        let team = teamIdentifier.isEmpty ? Data() : Data(teamIdentifier.utf8) + [0]
        let hashOffset = 88 + identifier.count + team.count + specialHashes.count * 32
        let directorySize = hashOffset + pageCount * 32

        let certificatesSize = signer.chain.reduce(signer.identity.certificate.count, { $0 + $1.count })
        let otherSize = 12 + 8 * 5 + requirements.count + (entitlements?.count ?? 0) + (entitlementsDER?.count ?? 0)
        let signatureSize = (directorySize + otherSize + max(18000, certificatesSize + 4096) + 15) / 16 * 16

        var result = image
        layout.setSignatureSize(signatureSize, in: &result)

        var directory = Data(capacity: directorySize)
        directory.append(bigEndian: Magic.codeDirectory)
        directory.append(bigEndian: UInt32(directorySize))
        directory.append(bigEndian: 0x20400)
        directory.append(bigEndian: 0)
        directory.append(bigEndian: UInt32(hashOffset))
        directory.append(bigEndian: 88)
        directory.append(bigEndian: UInt32(specialHashes.count))
        directory.append(bigEndian: UInt32(pageCount))
        directory.append(bigEndian: UInt32(codeLimit))
        // SHA-256 of 32 bytes, pages of 4096.
        directory.append(contentsOf: [32, 2, 0, 12])
        directory.append(bigEndian: 0)
        directory.append(bigEndian: 0)
        directory.append(bigEndian: team.isEmpty ? 0 : UInt32(88 + identifier.count))
        directory.append(bigEndian: 0)
        directory.append(bigEndian64: 0)
        directory.append(bigEndian64: layout.textOffset)
        directory.append(bigEndian64: layout.textSize)
        directory.append(bigEndian64: executableFlags)
        directory.append(identifier)
        directory.append(team)
        for hash in specialHashes.reversed() {
            directory.append(hash)
        }
        result.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) -> Void in
            var offset = 0
            while offset < codeLimit {
                let end = min(offset + 4096, codeLimit)
                directory.append(contentsOf: SHA256.hash(data: UnsafeRawBufferPointer(rebasing: buffer[offset ..< end])))
                offset = end
            }
        }

        var parts: [(slot: UInt32, blob: Data)] = [(Slot.codeDirectory, directory), (Slot.requirements, requirements)]
        if let entitlements, let entitlementsDER {
            parts.append((Slot.entitlements, entitlements))
            parts.append((Slot.entitlementsDER, entitlementsDER))
        }
        parts.append((Slot.signature, self.blob(Magic.signature, try self.signature(of: directory, signer: signer))))

        var superBlob = Data(capacity: signatureSize)
        superBlob.append(bigEndian: Magic.superBlob)
        superBlob.append(bigEndian: UInt32(12 + parts.count * 8 + parts.reduce(0, { $0 + $1.blob.count })))
        superBlob.append(bigEndian: UInt32(parts.count))
        var offset = 12 + parts.count * 8
        for part in parts {
            superBlob.append(bigEndian: part.slot)
            superBlob.append(bigEndian: UInt32(offset))
            offset += part.blob.count
        }
        for part in parts {
            superBlob.append(part.blob)
        }
        guard superBlob.count <= signatureSize else {
            throw RealGramInstallerError.signingFailed("size")
        }
        superBlob.append(Data(count: signatureSize - superBlob.count))

        result.removeSubrange((result.startIndex + codeLimit) ..< result.endIndex)
        result.append(superBlob)
        return result
    }

    private static func blob(_ magic: UInt32, _ content: Data) -> Data {
        var result = Data(capacity: content.count + 8)
        result.append(bigEndian: magic)
        result.append(bigEndian: UInt32(content.count + 8))
        result.append(content)
        return result
    }

    /// The designated requirement codesign gives: for a certificate from Apple the identifier, the signer's name and the
    /// kind of Apple's certificate above it; for any other the identifier and the certificate's hash.
    static func requirements(identifier: String, identity: RealGramSigningIdentity) -> Data {
        func operation(_ value: UInt32) -> Data {
            var result = Data()
            result.append(bigEndian: value)
            return result
        }
        func string(_ value: Data) -> Data {
            var result = Data()
            result.append(bigEndian: UInt32(value.count))
            result.append(value)
            result.append(Data(count: (4 - value.count % 4) % 4))
            return result
        }
        // The form of the requirement: an expression.
        var expression = operation(1)
        if identity.fields.isFromApple {
            expression += operation(6) + operation(2) + string(Data(identifier.utf8))
            expression += operation(6) + operation(15)
            expression += operation(6) + operation(11) + operation(0) + string(Data("subject.CN".utf8)) + operation(1) + string(Data(identity.fields.commonName.utf8))
            expression += operation(14) + operation(1) + string(DER.objectIdentifierContent("1.2.840.113635.100.6.2.1")) + operation(0)
        } else {
            expression += operation(6) + operation(2) + string(Data(identifier.utf8))
            expression += operation(4) + operation(0) + string(Data(Insecure.SHA1.hash(data: identity.certificate)))
        }
        var content = Data()
        content.append(bigEndian: 1)
        content.append(bigEndian: 3)
        content.append(bigEndian: 20)
        content.append(self.blob(Magic.requirement, expression))
        return self.blob(Magic.requirements, content)
    }

    /// The entitlements as DER, which iOS 15 and later read instead of the plist.
    static func encodeEntitlements(_ entitlements: [String: Any]) throws -> Data {
        return DER.encode(0x70, DER.integer(1) + (try self.encodeValue(entitlements)))
    }

    private static func encodeValue(_ value: Any) throws -> Data {
        if let value = value as? [String: Any] {
            var pairs = Data()
            for key in value.keys.sorted(by: { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }) {
                if let item = value[key] {
                    pairs.append(DER.sequence([DER.string(key), try self.encodeValue(item)]))
                }
            }
            return DER.encode(0xb0, pairs)
        } else if let value = value as? [Any] {
            return DER.sequence(try value.map { try self.encodeValue($0) })
        } else if let value = value as? String {
            return DER.string(value)
        } else if let value = value as? NSNumber {
            if CFGetTypeID(value) == CFBooleanGetTypeID() {
                return DER.encode(0x01, Data([value.boolValue ? 0xff : 0x00]))
            }
            return DER.integer(value.intValue)
        } else {
            throw RealGramInstallerError.damagedPackage("entitlements")
        }
    }

    /// The CMS signature of a code directory. The directory's hash is there three times, as Apple has it.
    private static func signature(of directory: Data, signer: Signer) throws -> Data {
        let hash = Data(SHA256.hash(data: directory))
        let sha256 = "2.16.840.1.101.3.4.2.1"
        let data = "1.2.840.113549.1.7.1"

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyMMddHHmmss'Z'"
        let hashes = try PropertyListSerialization.data(fromPropertyList: ["cdhashes": [Data(hash.prefix(20))]], format: .xml, options: 0)

        func attribute(_ identifier: String, _ value: Data) -> Data {
            return DER.sequence([DER.objectIdentifier(identifier), DER.set([value])])
        }
        let attributes = DER.setContent([
            attribute("1.2.840.113549.1.9.3", DER.objectIdentifier(data)),
            attribute("1.2.840.113549.1.9.5", DER.encode(0x17, Data(formatter.string(from: signer.date).utf8))),
            attribute("1.2.840.113549.1.9.4", DER.octets(hash)),
            attribute("1.2.840.113635.100.9.2", DER.sequence([DER.objectIdentifier(sha256), DER.octets(hash)])),
            attribute("1.2.840.113635.100.9.1", DER.octets(hashes))
        ])
        // Signed as a set, stored under a tag of its own.
        let value = try signer.identity.sign(DER.encode(0x31, attributes))

        let signerInfo = DER.sequence([
            DER.integer(1),
            DER.sequence([signer.identity.fields.issuer, signer.identity.fields.serial]),
            DER.sequence([DER.objectIdentifier(sha256), DER.null]),
            DER.encode(0xa0, attributes),
            DER.sequence([DER.objectIdentifier("1.2.840.113549.1.1.11"), DER.null]),
            DER.octets(value)
        ])
        var certificates = Data()
        for certificate in signer.chain + [signer.identity.certificate] {
            certificates.append(certificate)
        }
        let signedData = DER.sequence([
            DER.integer(1),
            DER.set([DER.sequence([DER.objectIdentifier(sha256), DER.null])]),
            DER.sequence([DER.objectIdentifier(data)]),
            DER.encode(0xa0, certificates),
            DER.set([signerInfo])
        ])
        return DER.sequence([DER.objectIdentifier("1.2.840.113549.1.7.2"), DER.encode(0xa0, signedData)])
    }
}

/// Where the signature is in an executable for one processor, which is the only kind iPhones get now.
struct MachOLayout {
    private(set) var signatureOffset = 0
    private(set) var signatureSize = 0
    private(set) var textOffset: UInt64 = 0
    private(set) var textSize: UInt64 = 0
    private(set) var isExecutable = false
    private var signatureCommand = 0
    private var linkeditCommand = 0
    private var linkeditOffset = 0

    static func isMachO(_ data: Data) -> Bool {
        return data.count >= 32 && data.littleEndian32(0) == 0xfeedfacf
    }

    init(_ image: Data) throws {
        guard MachOLayout.isMachO(image) else {
            throw RealGramInstallerError.damagedPackage("mach-o")
        }
        self.isExecutable = image.littleEndian32(12) == 2
        var offset = 32
        for _ in 0 ..< Int(image.littleEndian32(16)) {
            guard offset + 8 <= image.count else {
                throw RealGramInstallerError.damagedPackage("mach-o commands")
            }
            let command = image.littleEndian32(offset)
            let size = Int(image.littleEndian32(offset + 4))
            guard size >= 8, offset + size <= image.count else {
                throw RealGramInstallerError.damagedPackage("mach-o commands")
            }
            if command == 0x1d && size >= 16 {
                self.signatureCommand = offset
                self.signatureOffset = Int(image.littleEndian32(offset + 8))
                self.signatureSize = Int(image.littleEndian32(offset + 12))
            } else if command == 0x19 && size >= 72 {
                let name = image[(image.startIndex + offset + 8) ..< (image.startIndex + offset + 24)].prefix(while: { $0 != 0 })
                if name.elementsEqual("__TEXT".utf8) {
                    self.textOffset = image.littleEndian64(offset + 40)
                    self.textSize = image.littleEndian64(offset + 48)
                } else if name.elementsEqual("__LINKEDIT".utf8) {
                    self.linkeditCommand = offset
                    self.linkeditOffset = Int(image.littleEndian64(offset + 40))
                }
            }
            offset += size
        }
        // The signature is the last thing in the file: signing anew replaces the file's end.
        guard self.signatureCommand != 0, self.linkeditCommand != 0, self.signatureOffset >= offset, self.signatureOffset >= self.linkeditOffset, self.signatureOffset + self.signatureSize == image.count else {
            throw RealGramInstallerError.damagedPackage("mach-o signature")
        }
    }

    func setSignatureSize(_ size: Int, in image: inout Data) {
        image.setLittleEndian32(UInt32(size), at: self.signatureCommand + 12)
        let fileSize = self.signatureOffset + size - self.linkeditOffset
        image.setLittleEndian64(UInt64((fileSize + 0x3fff) / 0x4000 * 0x4000), at: self.linkeditCommand + 32)
        image.setLittleEndian64(UInt64(fileSize), at: self.linkeditCommand + 48)
    }
}

// Offsets count from the data's own start.
extension Data {
    func littleEndian16(_ offset: Int) -> UInt16 {
        return UInt16(self[self.startIndex + offset]) | UInt16(self[self.startIndex + offset + 1]) << 8
    }

    func littleEndian32(_ offset: Int) -> UInt32 {
        return UInt32(self.littleEndian16(offset)) | UInt32(self.littleEndian16(offset + 2)) << 16
    }

    func littleEndian64(_ offset: Int) -> UInt64 {
        return UInt64(self.littleEndian32(offset)) | UInt64(self.littleEndian32(offset + 4)) << 32
    }

    func bigEndian32(_ offset: Int) -> UInt32 {
        return self.littleEndian32(offset).byteSwapped
    }

    mutating func setLittleEndian32(_ value: UInt32, at offset: Int) {
        for index in 0 ..< 4 {
            self[self.startIndex + offset + index] = UInt8(truncatingIfNeeded: value >> (UInt32(index) * 8))
        }
    }

    mutating func setLittleEndian64(_ value: UInt64, at offset: Int) {
        self.setLittleEndian32(UInt32(truncatingIfNeeded: value), at: offset)
        self.setLittleEndian32(UInt32(truncatingIfNeeded: value >> 32), at: offset + 4)
    }

    mutating func append(littleEndian16 value: UInt16) {
        self.append(contentsOf: [UInt8(truncatingIfNeeded: value), UInt8(truncatingIfNeeded: value >> 8)])
    }

    mutating func append(littleEndian32 value: UInt32) {
        self.append(littleEndian16: UInt16(truncatingIfNeeded: value))
        self.append(littleEndian16: UInt16(truncatingIfNeeded: value >> 16))
    }

    mutating func append(bigEndian value: UInt32) {
        self.append(littleEndian32: value.byteSwapped)
    }

    mutating func append(bigEndian64 value: UInt64) {
        self.append(bigEndian: UInt32(truncatingIfNeeded: value >> 32))
        self.append(bigEndian: UInt32(truncatingIfNeeded: value))
    }
}
