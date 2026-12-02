import Combine
import Sparkle
import SwiftUI

/// Sparkle's standard updater: daily automatic checks, release-notes update window,
/// and `GSMS ▸ Check for Updates…`. Only live Release builds start it.
@MainActor
final class Updates: ObservableObject {
    private let controller: SPUStandardUpdaterController?
    @Published private(set) var canCheck = false

    nonisolated static func isLiveLaunch(runningInTests: Bool, arguments: [String]) -> Bool {
        !runningInTests && !arguments.contains(where: { $0.hasPrefix("-uiTesting") })
    }

    /// Tests, demo, and UI-testing launches are not live; Debug builds never auto-update into Release.
    nonisolated static func shouldStart(live: Bool, debug: Bool) -> Bool {
        live && !debug
    }

    static func makeForCurrentLaunch(
        runningInTests: Bool = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil,
        arguments: [String] = CommandLine.arguments
    ) -> Updates {
        #if DEBUG
            let isDebug = true
        #else
            let isDebug = false
        #endif
        let live = isLiveLaunch(runningInTests: runningInTests, arguments: arguments)
        return Updates(start: shouldStart(live: live, debug: isDebug))
    }

    init(start: Bool) {
        guard start else {
            controller = nil
            return
        }
        let controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        self.controller = controller
        controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: RunLoop.main)
            .assign(to: &$canCheck)
    }

    var isActive: Bool { controller != nil }

    func check() {
        controller?.checkForUpdates(nil)
    }
}

struct CheckForUpdatesItem: View {
    @ObservedObject var updates: Updates

    var body: some View {
        if updates.isActive {
            Button("Check for Updates…") {
                updates.check()
            }
            .disabled(!updates.canCheck)
        }
    }
}
