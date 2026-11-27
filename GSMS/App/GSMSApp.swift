import GSMSData
import GSMSDomain
import SwiftUI

@main
struct GSMSApp: App {
    @State private var store: ChatStore

    init() {
        let isTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        let isDemo = isTestHost || CommandLine.arguments.contains("-uiTestingDemo")
        let backend: any MessagesBackend = isDemo
            ? FakeBackend(initiallyPaired: false)
            : LibGMBackend()
        _store = State(initialValue: ChatStore(backend: backend, browser: WebViewSignIn()))
    }

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                Group {
                    if case .paired = store.pairingPhase {
                        ConnectedSpikeView(store: store)
                    } else {
                        SignInPairingView(flow: store.signInFlow)
                    }
                }
            }
            .frame(minWidth: 640, minHeight: 500)
            .task {
                await store.start()
            }
        }
    }
}
