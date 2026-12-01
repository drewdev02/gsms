import CommonCrypto
import Foundation
import LocalAuthentication
import Observation
import Security

@MainActor
protocol AppLockCredentialStoring {
    func load() throws -> Data?
    func save(_ data: Data) throws
    func remove() throws
}

@MainActor
private final class KeychainAppLockCredentialStore: AppLockCredentialStoring {
    private let service: String
    private let account = "local-passphrase-verifier"

    init(bundleIdentifier: String?) {
        service = "\(bundleIdentifier ?? "com.gsms.mac").app-lock"
    }

    func load() throws -> Data? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw AppLockError.keychain(status)
        }
        return data
    }

    func save(_ data: Data) throws {
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var query = baseQuery
            attributes.forEach { query[$0.key] = $0.value }
            let addStatus = SecItemAdd(query as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw AppLockError.keychain(addStatus) }
        } else if status != errSecSuccess {
            throw AppLockError.keychain(status)
        }
    }

    func remove() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw AppLockError.keychain(status)
        }
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}

@MainActor
private final class InMemoryAppLockCredentialStore: AppLockCredentialStoring {
    private var credential: Data?

    func load() throws -> Data? { credential }
    func save(_ data: Data) throws { credential = data }
    func remove() throws { credential = nil }
}

enum AppLockError: LocalizedError {
    case passwordTooShort
    case passwordTooLong
    case passwordsDoNotMatch
    case passwordIncorrect
    case keychain(OSStatus)
    case randomGenerationFailed
    case derivationFailed
    case credentialUnavailable

    var errorDescription: String? {
        switch self {
        case .passwordTooShort:
            "Use a password with at least 8 characters."
        case .passwordTooLong:
            "The password is too long."
        case .passwordsDoNotMatch:
            "The passwords do not match."
        case .passwordIncorrect:
            "Incorrect password."
        case .keychain(_):
            "GSMS could not access the local security setting in Keychain."
        case .randomGenerationFailed, .derivationFailed, .credentialUnavailable:
            "GSMS could not update the local password. Try again."
        }
    }
}

@MainActor
@Observable
final class AppLockController {
    private enum Key {
        static let touchIDEnabled = "gsms.lock.touchIDEnabled"
        static let autoLockInterval = "gsms.lock.autoLockInterval"
        static let failedAttempts = "gsms.lock.failedAttempts"
        static let blockedUntil = "gsms.lock.blockedUntil"
    }

    private(set) var isConfigured: Bool
    private(set) var isLocked: Bool
    private(set) var message: String?
    private(set) var isCheckingTouchID = false
    private(set) var isCheckingPassword = false
    var touchIDUnlockEnabled: Bool {
        didSet { defaults.set(touchIDUnlockEnabled, forKey: Key.touchIDEnabled) }
    }
    var autoLockInterval: Int {
        didSet {
            defaults.set(autoLockInterval, forKey: Key.autoLockInterval)
            restartAutoLockTimer()
        }
    }

