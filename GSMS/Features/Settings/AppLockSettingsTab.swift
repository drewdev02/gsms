import AppKit
import SwiftUI

struct AppLockSettingsTab: View {
    @Bindable var appLock: AppLockController

    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var confirmation = ""

    var body: some View {
        Form {
            Section("Local Password") {
                if appLock.isConfigured {
                    SecureField("Current password", text: $currentPassword)
                        .disabled(appLock.isCheckingPassword)
                    SecureField("New password", text: $newPassword)
                        .disabled(appLock.isCheckingPassword)
                    SecureField("Confirm new password", text: $confirmation)
                        .disabled(appLock.isCheckingPassword)

                    HStack {
                        Button("Change Password") {
                            Task {
                                if await appLock.changePassphrase(
                                    current: currentPassword,
                                    new: newPassword,
                                    confirmation: confirmation
                                ) {
                                    clearPasswordFields()
                                }
                            }
                        }
                        .disabled(appLock.isCheckingPassword || currentPassword.isEmpty || newPassword.isEmpty || confirmation.isEmpty)

                        Button("Turn Off Password", role: .destructive) {
                            Task {
                                if await appLock.disablePassphrase(currentPassword) {
                                    clearPasswordFields()
                                }
                            }
                        }
                        .disabled(appLock.isCheckingPassword || currentPassword.isEmpty)
                    }
                } else {
                    SecureField("Password (at least 8 characters)", text: $newPassword)
                        .disabled(appLock.isCheckingPassword)
                    SecureField("Confirm password", text: $confirmation)
                        .disabled(appLock.isCheckingPassword)
                    Button("Set Password") {
                        Task {
                            if await appLock.setPassphrase(newPassword, confirmation: confirmation) {
                                clearPasswordFields()
                            }
                        }
                    }
                    .disabled(appLock.isCheckingPassword || newPassword.isEmpty || confirmation.isEmpty)
                }

                if appLock.isCheckingPassword {
                    ProgressView()
                        .controlSize(.small)
                }

                if let message = appLock.message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                if appLock.isConfigured {
                    Text("GSMS will ask for this password when it launches.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Unlock") {
                Toggle("Unlock with Touch ID", isOn: $appLock.touchIDUnlockEnabled)
                    .disabled(!appLock.isConfigured || !appLock.isTouchIDAvailable)
                if !appLock.isTouchIDAvailable {
                    Text("Touch ID is unavailable or not configured on this Mac.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Automatic Lock") {
                Picker("Lock when GSMS is away for", selection: $appLock.autoLockInterval) {
                    Text("Never").tag(0)
                    Text("1 minute").tag(60)
                    Text("5 minutes").tag(300)
                    Text("15 minutes").tag(900)
                    Text("1 hour").tag(3600)
                }
                .disabled(!appLock.isConfigured)
                Text("GSMS also locks each time it launches. Use ⌘L to lock at any time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func clearPasswordFields() {
        currentPassword = ""
        newPassword = ""
        confirmation = ""
    }
}

struct AppLockScreen: View {
    @Bindable var appLock: AppLockController
    @Bindable var store: ChatStore

    @State private var password = ""
    @State private var confirmSignOut = false

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.fill")
                .font(.system(size: 34))
                .foregroundStyle(.secondary)
            Text("GSMS is Locked")
                .font(.title2.weight(.semibold))
            Text("Enter your local password to view your messages.")
                .foregroundStyle(.secondary)

            SecureField("Password", text: $password)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 280)
                .onSubmit(tryPassword)
                .disabled(appLock.isCheckingPassword || appLock.isCheckingTouchID)

            HStack(spacing: 10) {
                Button("Unlock", action: tryPassword)
                    .buttonStyle(.borderedProminent)
                    .disabled(password.isEmpty || appLock.isCheckingPassword || appLock.isCheckingTouchID)

                if appLock.touchIDUnlockEnabled && appLock.isTouchIDAvailable {
                    Button {
                        Task { await appLock.unlockWithTouchID() }
                    } label: {
                        Label("Touch ID", systemImage: "touchid")
                    }
                    .disabled(appLock.isCheckingTouchID || appLock.isCheckingPassword)
                }
            }

            if appLock.isCheckingPassword || appLock.isCheckingTouchID {
                ProgressView()
                    .controlSize(.small)
            }

            if let message = appLock.message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Button("Forgot password? Sign out and clear local data…") {
                confirmSignOut = true
            }
            .buttonStyle(.link)
            .font(.caption)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .confirmationDialog(
            "Sign out and clear GSMS data on this Mac?",
            isPresented: $confirmSignOut,
            titleVisibility: .visible
        ) {
            Button("Sign Out & Clear Local Data", role: .destructive) {
                Task {
                    await store.signOut()
                    appLock.clearAfterSignOut()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the Google Messages pairing and the local message cache. You will need to pair this Mac again.")
        }
    }

    private func tryPassword() {
        let candidate = password
        password = ""
        Task { await appLock.unlock(with: candidate) }
    }
}
