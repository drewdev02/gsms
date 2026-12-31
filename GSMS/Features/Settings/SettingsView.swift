import AppKit
import GSMSDomain
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var store: ChatStore
    @Bindable var appLock: AppLockController

    var body: some View {
        Group {
            if appLock.isLocked {
                AppLockScreen(appLock: appLock, store: store)
            } else {
                settingsTabs
            }
        }
        .frame(width: 560, height: 440)
    }

    private var settingsTabs: some View {
        TabView {
            GeneralSettingsTab(preferences: store.preferences)
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }

            AppearanceSettingsTab(preferences: store.preferences)
                .tabItem {
                    Label("Appearance", systemImage: "paintbrush")
                }

            NotificationSettingsTab(preferences: store.preferences)
                .tabItem {
                    Label("Notifications & OTP", systemImage: "bell.badge")
                }

            AccountSettingsTab(store: store)
                .tabItem {
                    Label("Account", systemImage: "person.crop.circle")
                }

            AppLockSettingsTab(appLock: appLock)
                .tabItem {
                    Label("Privacy & Security", systemImage: "lock.shield")
                }

            DiagnosticsSettingsTab(store: store)
                .tabItem {
                    Label("Diagnostics", systemImage: "stethoscope")
                }
        }
    }
}

private struct GeneralSettingsTab: View {
    @Bindable var preferences: AppPreferences
    @State private var launchAtLogin = false
    @State private var launchStatusMessage: String?
    @State private var showResetConfirmation = false

