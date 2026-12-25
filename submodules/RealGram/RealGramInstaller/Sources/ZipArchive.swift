import Foundation
import Compression

/// Reads a zip. Files stay compressed until asked for, so a big ipa takes little memory.
final class ZipReader {
    struct Entry {
        var path: String
        var method: UInt16
        var time: UInt32
        var crc: UInt32
        var compressedSize: Int
        var size: Int
        /// The file's Unix mode.
        var mode: UInt16
        fileprivate var headerOffset: Int

        var isDirectory: Bool {
            return self.path.hasSuffix("/")
        }
    }

    let entries: [Entry]
    private let data: Data

    convenience init(url: URL) throws {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else {
            throw RealGramInstallerError.damagedPackage("zip")
        }
        try self.init(data: data)
    }

    init(data: Data) throws {
        guard data.count >= 22 else {
            throw RealGramInstallerError.damagedPackage("zip")
        }
        self.data = data
        var end = data.count - 22
        let limit = max(0, end - 65535)
        while data.littleEndian32(end) != 0x06054b50 {
            end -= 1
            if end < limit {
                throw RealGramInstallerError.damagedPackage("zip end")
            }
        }
        let count = Int(data.littleEndian16(end + 10))
        var offset = Int(data.littleEndian32(end + 16))
        // Zip64, for what is over 4 GB or 65535 files, is not needed here.
        guard count != 0xffff, offset < data.count else {
            throw RealGramInstallerError.damagedPackage("zip64")
        }
        var entries: [Entry] = []
        for _ in 0 ..< count {
            guard offset + 46 <= data.count, data.littleEndian32(offset) == 0x02014b50 else {
                throw RealGramInstallerError.damagedPackage("zip directory")
            }
            let nameLength = Int(data.littleEndian16(offset + 28))
            let next = offset + 46 + nameLength + Int(data.littleEndian16(offset + 30)) + Int(data.littleEndian16(offset + 32))
            guard next <= data.count else {
                throw RealGramInstallerError.damagedPackage("zip directory")
            }
            let path = String(decoding: data[(offset + 46) ..< (offset + 46 + nameLength)], as: UTF8.self)
            let entry = Entry(
                path: path,
                method: data.littleEndian16(offset + 10),
                time: data.littleEndian32(offset + 12),
                crc: data.littleEndian32(offset + 16),
                compressedSize: Int(data.littleEndian32(offset + 20)),
                size: Int(data.littleEndian32(offset + 24)),
                mode: UInt16(data.littleEndian32(offset + 38) >> 16),
                headerOffset: Int(data.littleEndian32(offset + 42))
            )
            // A link would be hashed in another way; there are none in an app's ipa. ".." has no business there at all.
            guard entry.mode & 0xf000 != 0xa000, !path.hasPrefix("/"), !path.split(separator: "/").contains("..") else {
                throw RealGramInstallerError.damagedPackage(path)
            }
            entries.append(entry)
            offset = next
        }
        self.entries = entries
    }

    /// The entry's bytes as they are in the archive.
    func compressed(_ entry: Entry) throws -> Data {
        guard entry.headerOffset + 30 <= self.data.count, self.data.littleEndian32(entry.headerOffset) == 0x04034b50 else {
            throw RealGramInstallerError.damagedPackage(entry.path)
        }
        let start = entry.headerOffset + 30 + Int(self.data.littleEndian16(entry.headerOffset + 26)) + Int(self.data.littleEndian16(entry.headerOffset + 28))
        guard start + entry.compressedSize <= self.data.count else {
            throw RealGramInstallerError.damagedPackage(entry.path)
        }
        return self.data[start ..< start + entry.compressedSize]
    }

    func read(_ entry: Entry) throws -> Data {
        let compressed = try self.compressed(entry)
        let result: Data
        if entry.size == 0 {
            result = Data()
        } else if entry.method == 0 {
            result = Data(compressed)
        } else if entry.method == 8 {
            var output = Data(count: entry.size)
            let written = output.withUnsafeMutableBytes { (target: UnsafeMutableRawBufferPointer) -> Int in
                return compressed.withUnsafeBytes { (source: UnsafeRawBufferPointer) -> Int in
                    guard let target = target.bindMemory(to: UInt8.self).baseAddress, let source = source.bindMemory(to: UInt8.self).baseAddress else {
                        return 0
                    }
                    return compression_decode_buffer(target, entry.size, source, compressed.count, nil, COMPRESSION_ZLIB)
                }
            }
            guard written == entry.size else {
                throw RealGramInstallerError.damagedPackage(entry.path)
            }
            result = output
        } else {
            throw RealGramInstallerError.damagedPackage(entry.path)
        }
        // A download cut short or changed on the way shows here.
        guard CRC32.checksum(result) == entry.crc else {
            throw RealGramInstallerError.damagedPackage(entry.path)
        }
        return result
    }
}

