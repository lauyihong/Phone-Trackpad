// In-memory only. Always inject lookup results, generation and insertion.
import Foundation
import Security

@main
enum PairingTests {
    static func main() {
        func check(_ name: String, _ lookup: (OSStatus, Data?), insertStatus: OSStatus = errSecSuccess,
                   expected: String? = nil, error: OSStatus? = nil, creations: Int = 0) {
            var generated = 0, inserted = 0
            do {
                let code = try CodeStore.serverCode(result: lookup, generate: {
                    generated += 1
                    return "mock-only"
                }, insert: { value in
                    precondition(value == "mock-only")
                    inserted += 1
                    return insertStatus
                })
                precondition(error == nil && code == expected)
            } catch let failure as CodeStore.Failure {
                precondition(failure.status == error)
                precondition(failure.localizedDescription.contains("Pairing stopped"))
            } catch { fatalError("Unexpected error: \(error)") }
            precondition(generated == creations && inserted == creations)
            print("PASS", name)
        }

        let fixture = "TESTTESTTEST"
        check("existing code reused", (errSecSuccess, Data(fixture.utf8)), expected: fixture)
        check("first use inserts once", (errSecItemNotFound, nil), expected: "mock-only", creations: 1)
        for status in [errSecAuthFailed, errSecInteractionNotAllowed, errSecNotAvailable, errSecUserCanceled] {
            check("read failure \(status) stops before generation or write", (status, nil), error: status)
        }
        for data: Data? in [nil, Data([0xff]), Data(), Data("invalid".utf8)] {
            check("invalid saved data rejected", (errSecSuccess, data), error: errSecDecode)
        }
        check("duplicate on insert stops without retry", (errSecItemNotFound, nil),
              insertStatus: errSecDuplicateItem, error: errSecDuplicateItem, creations: 1)
    }
}
