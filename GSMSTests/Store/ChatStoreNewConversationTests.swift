import Foundation
import GSMSDomain
import Testing
@testable import GSMS

struct ChatStoreNewConversationTests {
    private static let numbers = ["+15550001001", "+15550001002"]

    @Test @MainActor func twoNumbersWithRCSGroupSwitchedOffDoNotCreateAGroup() async {
        let backend = FakeBackend(initiallyPaired: true)
        let store = ChatStore(backend: backend)

        let created = await store.startNewConversation(numbers: Self.numbers, createRCSGroup: false)

        #expect(created != nil)
        #expect(await backend.lastCreateRCSGroupFlag == false)
    }

    @Test @MainActor func twoNumbersWithRCSGroupSwitchedOnCreateAGroup() async {
        let backend = FakeBackend(initiallyPaired: true)
        let store = ChatStore(backend: backend)

        let created = await store.startNewConversation(numbers: Self.numbers, createRCSGroup: true)

        #expect(created != nil)
        #expect(await backend.lastCreateRCSGroupFlag == true)
    }
}