    var body: some View {
        Form {
            Section("Startup & Window") {
                Toggle("Launch GSMS at login", isOn: launchBinding)
                if let launchStatusMessage {
                    Text(launchStatusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Toggle("Closing window hides app instead of quitting", isOn: $preferences.hideWindowOnClose)
            }

            Section("Menu Bar & Hotkey") {
                Toggle("Show GSMS icon in menu bar", isOn: $preferences.showMenuBarItem)
                Toggle("Show or hide the window with a global shortcut", isOn: $preferences.globalHotKeyEnabled)
                HotKeyRecorderView(preferences: preferences)
            }

            Section {
                Button("Reset All Preferences to Defaults…") {
                    showResetConfirmation = true
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            "Reset all preferences to their defaults?",
            isPresented: $showResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Reset Preferences", role: .destructive) {
                preferences.resetToDefaults()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your messages aren't deleted and you stay signed in.")
        }
        .onAppear {
            refreshLaunchAtLoginState()
        }
    }

    private var launchBinding: Binding<Bool> {
        Binding(
            get: { launchAtLogin },
            set: { newValue in
                do {
                    if newValue {
                        try SMAppService.mainApp.register()
                    } else {
                        try SMAppService.mainApp.unregister()
                    }
                    launchAtLogin = SMAppService.mainApp.status == .enabled
                    launchStatusMessage = nil
                } catch {
                    launchAtLogin = SMAppService.mainApp.status == .enabled
                    launchStatusMessage = "Login item requires a signed app bundle."
                }
            }
        )
    }

    private func refreshLaunchAtLoginState() {
        let status = SMAppService.mainApp.status
        launchAtLogin = status == .enabled
        if status == .requiresApproval {
            launchStatusMessage = "Approve GSMS under System Settings > General > Login Items."
        }
    }
}

private struct AppearanceSettingsTab: View {
    @Bindable var preferences: AppPreferences

    var body: some View {
        Form {
            Section("Theme & Layout") {
                Picker("Theme", selection: $preferences.appearanceMode) {
                    ForEach(AppearanceMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Message Density", selection: $preferences.messageDensity) {
                    ForEach(MessageDensity.allCases, id: \.self) { density in
                        Text(density.title).tag(density)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("Text Size") {
                HStack {
                    Slider(value: $preferences.fontScale, in: AppPreferences.fontScaleRange, step: 0.05) {
                        Text("Text size")
                    }
                    .labelsHidden()
                    .accessibilityValue("\(Int((preferences.fontScale * 100).rounded())) percent")
                    Text("\(Int((preferences.fontScale * 100).rounded()))%")
                        .monospacedDigit()
                        .frame(width: 52, alignment: .trailing)
                    Button("Reset") {
                        preferences.fontScale = 1.0
                    }
                    .controlSize(.small)
                }
            }

            Section("Rich Content") {
                Toggle("Show web link previews for HTTPS links", isOn: $preferences.showLinkPreviews)
            }
        }
        .formStyle(.grouped)
    }
}

private struct NotificationSettingsTab: View {
    @Bindable var preferences: AppPreferences

    var body: some View {
        Form {
            Section("Alerts") {
                Toggle("Play notification sound", isOn: $preferences.soundOnNotification)
            }

            Section("2FA Verification Codes (OTP)") {
                Toggle("Automatically copy detected OTP codes", isOn: $preferences.autoCopyOTP)
                Toggle(
                    "Also auto-copy when GSMS window is frontmost",
                    isOn: $preferences.autoCopyOTPWhileFrontmost
                )
                .disabled(!preferences.autoCopyOTP)

                Picker("Clear copied OTP after", selection: $preferences.otpClipboardClearDelaySeconds) {
                    Text("Never").tag(0)
                    Text("1 minute").tag(60)
                    Text("3 minutes").tag(180)
                    Text("5 minutes").tag(300)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct AccountSettingsTab: View {
    @Bindable var store: ChatStore
    @State private var cacheNotice: String?
    @State private var showUnpairConfirmation = false

    var body: some View {
        Form {
            Section("Google Messages Connection") {
                LabeledContent("Status") {
                    Text(DiagnosticsFormatter.statusLabel(for: store.connectionHealth))
                }
                if !store.connectionModel.simCards.isEmpty {
                    ForEach(store.connectionModel.simCards) { sim in
                        LabeledContent("SIM \(sim.simNumber)") {
                            Text(sim.isDefault ? "\(sim.carrierName) (Default)" : sim.carrierName)
                        }
                    }
                }
                Button("Reconnect Now") {
                    Task { await store.reconnect() }
                }

                Text("Remove this Mac's pairing. Pair again to send or receive messages.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button("Sign Out & Unpair", role: .destructive) {
                    showUnpairConfirmation = true
                }
            }

            Section("Local Media Cache") {
                Button("Clear Cached Media Files") {
                    Task {
                        await store.clearMediaCache()
                        cacheNotice = "Local attachment cache cleared."
                    }
                }
                if let cacheNotice {
                    Text(cacheNotice)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            "Sign out and unpair this Mac from Google Messages?",
            isPresented: $showUnpairConfirmation,
            titleVisibility: .visible
        ) {
            Button("Sign Out & Unpair", role: .destructive) {
                Task { await store.signOut() }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

private struct DiagnosticsSettingsTab: View {
    @Bindable var store: ChatStore
    @State private var copiedFeedback = false

    private var summaryText: String {
        let totalMessages = store.timelineModel.messagesByConversation.values.reduce(0) { $0 + $1.count }
        return DiagnosticsFormatter.redactedSummary(
            health: store.connectionHealth,
            simCards: store.connectionModel.simCards,
            conversationCount: store.conversationsModel.all.count,
            messageCount: totalMessages,
            errorMessage: store.errorMessage
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Diagnostic output scrubs phone numbers, session tokens, cookies, and message text.")
                .font(.caption)
                .foregroundStyle(.secondary)

            ScrollView {
                Text(summaryText)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
            )

            HStack {
                Button(copiedFeedback ? "Copied!" : "Copy Redacted Summary") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(summaryText, forType: .string)
                    copiedFeedback = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copiedFeedback = false
                    }
                }
                .buttonStyle(.borderedProminent)
                Spacer()
            }
        }
        .padding(18)
    }
}
