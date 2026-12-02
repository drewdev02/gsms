import Foundation
import Testing

@testable import GSMS

struct UpdatesTests {
    @Test func theAppDeclaresItsFeedAndKey() {
        let info = Bundle.main.infoDictionary ?? [:]
        #expect(
            info["SUFeedURL"] as? String
                == "https://github.com/drewdev02/gsms/releases/latest/download/appcast.xml"
        )
        #expect((info["SUPublicEDKey"] as? String)?.isEmpty == false)
    }

    @Test func onlyALiveReleaseBuildChecksForUpdates() {
        #expect(Updates.shouldStart(live: true, debug: false))
        #expect(!Updates.shouldStart(live: true, debug: true))
        #expect(!Updates.shouldStart(live: false, debug: false))
        #expect(!Updates.shouldStart(live: false, debug: true))
    }

    @Test func uiTestingAndTestHostLaunchesAreNotLive() {
        #expect(Updates.isLiveLaunch(runningInTests: false, arguments: ["GSMS"]))
        #expect(!Updates.isLiveLaunch(runningInTests: true, arguments: ["GSMS"]))
        #expect(!Updates.isLiveLaunch(runningInTests: false, arguments: ["GSMS", "-uiTestingDemo"]))
        #expect(!Updates.isLiveLaunch(runningInTests: false, arguments: ["GSMS", "-uiTestingPaired"]))
    }

    @MainActor @Test func anUnstartedUpdaterHasNoMenuItem() {
        let updates = Updates(start: false)
        #expect(!updates.isActive)
        #expect(!updates.canCheck)

        let testHostUpdates = Updates.makeForCurrentLaunch(runningInTests: true, arguments: ["GSMS"])
        #expect(!testHostUpdates.isActive)
        #expect(!testHostUpdates.canCheck)
    }
}
