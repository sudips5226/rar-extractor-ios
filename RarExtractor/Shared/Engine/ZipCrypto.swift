import Foundation
import CommonCrypto
import Compression
import Security

// Building blocks for password-protected ZIP files:
// CRC-32, the old "ZipCrypto" cipher, WinZip AES (AE-1/AE-2) and raw DEFLATE streams.

// MARK: - CRC-32

enum CRC32 {
    static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1) }
        return c
    }

    static func update(_ crc: UInt32, _ buffer: UnsafeRawBufferPointer) -> UInt32 {
        var c = ~crc
        table.withUnsafeBufferPointer { t in
            for byte in buffer {
                c = t[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8)
            }
        }
        return ~c
    }

    static func update(_ crc: UInt32, _ data: Data) -> UInt32 {
        data.withUnsafeBytes { update(crc, $0) }
    }
}

// MARK: - Traditional PKWARE encryption ("ZipCrypto")

struct TraditionalZipCrypto {
    private var key0: UInt32 = 0x1234_5678
    private var key1: UInt32 = 0x2345_6789
    private var key2: UInt32 = 0x3456_7890

    init(password: String) {
        for byte in password.utf8 { updateKeys(byte) }
    }

    private mutating func updateKeys(_ byte: UInt8) {
        key0 = CRC32.table[Int((key0 ^ UInt32(byte)) & 0xFF)] ^ (key0 >> 8)
        key1 = (key1 &+ (key0 & 0xFF)) &* 134_775_813 &+ 1
        key2 = CRC32.table[Int((key2 ^ (key1 >> 24)) & 0xFF)] ^ (key2 >> 8)
    }

    private var streamByte: UInt8 {
        let temp = (key2 | 2) & 0xFFFF
        return UInt8(truncatingIfNeeded: (temp &* (temp ^ 1)) >> 8)
    }

    mutating func decrypt(_ data: inout Data) {
        data.withUnsafeMutableBytes { buffer in
            for i in 0..<buffer.count {
                let plain = buffer[i] ^ streamByte
                buffer[i] = plain
                updateKeys(plain)
            }
        }
    }
}

// MARK: - WinZip AES

/// AES in WinZip's flavour: PBKDF2-SHA1 (1000 rounds) key derivation,
/// AES-CTR with a little-endian counter starting at 1, and a 10-byte HMAC-SHA1.
final class WinZipAES {
    enum Failure: Error { case cryptoUnavailable }

    let passwordVerifier: Data
    private var cryptor: CCCryptorRef?
    private var hmac = CCHmacContext()
    private var counter: UInt64 = 0
    private var keystream = [UInt8](repeating: 0, count: 16 * 512)
    private var keystreamPosition = 16 * 512

    /// Salt length for AES strength 1/2/3 (128/192/256-bit).
    static func saltLength(strength: Int) -> Int { [8, 12, 16][max(1, min(strength, 3)) - 1] }
    static func keyLength(strength: Int) -> Int { [16, 24, 32][max(1, min(strength, 3)) - 1] }

    init(password: String, salt: Data, strength: Int) throws {
        let keyLength = Self.keyLength(strength: strength)
        let derivedCount = keyLength * 2 + 2
        var derived = [UInt8](repeating: 0, count: derivedCount)
        let status = password.withCString { pw in
            salt.withUnsafeBytes { saltBytes in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    pw, strlen(pw),
                    saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1),
                    1000,
                    &derived, derivedCount
                )
            }
        }
        guard status == kCCSuccess else { throw Failure.cryptoUnavailable }

        let encryptionKey = Array(derived[0..<keyLength])
        let macKey = Array(derived[keyLength..<(keyLength * 2)])
        passwordVerifier = Data(derived[(keyLength * 2)...])

        var ref: CCCryptorRef?
        let created = CCCryptorCreate(
            CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode),
            encryptionKey, encryptionKey.count, nil, &ref
        )
        guard created == kCCSuccess, let ref else { throw Failure.cryptoUnavailable }
        cryptor = ref
        CCHmacInit(&hmac, CCHmacAlgorithm(kCCHmacAlgSHA1), macKey, macKey.count)
    }

    deinit {
        if let cryptor { CCCryptorRelease(cryptor) }
    }

    func decrypt(_ data: inout Data) {
        data.withUnsafeMutableBytes { buffer in
            CCHmacUpdate(&hmac, buffer.baseAddress, buffer.count)
            xorKeystream(buffer)
        }
    }

    func encrypt(_ data: inout Data) {
        data.withUnsafeMutableBytes { buffer in
            xorKeystream(buffer)
            CCHmacUpdate(&hmac, buffer.baseAddress, buffer.count)
        }
    }

    /// The 10-byte authentication code over all ciphertext so far.
    func authenticationCode() -> Data {
        var mac = [UInt8](repeating: 0, count: Int(CC_SHA1_DIGEST_LENGTH))
        CCHmacFinal(&hmac, &mac)
        return Data(mac.prefix(10))
    }

    private func xorKeystream(_ buffer: UnsafeMutableRawBufferPointer) {
        var i = 0
        while i < buffer.count {
            if keystreamPosition == keystream.count { refillKeystream() }
            let n = min(buffer.count - i, keystream.count - keystreamPosition)
            keystream.withUnsafeBufferPointer { ks in
                for j in 0..<n {
                    buffer[i + j] ^= ks[keystreamPosition + j]
                }
            }
            i += n
            keystreamPosition += n
        }
    }

    private func refillKeystream() {
        var counters = [UInt8](repeating: 0, count: keystream.count)
        for block in 0..<(keystream.count / 16) {
            counter &+= 1
            var value = counter.littleEndian
            withUnsafeBytes(of: &value) { bytes in
                for b in 0..<8 { counters[block * 16 + b] = bytes[b] }
            }
        }
        var moved = 0
        let outCount = keystream.count
        _ = CCCryptorUpdate(cryptor, counters, counters.count, &keystream, outCount, &moved)
        keystreamPosition = 0
    }

    static func randomSalt(strength: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: saltLength(strength: strength))
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes)
    }
}

