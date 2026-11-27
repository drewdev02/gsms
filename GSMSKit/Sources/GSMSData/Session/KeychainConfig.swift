import Foundation

public enum KeychainConfig {
    public static func serviceIdentifier(bundleIdentifier: String?) -> String {
        #if DEBUG
        let fallback = "com.gsms.mac.debug"
        #else
        let fallback = "com.gsms.mac"
        #endif
        let base = (bundleIdentifier?.isEmpty == false ? bundleIdentifier! : fallback)
        return "\(base).auth"
    }
}