/// Writes a zip. New files are stored as they are: it is read once, over the phone's own loopback.
final class ZipWriter {
    private let handle: FileHandle
    private var directory = Data()
    private var count = 0
    private var offset = 0

    init(url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        guard FileManager.default.createFile(atPath: url.path, contents: nil), let handle = try? FileHandle(forWritingTo: url) else {
            throw RealGramInstallerError.notEnoughSpace
        }
        self.handle = handle
    }

    func add(path: String, mode: UInt16, time: UInt32 = 0x5c21_0000, data: Data) throws {
        try self.add(path: path, mode: mode, time: time, method: 0, crc: CRC32.checksum(data), size: data.count, content: data)
    }

    /// Moves an entry over without unpacking it.
    func copy(_ entry: ZipReader.Entry, from reader: ZipReader) throws {
        try self.add(path: entry.path, mode: entry.mode, time: entry.time, method: entry.method, crc: entry.crc, size: entry.size, content: try reader.compressed(entry))
    }

    private func add(path: String, mode: UInt16, time: UInt32, method: UInt16, crc: UInt32, size: Int, content: Data) throws {
        let name = Data(path.utf8)
        guard self.offset + content.count + name.count + 30 < 0xffff_ffff, self.count < 0xfffe else {
            throw RealGramInstallerError.damagedPackage("zip64")
        }
        // What the two headers share: the version, flags (names are UTF-8), method, time, checksum and sizes.
        var common = Data()
        common.append(littleEndian16: 20)
        common.append(littleEndian16: 0x0800)
        common.append(littleEndian16: method)
        common.append(littleEndian32: time)
        common.append(littleEndian32: crc)
        common.append(littleEndian32: UInt32(content.count))
        common.append(littleEndian32: UInt32(size))
        common.append(littleEndian16: UInt16(name.count))
        common.append(littleEndian16: 0)

        var header = Data()
        header.append(littleEndian32: 0x04034b50)
        header.append(common)
        header.append(name)

        self.directory.append(littleEndian32: 0x02014b50)
        // Made on Unix, so the mode counts.
        self.directory.append(littleEndian16: 3 << 8 | 20)
        self.directory.append(common)
        self.directory.append(littleEndian16: 0)
        self.directory.append(littleEndian16: 0)
        self.directory.append(littleEndian16: 0)
        self.directory.append(littleEndian32: UInt32(mode) << 16)
        self.directory.append(littleEndian32: UInt32(self.offset))
        self.directory.append(name)

        try self.write(header)
        try self.write(content)
        self.count += 1
    }

    func finish() throws {
        let start = self.offset
        var end = Data()
        end.append(littleEndian32: 0x06054b50)
        end.append(littleEndian32: 0)
        end.append(littleEndian16: UInt16(self.count))
        end.append(littleEndian16: UInt16(self.count))
        end.append(littleEndian32: UInt32(self.directory.count))
        end.append(littleEndian32: UInt32(start))
        end.append(littleEndian16: 0)
        try self.write(self.directory)
        try self.write(end)
        try? self.handle.close()
    }

    private func write(_ data: Data) throws {
        do {
            try self.handle.write(contentsOf: data)
        } catch {
            throw RealGramInstallerError.notEnoughSpace
        }
        self.offset += data.count
    }
}

/// The checksum zip uses, eight bytes at a time.
enum CRC32 {
    private static let tables: [UInt32] = {
        var tables = [UInt32](repeating: 0, count: 8 * 256)
        for index in 0 ..< 256 {
            var value = UInt32(index)
            for _ in 0 ..< 8 {
                value = value & 1 == 1 ? 0xedb8_8320 ^ (value >> 1) : value >> 1
            }
            tables[index] = value
        }
        for index in 256 ..< tables.count {
            let previous = tables[index - 256]
            tables[index] = (previous >> 8) ^ tables[Int(previous & 0xff)]
        }
        return tables
    }()

    static func checksum(_ data: Data) -> UInt32 {
        return self.tables.withUnsafeBufferPointer { table -> UInt32 in
            return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> UInt32 in
                var crc: UInt32 = 0xffff_ffff
                var offset = 0
                while offset + 8 <= bytes.count {
                    let low = UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) ^ crc
                    let high = UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset + 4, as: UInt32.self))
                    let first = table[1792 + Int(low & 0xff)] ^ table[1536 + Int((low >> 8) & 0xff)]
                    let second = table[1280 + Int((low >> 16) & 0xff)] ^ table[1024 + Int(low >> 24)]
                    let third = table[768 + Int(high & 0xff)] ^ table[512 + Int((high >> 8) & 0xff)]
                    let fourth = table[256 + Int((high >> 16) & 0xff)] ^ table[Int(high >> 24)]
                    crc = first ^ second ^ third ^ fourth
                    offset += 8
                }
                while offset < bytes.count {
                    crc = (crc >> 8) ^ table[Int((crc ^ UInt32(bytes[offset])) & 0xff)]
                    offset += 1
                }
                return crc ^ 0xffff_ffff
            }
        }
    }
}
