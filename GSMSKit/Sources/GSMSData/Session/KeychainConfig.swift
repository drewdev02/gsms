import Foundation

public enum KeychainConfig {
    public static func serviceIdentifier(bundleIdentifier: String?) -> String {
        let base = (bundleIdentifier?.isEmpty == false ? bundleIdentifier! : "com.gsms.mac")
        return "\(base).auth"
    }
}