// MARK: - Raw DEFLATE streams (Apple's Compression framework)

/// Streams raw DEFLATE data (ZIP method 8) in or out, in chunks.
final class DeflateStream {
    enum Mode { case compress, decompress }
    enum Failure: Error { case failed }

    private let stream: UnsafeMutablePointer<compression_stream>
    private let bufferSize = 1 << 16
    private let buffer: UnsafeMutablePointer<UInt8>
    private(set) var finished = false
    private var ready = false

    init(_ mode: Mode) throws {
        stream = .allocate(capacity: 1)
        buffer = .allocate(capacity: bufferSize)
        let status = compression_stream_init(
            stream,
            mode == .compress ? COMPRESSION_STREAM_ENCODE : COMPRESSION_STREAM_DECODE,
            COMPRESSION_ZLIB
        )
        guard status == COMPRESSION_STATUS_OK else { throw Failure.failed }
        ready = true
    }

    deinit {
        if ready { compression_stream_destroy(stream) }
        stream.deallocate()
        buffer.deallocate()
    }

    /// Feeds `input` and hands every produced chunk to `output`.
    /// Pass `final: true` with the last input when compressing.
    func process(_ input: Data, final: Bool = false, output: (Data) throws -> Void) throws {
        guard !finished else { return }
        try input.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            stream.pointee.src_ptr = raw.bindMemory(to: UInt8.self).baseAddress ?? UnsafePointer(buffer)
            stream.pointee.src_size = input.count
            let flags = final ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0

            while true {
                stream.pointee.dst_ptr = buffer
                stream.pointee.dst_size = bufferSize
                let status = compression_stream_process(stream, flags)
                let produced = bufferSize - stream.pointee.dst_size
                if produced > 0 { try output(Data(bytes: buffer, count: produced)) }

                if status == COMPRESSION_STATUS_END {
                    finished = true
                    return
                }
                guard status == COMPRESSION_STATUS_OK else { throw Failure.failed }
                // Input used up and output not full: wait for more input.
                if !final && stream.pointee.src_size == 0 && produced < bufferSize { return }
                if final && produced == 0 && stream.pointee.src_size == 0 && stream.pointee.dst_size == bufferSize {
                    // No progress possible (shouldn't happen); avoid spinning.
                    return
                }
            }
        }
    }
}

// MARK: - Little-endian helpers

extension Array where Element == UInt8 {
    func u16(_ offset: Int) -> UInt16 {
        UInt16(self[offset]) | UInt16(self[offset + 1]) << 8
    }

    func u32(_ offset: Int) -> UInt32 {
        UInt32(self[offset]) | UInt32(self[offset + 1]) << 8 | UInt32(self[offset + 2]) << 16 | UInt32(self[offset + 3]) << 24
    }

    func u64(_ offset: Int) -> UInt64 {
        UInt64(u32(offset)) | UInt64(u32(offset + 4)) << 32
    }

    mutating func append16(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8(value >> 8))
    }

    mutating func append32(_ value: UInt32) {
        append16(UInt16(value & 0xFFFF))
        append16(UInt16(value >> 16))
    }
}
