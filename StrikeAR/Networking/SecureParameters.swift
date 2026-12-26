import CommonCrypto
import Foundation
import Network
import Security

/// TLS with a key derived from the room code. A device without the code cannot connect,
/// and traffic is encrypted without needing certificates.
enum SecureParameters {
    static func make(roomCode: String) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let key = deriveKey(roomCode)
        let identity = Data("strikear-room-v1".utf8)
        sec_protocol_options_add_pre_shared_key(tls.securityProtocolOptions, dispatchData(key), dispatchData(identity))
        if let suite = tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256)) {
            sec_protocol_options_append_tls_ciphersuite(tls.securityProtocolOptions, suite)
        }
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 2
        tcp.connectionTimeout = 8
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }

    /// The code is short, so derivation is deliberately slow to make guessing captured traffic costly.
    private static func deriveKey(_ code: String) -> Data {
        let password = Array(code.utf8CString.dropLast())
        let salt = Array("strikear.psk.v1".utf8)
        var key = [UInt8](repeating: 0, count: 32)
        let status = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.count, salt, salt.count,
                                          CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 120_000, &key, key.count)
        precondition(status == kCCSuccess, "PBKDF2 only fails for invalid parameters")
        return Data(key)
    }

    private static func dispatchData(_ data: Data) -> __DispatchData {
        let copy = data.withUnsafeBytes { DispatchData(bytes: $0) }
        return copy as __DispatchData
    }
}
