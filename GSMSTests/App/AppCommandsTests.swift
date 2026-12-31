import Testing
@testable import GSMS

struct AppCommandsTests {
    @Test func selectTitleUsesNameAndHidesItWhileLocked() {
        #expect(ConversationMenuTitle.selectTitle(slot: 1, name: "Ana García") == "Ana García")
        #expect(ConversationMenuTitle.selectTitle(slot: 2, name: nil) == "Conversation 2")
        #expect(ConversationMenuTitle.selectTitle(slot: 3, name: "  ") == "Conversation 3")
    }

    @Test func selectTitleShortensLongNames() {
        let title = ConversationMenuTitle.selectTitle(slot: 1, name: String(repeating: "A", count: 40))
        #expect(title.count == ConversationMenuTitle.maxNameLength)
        #expect(title.hasSuffix("…"))
    }
}
