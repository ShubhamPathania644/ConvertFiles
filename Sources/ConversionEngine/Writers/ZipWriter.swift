import Foundation
import Compression

/// Writes standard ZIP archives (the container for DOCX, XLSX, and PPTX).
/// Entries are DEFLATE-compressed via Apple's Compression framework, or stored
/// when compression wouldn't help.
struct ZipWriter {
    private struct Entry {
        let name: Data
        let crc: UInt32
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let method: UInt16
        let offset: UInt32
    }

    private var body = Data()
    private var entries: [Entry] = []
    private let dosTime: UInt16
    private let dosDate: UInt16

    init(date: Date = Date()) {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        dosTime = UInt16((c.hour ?? 0) << 11 | (c.minute ?? 0) << 5 | (c.second ?? 0) / 2)
        dosDate = UInt16(max(0, (c.year ?? 1980) - 1980) << 9 | (c.month ?? 1) << 5 | (c.day ?? 1))
    }

    mutating func add(_ path: String, _ string: String) {
        add(path, Data(string.utf8))
    }

    mutating func add(_ path: String, _ data: Data) {
        let name = Data(path.utf8)
        let crc = CRC32.checksum(data)
        let deflated = Self.deflate(data)
        let useDeflate = deflated.map { $0.count < data.count } ?? false
        let payload = useDeflate ? deflated! : data
        let method: UInt16 = useDeflate ? 8 : 0
        let offset = UInt32(body.count)

        body.append(le32(0x04034b50))
        body.append(le16(20))          // version needed
        body.append(le16(0x0800))      // UTF-8 names
        body.append(le16(method))
        body.append(le16(dosTime))
        body.append(le16(dosDate))
        body.append(le32(crc))
        body.append(le32(UInt32(payload.count)))
        body.append(le32(UInt32(data.count)))
        body.append(le16(UInt16(name.count)))
        body.append(le16(0))
        body.append(name)
        body.append(payload)

        entries.append(Entry(name: name, crc: crc, compressedSize: UInt32(payload.count),
                             uncompressedSize: UInt32(data.count), method: method, offset: offset))
    }

    func finalize() -> Data {
        var out = body
        let directoryStart = UInt32(out.count)
        for e in entries {
            out.append(le32(0x02014b50))
            out.append(le16(20))       // version made by
            out.append(le16(20))       // version needed
            out.append(le16(0x0800))
            out.append(le16(e.method))
            out.append(le16(dosTime))
            out.append(le16(dosDate))
            out.append(le32(e.crc))
            out.append(le32(e.compressedSize))
            out.append(le32(e.uncompressedSize))
            out.append(le16(UInt16(e.name.count)))
            out.append(le16(0))        // extra
            out.append(le16(0))        // comment
            out.append(le16(0))        // disk
            out.append(le16(0))        // internal attrs
            out.append(le32(0))        // external attrs
            out.append(le32(e.offset))
            out.append(e.name)
        }
        let directorySize = UInt32(out.count) - directoryStart
        out.append(le32(0x06054b50))
        out.append(le16(0))
        out.append(le16(0))
        out.append(le16(UInt16(entries.count)))
        out.append(le16(UInt16(entries.count)))
        out.append(le32(directorySize))
        out.append(le32(directoryStart))
        out.append(le16(0))
        return out
    }

    func write(to url: URL) throws {
        do {
            try finalize().write(to: url, options: .atomic)
        } catch {
            throw ConversionError.wrap(error, fileName: url.lastPathComponent)
        }
    }

    /// Raw DEFLATE (RFC 1951), as ZIP method 8 requires.
    private static func deflate(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        let capacity = data.count + 1024
        var output = Data(count: capacity)
        let written = output.withUnsafeMutableBytes { dst -> Int in
            data.withUnsafeBytes { src -> Int in
                compression_encode_buffer(
                    dst.bindMemory(to: UInt8.self).baseAddress!, capacity,
                    src.bindMemory(to: UInt8.self).baseAddress!, data.count,
                    nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        output.count = written
        return output
    }

    private func le16(_ v: UInt16) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
    private func le32(_ v: UInt32) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        data.withUnsafeBytes { buffer in
            for byte in buffer.bindMemory(to: UInt8.self) {
                crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
            }
        }
        return crc ^ 0xFFFFFFFF
    }
}

enum XML {
    /// Escapes text for XML content and attributes, dropping characters XML 1.0 forbids.
    static func escape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for scalar in s.unicodeScalars {
            switch scalar {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&apos;"
            default:
                let v = scalar.value
                let allowed = v == 0x9 || v == 0xA || v == 0xD || (0x20...0xD7FF).contains(v)
                    || (0xE000...0xFFFD).contains(v) || (0x10000...0x10FFFF).contains(v)
                if allowed { out.unicodeScalars.append(scalar) }
            }
        }
        return out
    }

    static let header = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#
}
