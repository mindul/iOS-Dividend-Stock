import DividendCore
import Foundation
import Testing

@Suite struct KeychainStoreTests {
    @Test func writesOverwritesAndDeletes() throws {
        let store = KeychainStore(service: "test-\(UUID().uuidString)")
        #expect(try store.read("k") == nil)
        try store.write("하나", for: "k")
        try store.write("둘", for: "k")
        #expect(try store.read("k") == "둘")
        try store.delete("k")
        try store.delete("k")
        #expect(try store.read("k") == nil)
    }
}
