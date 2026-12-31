import GSMSDomain
import Testing
@testable import GSMS

@MainActor
struct ComposerSendMethodTests {
    private let ana = ConversationID(rawValue: "ana")
    private let bo = ConversationID(rawValue: "bo")

    @Test func preferRCSIsTheDefaultForEveryConversation() {
        let memory = ComposerSendMethodMemory()
        #expect(memory.method(for: ana) == .preferRCS)
        #expect(memory.method(for: bo) == .preferRCS)
    }

    @Test func choiceIsKeptPerConversation() {
        let memory = ComposerSendMethodMemory()
        memory.setMethod(.automatic, for: ana)
        #expect(memory.method(for: ana) == .automatic)
        #expect(memory.method(for: bo) == .preferRCS)

        memory.setMethod(.preferRCS, for: ana)
        #expect(memory.method(for: ana) == .preferRCS)
    }
}
