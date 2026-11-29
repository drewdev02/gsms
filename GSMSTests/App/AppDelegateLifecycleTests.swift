import Foundation
import GSMSDomain
import Testing
@testable import GSMS

struct AppDelegateLifecycleTests {
    @Test @MainActor func hideOnCloseRespectsPreferenceAndExplicitQuit() {
        #expect(
            AppDelegate.shouldHideOnClose(
                isExplicitQuit: false,
                isTestHost: false,
                isMainWindow: true,
                hideWindowOnClose: true
            ) == true
        )
        #expect(
            AppDelegate.shouldHideOnClose(
                isExplicitQuit: false,
                isTestHost: false,
                isMainWindow: true,
                hideWindowOnClose: false
            ) == false
        )
        #expect(
            AppDelegate.shouldHideOnClose(
                isExplicitQuit: true,
                isTestHost: false,
                isMainWindow: true,
                hideWindowOnClose: true
            ) == false
        )
    }

    @Test func recipientPolicyAcceptsFiveDigitShortCodesAndRejectsTooShort() {
        #expect(NewConversationRecipientPolicy.canAddManualNumber("22395", existingIDs: []) == true)
        #expect(NewConversationRecipientPolicy.canAddManualNumber("729725", existingIDs: []) == true)
        #expect(NewConversationRecipientPolicy.canAddManualNumber("1234", existingIDs: []) == false)
        #expect(NewConversationRecipientPolicy.canAddManualNumber("Alice", existingIDs: []) == false)
        #expect(NewConversationRecipientPolicy.canAddManualNumber("David", existingIDs: []) == false)
        #expect(NewConversationRecipientPolicy.canAddManualNumber("22395", existingIDs: ["22395"]) == false)
    }

    @Test func quotePlaceholderShowsFallbackWhenTargetNotLoadedYet() {
        let missing = MessageQuotePlaceholder.resolve(quotedMessage: nil, replyToMessageID: "msg-older")
        #expect(missing?.author == "Quoted message")

        let loaded = Message(
            id: MessageID(rawValue: "m1"),
            conversationID: ConversationID(rawValue: "c1"),
            senderName: "Alice",
            isOutgoing: false,
            body: "Hi there",
            sentAt: .now,
            status: .delivered
        )
        let resolved = MessageQuotePlaceholder.resolve(quotedMessage: loaded, replyToMessageID: "m1")
        #expect(resolved?.author == "Alice")
        #expect(resolved?.preview == "Hi there")
    }
}
