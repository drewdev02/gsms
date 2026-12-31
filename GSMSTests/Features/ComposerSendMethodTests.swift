import GSMSDomain
import Testing
@testable import GSMS

@MainActor
struct ComposerSendMethodTests {
    private let ana = ConversationID(rawValue: "ana")
    private let bo = ConversationID(rawValue: "bo")

    @Test func rcsOnlyIsTheDefaultForEveryConversation() {
        let memory = ComposerSendMethodMemory()
        #expect(memory.method(for: ana) == .rcsOnly)
        #expect(memory.method(for: bo) == .rcsOnly)
    }

    @Test func choiceIsKeptPerConversation() {
        let memory = ComposerSendMethodMemory()
        memory.setMethod(.automatic, for: ana)
        #expect(memory.method(for: ana) == .automatic)
        #expect(memory.method(for: bo) == .rcsOnly)

        memory.setMethod(.rcsOnly, for: ana)
        #expect(memory.method(for: ana) == .rcsOnly)
    }
}
