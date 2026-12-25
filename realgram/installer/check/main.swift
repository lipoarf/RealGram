import Foundation
import Security

// Compiled together with RealGramInstaller's sources; check.sh runs it.
func fail(_ text: String) -> Never {
    print("FAILED: \(text)")
    exit(1)
}

func expect(_ condition: Bool, _ text: String) {
    if !condition {
        fail(text)
    }
    print("ok: \(text)")
}

func file(_ path: String) -> Data {
    guard let data = FileManager.default.contents(atPath: path) else {
        fail("no file \(path)")
    }
    return data
}

/// `folder` has key.der and cert.der.
func identity(_ folder: String) throws -> RealGramSigningIdentity {
    let attributes: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeyClass as String: kSecAttrKeyClassPrivate]
    guard let key = SecKeyCreateWithData(file(folder + "/key.der") as CFData, attributes as CFDictionary, nil) else {
        fail("key")
    }
    return try RealGramSigningIdentity(certificate: file(folder + "/cert.der"), key: key)
}

let arguments = CommandLine.arguments
switch arguments[1] {
case "sign":
    // sign <ipa> <installed app> <identity> <result>
    let started = Date()
    let signer = try RealGramPackageSigner(package: URL(fileURLWithPath: arguments[2]), installed: RealGramInstalledApp(url: URL(fileURLWithPath: arguments[3])), identity: try identity(arguments[4]))
    var last = 0.0
    try signer.sign(to: URL(fileURLWithPath: arguments[5]), progress: { value in
        if value < last {
            fail("progress goes back")
        }
        last = value
    })
    expect(last == 1.0, "progress reaches the end")
    print("signed \(signer.title) \(signer.version) as \(signer.bundleIdentifier) in \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
case "refuse":
    // refuse <ipa> <installed app> <identity of another certificate>
    do {
        let _ = try RealGramPackageSigner(package: URL(fileURLWithPath: arguments[2]), installed: RealGramInstalledApp(url: URL(fileURLWithPath: arguments[3])), identity: try identity(arguments[4]))
        fail("another certificate is accepted")
    } catch let error as RealGramInstallerError {
        expect(error == .otherCertificate, "another certificate is refused")
    }
case "compare":
    // compare <name> <ours> <Apple's>
    let ours = try CodeSignature.parts(of: file(arguments[3]))
    let theirs = try CodeSignature.parts(of: file(arguments[4]))
    expect(Set(ours.keys) == Set(theirs.keys), "\(arguments[2]): the same parts \(ours.keys.sorted())")
    for slot in ours.keys.sorted() where slot != 0 && slot != 0x10000 {
        expect(ours[slot] == theirs[slot], "\(arguments[2]): part \(slot) is the same")
    }
    guard let first = ours[0], let second = theirs[0] else {
        fail("no code directory")
    }
    // The pages with the executable's header have the signature's size in them, which is ours to choose.
    let firstPage = Int(first.bigEndian32(8)) - 8
    let headerPages = (32 + Int(file(arguments[3]).littleEndian32(20)) + 4095) / 4096
    expect(first.count == second.count, "\(arguments[2]): code directory of the same size, \(first.count) and \(second.count)")
    expect(first[..<firstPage] == second[..<firstPage], "\(arguments[2]): the same header, identifier and hashes of the parts")
    expect(first[(firstPage + headerPages * 32)...] == second[(firstPage + headerPages * 32)...], "\(arguments[2]): the same hashes of the code after \(headerPages) pages of header")
case "requirement":
    // requirement <identity> <identifier> <result>: the requirement by itself, for csreq to read
    try Data(CodeSignature.requirements(identifier: arguments[3], identity: try identity(arguments[2])).dropFirst(20)).write(to: URL(fileURLWithPath: arguments[4]))
case "p12":
    // p12 <file> <password> <certificate>: opens with the right password only
    let data = file(arguments[2])
    let name = URL(fileURLWithPath: arguments[2]).lastPathComponent
    let opened = try RealGramSigningIdentity(p12: data, password: arguments[3])
    expect(opened.certificate == file(arguments[4]), "\(name) opens")
    let message = Data("message".utf8)
    let signature = try opened.sign(message)
    let publicKey = SecCertificateCopyKey(SecCertificateCreateWithData(nil, opened.certificate as CFData)!)!
    expect(SecKeyVerifySignature(publicKey, .rsaSignatureMessagePKCS1v15SHA256, message as CFData, signature as CFData, nil), "\(name): the key is the certificate's")
    do {
        let _ = try RealGramSigningIdentity(p12: data, password: arguments[3] + "x")
        fail("\(name) opens with a wrong password")
    } catch let error as RealGramInstallerError {
        expect(error == .wrongPassword, "\(name) with a wrong password")
    }
case "small":
    expect(CRC32.checksum(Data("123456789".utf8)) == 0xcbf43926, "crc32")
    expect(CRC32.checksum(Data()) == 0, "crc32 of nothing")
    expect(DER.integer(0) == Data([2, 1, 0]) && DER.integer(128) == Data([2, 2, 0, 128]) && DER.integer(-1) == Data([2, 1, 0xff]), "integers")
    expect(DER.objectIdentifier("1.2.840.113549.1.1.11") == Data([6, 9, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 1, 11]), "object identifiers")
    expect(RealGramInstallServer.parse(range: "bytes=5-", size: 10) == 5 ... 9 && RealGramInstallServer.parse(range: "bytes=0-99", size: 10) == 0 ... 9 && RealGramInstallServer.parse(range: "bytes=-3", size: 10) == 7 ... 9 && RealGramInstallServer.parse(range: "bytes=10-", size: 10) == nil && RealGramInstallServer.parse(range: "bytes=1-2,4-5", size: 10) == nil, "ranges")
    let manifest = file(arguments[2])
    expect(RealGramInstallManifest.isValid(manifest, bundleIdentifier: "com.masezev.realgram"), "our manifest is good")
    expect(!RealGramInstallManifest.isValid(manifest, bundleIdentifier: "com.other"), "a manifest for another app is refused")
    expect(!RealGramInstallManifest.isValid(Data(String(decoding: manifest, as: UTF8.self).replacingOccurrences(of: "127.0.0.1", with: "example.com").utf8), bundleIdentifier: "com.masezev.realgram"), "a manifest with another address is refused")
    expect(RealGramInstallManifest.itemServicesLink(manifest: URL(string: "https://a.b/c?d=e&f=g")!)?.absoluteString == "itms-services://?action=download-manifest&url=https%3A%2F%2Fa.b%2Fc%3Fd%3De%26f%3Dg", "the link to install by")
default:
    fail("arguments")
}
