import Foundation

// MARK: - OAuthToken

public struct OAuthToken: Codable {
    public let accessToken: String
    public let refreshToken: String?
    public let expiresAt: Date?
    public let email: String?
    /// Provider-specific base URL override (e.g. Kimi Code uses api.kimi.com/coding/v1).
    /// nil means use the provider's default baseURL from providers.json.
    public let baseURL: String?

    public init(accessToken: String,
                refreshToken: String?,
                expiresAt: Date?,
                email: String?,
                baseURL: String? = nil) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.email = email
        self.baseURL = baseURL
    }

    /// True if the token is definitively past its expiry date.
    public var isExpired: Bool {
        isExpired(now: Date())
    }

    /// True if the token is past its expiry date as of `now`. Exposed separately
    /// from the `isExpired` property (which always uses the live clock) so
    /// boundary conditions are testable with a fixed reference date.
    public func isExpired(now: Date) -> Bool {
        guard let exp = expiresAt else { return false }
        return now >= exp
    }

    /// True if the token expires within `minutes` minutes of `now` (defaults to
    /// the live clock; override for deterministic boundary testing).
    public func expiresWithin(minutes: Double, now: Date = Date()) -> Bool {
        guard let exp = expiresAt else { return false }
        return now.addingTimeInterval(minutes * 60) >= exp
    }
}

// Keep a rotated login in memory only until Keychain becomes writable again.
final class PendingLogin {
    private let lock = NSLock()
    private var value: OAuthToken?
    private var generation = UUID()
    var token: OAuthToken? { lock.withLock { value } }
    var session: UUID { lock.withLock { generation } }

    func snapshot(_ load: () -> OAuthToken?) -> (UUID, OAuthToken?) {
        let beforeRead = session
        return (beforeRead, load())
    }

    func persist(_ token: OAuthToken, session: UUID? = nil, save: (OAuthToken) -> Bool) -> Bool {
        lock.withLock {
            guard session == nil || generation == session else { return false }
            let saved = save(token)
            value = saved ? nil : token
            return saved
        }
    }

    func retry(_ save: (OAuthToken) -> Bool) -> Bool {
        lock.withLock {
            guard let value, save(value) else { return false }
            self.value = nil
            return true
        }
    }

    @discardableResult
    func clear(session: UUID? = nil, keepOnFailure: Bool = false, replacing: () -> Bool = { true }) -> Bool {
        lock.withLock {
            guard session == nil || generation == session else { return false }
            let success = replacing()
            if !success && keepOnFailure { return false }
            value = nil
            generation = UUID()
            return success
        }
    }
}

// MARK: - OAuthTokenStore

public enum OAuthTokenStore {

    static let pending = PendingLogin()
    public static let loginChanged = Notification.Name("VowriteChatGPTLoginChanged")
    public static var loginWarning: String? {
        guard pending.token != nil else { return nil }
        return interfaceText("ChatGPT 登录信息未存入钥匙串。退出应用后可能需要重新登录。",
                             "Couldn’t save your ChatGPT sign-in to Keychain. You may need to sign in again after quitting.")
    }

    static func writeRefresh(_ token: OAuthToken) -> Bool {
        save(token, for: "openai", service: service, update: KeychainClient.current.update)
    }

    private static let service = "com.vowrite.oauth" + KeychainClient.suffix

    /// Saves an OAuth token for a provider. Overwrites any existing token.
    @discardableResult
    public static func save(_ token: OAuthToken, for providerID: String) -> Bool {
        if providerID == "openai" { return pending.clear(keepOnFailure: true) { writeRefresh(token) } }
        return save(token, for: providerID, service: service, update: KeychainClient.current.update)
    }

    static func save(_ token: OAuthToken, for providerID: String, service: String,
                     update: (CFDictionary, CFDictionary) -> OSStatus) -> Bool {
        guard let data = try? JSONEncoder().encode(token) else { return false }
        let value = data.base64EncodedString()

        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: providerID
        ]
        #if os(iOS)
        query[kSecAttrAccessGroup as String] = "C2H6PL267S.com.vowrite.shared"
        #endif

        query[kSecAttrSynchronizable as String] = false
        return KeychainHelper.upsert(query: query, data: Data(value.utf8), update: update,
                                     add: KeychainClient.current.add)
    }

    /// Loads the stored OAuth token for a provider. Returns nil if none exists.
    public static func load(for providerID: String) -> OAuthToken? {
        if providerID == "openai", let token = pending.token { return token }
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: providerID,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        #if os(iOS)
        query[kSecAttrAccessGroup as String] = "C2H6PL267S.com.vowrite.shared"
        #endif

        var result: AnyObject?
        guard KeychainClient.current.read(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let string = String(data: data, encoding: .utf8),
              let tokenData = Data(base64Encoded: string) else { return nil }

        return try? JSONDecoder().decode(OAuthToken.self, from: tokenData)
    }

    /// Deletes the stored OAuth token for a provider.
    @discardableResult
    public static func delete(for providerID: String) -> Bool {
        if providerID == "openai" { return pending.clear { remove(providerID) } }
        return remove(providerID)
    }

    static func remove(_ providerID: String) -> Bool {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: providerID
        ]
        #if os(iOS)
        query[kSecAttrAccessGroup as String] = "C2H6PL267S.com.vowrite.shared"
        #endif
        let status = KeychainClient.current.delete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
