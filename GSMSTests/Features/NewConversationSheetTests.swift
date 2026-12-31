import Testing
@testable import GSMS

struct NewConversationSheetTests {
    private typealias Policy = NewConversationRecipientPolicy

    @Test func returnWithATypedNumberAddsItInsteadOfStartingTheChat() {
        let action = Policy.submitAction(
            hasTypedText: true,
            canAddManualNumber: true,
            hasFirstMatch: true,
            hasRecipients: true
        )
        #expect(action == .addTypedNumber)
    }

    @Test func returnWithTypedNameAddsTheFirstMatchOrDoesNothing() {
        #expect(Policy.submitAction(
            hasTypedText: true, canAddManualNumber: false, hasFirstMatch: true, hasRecipients: true
        ) == .addFirstMatch)
        #expect(Policy.submitAction(
            hasTypedText: true, canAddManualNumber: false, hasFirstMatch: false, hasRecipients: true
        ) == .nothing)
    }

    @Test func returnWithNothingTypedStartsTheChatWhenThereAreRecipients() {
        #expect(Policy.submitAction(
            hasTypedText: false, canAddManualNumber: false, hasFirstMatch: true, hasRecipients: true
        ) == .startChat)
    }

    @Test func returnWithNothingTypedAndNoRecipientsDoesNothing() {
        #expect(Policy.submitAction(
            hasTypedText: false, canAddManualNumber: false, hasFirstMatch: true, hasRecipients: false
        ) == .nothing)
    }

    @Test func downAndUpMoveOneSuggestionAndStopAtTheEnds() {
        let ids = ["typed", "ana", "bo"]
        #expect(Policy.nextHighlight(current: nil, in: ids, step: 1) == "typed")
        #expect(Policy.nextHighlight(current: "typed", in: ids, step: 1) == "ana")
        #expect(Policy.nextHighlight(current: "bo", in: ids, step: 1) == "bo")
        #expect(Policy.nextHighlight(current: "ana", in: ids, step: -1) == "typed")
        #expect(Policy.nextHighlight(current: "typed", in: ids, step: -1) == "typed")
    }

    @Test func upWithNothingHighlightedPicksTheLastSuggestion() {
        #expect(Policy.nextHighlight(current: nil, in: ["ana", "bo"], step: -1) == "bo")
    }

    @Test func noSuggestionsMeansNoHighlight() {
        let empty: [String] = []
        #expect(Policy.nextHighlight(current: nil, in: empty, step: 1) == nil)
        #expect(Policy.nextHighlight(current: "ana", in: empty, step: -1) == nil)
    }
}
