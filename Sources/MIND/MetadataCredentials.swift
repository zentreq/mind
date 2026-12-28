import Foundation
import Security
import AppKit

enum MetadataCredentials {
    private static let service = "org.zentreq.mind.tmdb"
    private static let account = "api-read-token"
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service, kSecAttrAccount as String: account]
    }
    static func token() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func configure() -> String? {
        let alert = NSAlert()
        alert.messageText = "Optional TMDb fallback"
        alert.informativeText = "Use your own TMDb API Read Access Token, available in your TMDb account's API settings. Apple is tried first. The token stays in the macOS Keychain; it is never stored in the movie index or sent to other providers."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 24))
        field.placeholderString = "Paste TMDb API read access token"
        alert.accessoryView = field
        alert.addButton(withTitle: "Save token")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Remove token")
        let choice = alert.runModal()
        if choice == .alertThirdButtonReturn {
            let result = SecItemDelete(query as CFDictionary)
            return result == errSecSuccess || result == errSecItemNotFound ? "TMDb token removed." : "Could not remove TMDb token."
        }
        guard choice == .alertFirstButtonReturn else { return nil }
        let token = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, !token.contains(where: { $0.isWhitespace || $0.isNewline }) else { return "Enter a valid TMDb token." }
        let data = Data(token.utf8)
        let attributes: [String: Any] = [kSecValueData as String: data]
        var result = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if result == errSecItemNotFound {
            var new = query
            new[kSecValueData as String] = data
            result = SecItemAdd(new as CFDictionary, nil)
        }
        return result == errSecSuccess ? "TMDb fallback enabled. Retry unmatched to use it." : "Could not save the TMDb token to Keychain."
    }
}
