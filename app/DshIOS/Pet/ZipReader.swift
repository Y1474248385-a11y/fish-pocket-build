import Foundation
import Compression

/// The smallest zip reader: local headers only, store and deflate. Imports do not need
/// directories, zip64 or encryption, and a pack that has them is refused.
enum ZipReader {
    struct Entry {
        let name: String
        let data: Data
    }

    enum ZipError: Error, LocalizedError {
        case bad, unsupported, tooLarge
        var errorDescription: String? {
            switch self {
            case .bad: "压缩包损坏"
            case .unsupported: "不支持的压缩包（加密、zip64 或其它压缩方式）"
            case .tooLarge: "压缩包太大"
            }
        }
    }

    static let limit = 64 * 1024 * 1024

    static func read(_ data: Data) throws -> [Entry] {
        var out: [Entry] = []
        var offset = 0
        let bytes = [UInt8](data)
        let n = bytes.count
        while offset + 30 <= n {
            guard u32(bytes, offset) == 0x04034b50 else { break }
            let method = u16(bytes, offset + 8)
            let compressedSize = Int(u32(bytes, offset + 18))
            let nameLen = Int(u16(bytes, offset + 26))
            let extraLen = Int(u16(bytes, offset + 28))
            let start = offset + 30 + nameLen + extraLen
            guard start + compressedSize <= n, nameLen > 0 else { throw ZipError.bad }
            let name = String(bytes: bytes[offset + 30 ..< offset + 30 + nameLen], encoding: .utf8) ?? ""
            var payload = Data(bytes[start ..< start + compressedSize])
            offset = start + compressedSize
            if name.hasSuffix("/") { continue }
            switch method {
            case 0: break
            case 8: payload = try inflate(payload)
            default: throw ZipError.unsupported
            }
            guard payload.count <= limit else { throw ZipError.tooLarge }
            out.append(Entry(name: name, data: payload))
        }
        guard !out.isEmpty else { throw ZipError.bad }
        return out
    }

    private static func u16(_ b: [UInt8], _ i: Int) -> UInt16 { UInt16(b[i]) | UInt16(b[i + 1]) << 8 }
    private static func u32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
    }

    /// Raw DEFLATE. libcompression's ZLIB is the raw stream, no zlib header, which is what a
    /// zip entry holds. Through the stream API, so any size goes.
    static func inflate(_ input: Data) throws -> Data {
        var stream = compression_stream(dst_ptr: UnsafeMutablePointer<UInt8>(bitPattern: 1)!, dst_size: 0,
                                        src_ptr: UnsafePointer<UInt8>(bitPattern: 1)!, src_size: 0, state: nil)
        guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else { throw ZipError.bad }
        defer { compression_stream_destroy(&stream) }

        let src = [UInt8](input)
        let chunk = 1 << 16
        var dst = [UInt8](repeating: 0, count: chunk)
        var out = Data()
        var consumed = 0
        try dst.withUnsafeMutableBufferPointer { db in
            try src.withUnsafeBufferPointer { sb in
                var done = false
                repeat {
                    stream.dst_ptr = db.baseAddress!
                    stream.dst_size = chunk
                    stream.src_ptr = sb.baseAddress! + consumed
                    stream.src_size = sb.count - consumed
                    let last = consumed + Int(stream.src_size) >= sb.count
                    let status = compression_stream_process(&stream, last ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0)
                    guard status != COMPRESSION_STATUS_ERROR else { throw ZipError.bad }
                    // After the call src_size is what was left unconsumed.
                    consumed = sb.count - Int(stream.src_size)
                    out.append(db.baseAddress!, count: chunk - Int(stream.dst_size))
                    guard out.count <= limit else { throw ZipError.tooLarge }
                    done = status == COMPRESSION_STATUS_END || (last && Int(stream.src_size) == 0 && Int(stream.dst_size) > 0)
                } while !done
            }
        }
        return out
    }
}
