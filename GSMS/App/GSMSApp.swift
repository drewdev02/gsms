import GSMSData
import GSMSDomain
import SwiftUI

@main
struct GSMSApp: App {
    @State private var store: ChatStore

    init() {
        let isTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        let isDemo = isTestHost || CommandLine.arguments.contains("-uiTestingDemo")
        let initiallyPaired = CommandLine.arguments.contains("-uiTestingPaired")
        let longHistory = CommandLine.arguments.contains("-uiTestingLongHistory")
        let backend: any MessagesBackend = isDemo
            ? FakeBackend(initiallyPaired: initiallyPaired, longHistory: longHistory)
            : LibGMBackend()
        let snapshotStore: LaunchSnapshotStore? = isTestHost ? nil : LaunchSnapshotStore()
        let contactsResolver: (any ContactsResolving)? = isTestHost ? nil : MacContactsResolver()

        _store = State(
            initialValue: ChatStore(
                backend: backend,
                browser: WebViewSignIn(),
                snapshotStore: snapshotStore,
                contactsResolver: contactsResolver
            )
        )
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if case .paired = store.pairingPhase {
                    MainWorkspaceView(store: store)
                } else {
                    SignInPairingView(flow: store.signInFlow)
                }
            }
            .frame(minWidth: 780, minHeight: 540)
            .task {
                await store.start()
            }
        }
    }
}