    var isTouchIDAvailable: Bool {
        let context = LAContext()
        var error: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
            && context.biometryType == .touchID
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let credentialStore: any AppLockCredentialStoring
    @ObservationIgnored private var isAwayFromMainWindow = false
    @ObservationIgnored private var autoLockTask: Task<Void, Never>?
    @ObservationIgnored var onLockChanged: (@MainActor (Bool) -> Void)?

    init(defaults: UserDefaults = .standard, credentialStore: (any AppLockCredentialStoring)? = nil) {
        let resolvedCredentialStore = credentialStore ?? KeychainAppLockCredentialStore(
            bundleIdentifier: Bundle.main.bundleIdentifier
        )
        self.defaults = defaults
        self.credentialStore = resolvedCredentialStore

        let storedInterval = defaults.object(forKey: Key.autoLockInterval) as? Int ?? 300
        self.autoLockInterval = Self.allowedAutoLockIntervals.contains(storedInterval) ? storedInterval : 300
        self.touchIDUnlockEnabled = defaults.bool(forKey: Key.touchIDEnabled)

        let hasCredential: Bool
        do {
            hasCredential = try resolvedCredentialStore.load() != nil
        } catch {
            // A Keychain error must not make the app appear unlocked.
            hasCredential = true
        }
        self.isConfigured = hasCredential
        self.isLocked = hasCredential
    }

    static let allowedAutoLockIntervals = [0, 60, 300, 900, 3600]

    static func isolated(defaults: UserDefaults) -> AppLockController {
        AppLockController(defaults: defaults, credentialStore: InMemoryAppLockCredentialStore())
    }

    func updateActivity(appIsActive: Bool, mainWindowIsVisible: Bool, mainWindowIsKey: Bool) {
        isAwayFromMainWindow = !(appIsActive && mainWindowIsVisible && mainWindowIsKey)
        restartAutoLockTimer()
    }

    func lockNow() {
        guard isConfigured, !isLocked else { return }
        isLocked = true
        message = nil
        autoLockTask?.cancel()
        autoLockTask = nil
        onLockChanged?(true)
    }

    func setPassphrase(_ passphrase: String, confirmation: String) async -> Bool {
        guard !isCheckingPassword else { return false }
        isCheckingPassword = true
        defer { isCheckingPassword = false }
        return await savePassphrase(passphrase, confirmation: confirmation)
    }

    private func savePassphrase(_ passphrase: String, confirmation: String) async -> Bool {
        guard Self.isValidPasswordLength(passphrase) else {
            let isTooLong = passphrase.count > 128 || passphrase.utf8.count > 1024
            message = isTooLong
                ? AppLockError.passwordTooLong.localizedDescription
                : AppLockError.passwordTooShort.localizedDescription
            return false
        }
        guard passphrase == confirmation else {
            message = AppLockError.passwordsDoNotMatch.localizedDescription
            return false
        }

        do {
            let wasConfigured = isConfigured
            let salt = try Self.makeSalt()
            let verifier = try await Self.derive(passphrase, salt: salt)
            try credentialStore.save(salt + verifier)
            isConfigured = true
            isLocked = false
            if !wasConfigured {
                touchIDUnlockEnabled = false
            }
            clearFailedAttempts()
            message = nil
            restartAutoLockTimer()
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    func changePassphrase(current: String, new: String, confirmation: String) async -> Bool {
        guard !isCheckingPassword else { return false }
        isCheckingPassword = true
        defer { isCheckingPassword = false }
        guard await verifyCurrentPassphrase(current) else { return false }
        return await savePassphrase(new, confirmation: confirmation)
    }

    func disablePassphrase(_ passphrase: String) async -> Bool {
        guard !isCheckingPassword else { return false }
        isCheckingPassword = true
        defer { isCheckingPassword = false }
        guard await verifyCurrentPassphrase(passphrase) else { return false }
        do {
            try credentialStore.remove()
            isConfigured = false
            isLocked = false
            touchIDUnlockEnabled = false
            message = nil
            autoLockTask?.cancel()
            autoLockTask = nil
            onLockChanged?(false)
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func unlock(with passphrase: String) async -> Bool {
        guard isLocked else { return true }
        guard !isCheckingPassword, !isCheckingTouchID else { return false }
        isCheckingPassword = true
        defer { isCheckingPassword = false }
        message = nil
        guard !isBlockedByFailedAttempts else {
            message = "Too many attempts. Try again in a few minutes."
            return false
        }
        guard await matchesStoredPassphrase(passphrase) else {
            guard message == nil else { return false }
            recordFailedAttempt()
            message = isBlockedByFailedAttempts
                ? "Too many attempts. Try again in a few minutes."
                : AppLockError.passwordIncorrect.localizedDescription
            return false
        }
        completeUnlock()
        return true
    }

    @discardableResult
    func unlockWithTouchID() async -> Bool {
        guard isLocked, touchIDUnlockEnabled, isTouchIDAvailable,
              !isCheckingPassword, !isCheckingTouchID else { return false }
        isCheckingTouchID = true
        defer { isCheckingTouchID = false }

        let context = LAContext()
        context.localizedCancelTitle = "Use Password"
        do {
            try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: "Unlock GSMS"
            )
            completeUnlock()
            return true
        } catch {
            message = nil
            return false
        }
    }

    func clearAfterSignOut() {
        do {
            try credentialStore.remove()
            isConfigured = false
            isLocked = false
            touchIDUnlockEnabled = false
            clearFailedAttempts()
            message = nil
            autoLockTask?.cancel()
            autoLockTask = nil
            onLockChanged?(false)
        } catch {
            message = error.localizedDescription
        }
    }

    private func verifyCurrentPassphrase(_ passphrase: String) async -> Bool {
        message = nil
        guard !isBlockedByFailedAttempts else {
            message = "Too many attempts. Try again in a few minutes."
            return false
        }
        guard await matchesStoredPassphrase(passphrase) else {
            guard message == nil else { return false }
            recordFailedAttempt()
            message = AppLockError.passwordIncorrect.localizedDescription
            return false
        }
        clearFailedAttempts()
        message = nil
        return true
    }

    private func matchesStoredPassphrase(_ passphrase: String) async -> Bool {
        do {
            guard !passphrase.isEmpty,
                  let record = try credentialStore.load(),
                  record.count == 48 else {
                message = AppLockError.credentialUnavailable.localizedDescription
                return false
            }
            let salt = Data(record.prefix(16))
            let expected = Data(record.suffix(32))
            let candidate = try await Self.derive(passphrase, salt: salt)
            return Self.constantTimeEqual(candidate, expected)
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    private func completeUnlock() {
        isLocked = false
        message = nil
        clearFailedAttempts()
        onLockChanged?(false)
        restartAutoLockTimer()
    }

    private var isBlockedByFailedAttempts: Bool {
        guard let blockedUntil = defaults.object(forKey: Key.blockedUntil) as? Date else { return false }
        return blockedUntil > .now
    }

    private func recordFailedAttempt() {
        let attempts = defaults.integer(forKey: Key.failedAttempts) + 1
        defaults.set(attempts, forKey: Key.failedAttempts)
        guard attempts >= 5 else { return }
        let delay = min(300.0, 5.0 * pow(2.0, Double(attempts - 5)))
        defaults.set(Date.now.addingTimeInterval(delay), forKey: Key.blockedUntil)
    }

    private func clearFailedAttempts() {
        defaults.removeObject(forKey: Key.failedAttempts)
        defaults.removeObject(forKey: Key.blockedUntil)
    }

    private func restartAutoLockTimer() {
        autoLockTask?.cancel()
        autoLockTask = nil
        guard isConfigured, !isLocked, isAwayFromMainWindow, autoLockInterval > 0 else { return }
        let interval = autoLockInterval
        autoLockTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Int64(interval)))
            guard let self, !Task.isCancelled else { return }
            self.lockNow()
        }
    }

    private static func isValidPasswordLength(_ passphrase: String) -> Bool {
        (8...128).contains(passphrase.count) && passphrase.utf8.count <= 1024
    }

    private static func makeSalt() throws -> Data {
        var salt = Data(count: 16)
        let status = salt.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        guard status == errSecSuccess else { throw AppLockError.randomGenerationFailed }
        return salt
    }

    private static func derive(_ passphrase: String, salt: Data) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            try PassphraseVerifier.derive(passphrase, salt: salt)
        }.value
    }

    private static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var difference: UInt8 = 0
        for index in lhs.indices {
            difference |= lhs[index] ^ rhs[index]
        }
        return difference == 0
    }
}

private enum PassphraseVerifier {
    static func derive(_ passphrase: String, salt: Data) throws -> Data {
        let password = Data(passphrase.utf8)
        var output = [UInt8](repeating: 0, count: 32)
        let outputCount = output.count
        let result = password.withUnsafeBytes { passwordBytes in
            salt.withUnsafeBytes { saltBytes in
                output.withUnsafeMutableBytes { outputBytes in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordBytes.baseAddress!.assumingMemoryBound(to: Int8.self),
                        password.count,
                        saltBytes.baseAddress!.assumingMemoryBound(to: UInt8.self),
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        600_000,
                        outputBytes.baseAddress!.assumingMemoryBound(to: UInt8.self),
                        outputCount
                    )
                }
            }
        }
        guard result == kCCSuccess else { throw AppLockError.derivationFailed }
        return Data(output)
    }
}
