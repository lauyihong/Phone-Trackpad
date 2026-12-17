import CryptoKit
import Foundation
import Network
import Security

/// One fixed 9-byte message: kind, then two little-endian Float32 values.
struct Message {
    enum Kind: UInt8 { case move = 1, scroll, click, rightClick, leftDown, leftUp }
    static let size = 9
    var kind: Kind
    var x: Float = 0
    var y: Float = 0

    var data: Data {
        var d = Data([kind.rawValue])
        for v in [x, y] { withUnsafeBytes(of: v.bitPattern.littleEndian) { d.append(contentsOf: $0) } }
        return d
    }

    init(_ kind: Kind, _ x: CGFloat = 0, _ y: CGFloat = 0) {
        self.kind = kind; self.x = Float(x); self.y = Float(y)
    }

    init?(_ data: Data) {
        let b = [UInt8](data)
        guard b.count == Self.size, let kind = Kind(rawValue: b[0]) else { return nil }
        func float(_ i: Int) -> Float {
            Float(bitPattern: UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24)
        }
        let x = float(1), y = float(5)
        guard x.isFinite, y.isFinite, abs(x) < 10_000, abs(y) < 10_000 else { return nil }
        self.kind = kind; self.x = x; self.y = y
    }
}

enum PairingCode {
    static let length = 12 // 60 random bits
    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    static func random() -> String { String((0..<length).map { _ in alphabet.randomElement()! }) }

    static func normalize(_ s: String) -> String {
        String(s.uppercased().map { $0 == "O" ? "0" : ($0 == "I" || $0 == "L") ? "1" : $0 }.filter(alphabet.contains))
    }

    static func grouped(_ s: String) -> String {
        stride(from: 0, to: s.count, by: 4).map { String(s.dropFirst($0).prefix(4)) }.joined(separator: "-")
    }
}

enum Link {
    static let serviceType = "_phonetrackpad._tcp"

    /// TCP with TLS 1.2 pre-shared key: only a phone that knows the code can connect.
    static func parameters(code: String) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let mac = HMAC<SHA256>.authenticationCode(for: Data("phonetrackpad-v1".utf8),
                                                  using: SymmetricKey(data: Data(PairingCode.normalize(code).utf8)))
        let key = Data(mac).withUnsafeBytes { DispatchData(bytes: $0) }
        let identity = Data("phonetrackpad".utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        let options = tls.securityProtocolOptions
        sec_protocol_options_add_pre_shared_key(options, key as __DispatchData, identity as __DispatchData)
        sec_protocol_options_append_tls_ciphersuite(options, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv12)

        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        tcp.keepaliveInterval = 2
        tcp.keepaliveCount = 3
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }
}

/// Stores the pairing code in the keychain.
enum CodeStore {
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                               kSecAttrService as String: "PhoneTrackpad",
                                               kSecAttrAccount as String: "pairing-code"]

    struct Failure: LocalizedError {
        let operation: String
        let status: OSStatus

        var errorDescription: String? {
            "Could not \(operation) the pairing code in Keychain (OSStatus \(status)). Pairing stopped. Check Keychain access and reopen Phone Trackpad."
        }
    }

    private static func lookup() -> (OSStatus, Data?) {
        var q = query
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        return (status, item as? Data)
    }

    // Only an explicit item-not-found result means first use.
    static func load(result: (OSStatus, Data?) = lookup()) throws -> String? {
        let (status, data) = result
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Failure(operation: "read", status: status) }
        guard let data, let code = String(data: data, encoding: .utf8),
              code.count == PairingCode.length, PairingCode.normalize(code) == code else {
            throw Failure(operation: "decode", status: errSecDecode)
        }
        return code
    }

    static func serverCode(result: (OSStatus, Data?) = lookup(),
                           generate: () -> String = PairingCode.random,
                           insert: (String) -> OSStatus = add) throws -> String {
        if let saved = try load(result: result) { return saved }
        let code = generate()
        // Never delete or replace an item that appeared after the lookup.
        let status = insert(code)
        guard status == errSecSuccess else { throw Failure(operation: "save", status: status) }
        return code
    }

    private static func add(_ code: String) -> OSStatus {
        var q = query
        q[kSecValueData as String] = Data(code.utf8)
        return SecItemAdd(q as CFDictionary, nil)
    }

    static func save(_ code: String) {
        SecItemDelete(query as CFDictionary)
        _ = add(code)
    }
}
