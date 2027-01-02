import Security
import XCTest
@testable import VowriteKit

final class KeychainNamespaceTests: XCTestCase {
    func testCredentialsUseOnlyCurrentServices() {
        var requests: [(String, NSDictionary)] = []
        func record(_ operation: String, _ query: CFDictionary) -> OSStatus {
            requests.append((operation, query as NSDictionary))
            return errSecItemNotFound
        }
        let fake = KeychainClient(read: { query, _ in record("read", query) },
                                  update: { query, _ in record("update", query) },
                                  add: { _ = record("add", $0); return errSecSuccess },
                                  delete: { record("delete", $0) })
        KeychainClient.$current.withValue(fake) {
            let config = SplitAPIConfiguration.recommended
            _ = config.missingKeys
            _ = KeyVault.maskedKey(for: .groq)
            _ = config.stt.key
            XCTAssertTrue(KeyVault.saveKey("fixture", for: .groq))
            XCTAssertTrue(KeyVault.deleteKey(for: .groq))
            _ = KeychainHelper.getGoogleAccessToken()
            _ = KeychainHelper.getGoogleRefreshToken()
            _ = KeychainHelper.getGoogleIDToken()
            KeychainHelper.saveGoogleAccessToken("fixture")
            KeychainHelper.saveGoogleRefreshToken("fixture")
            KeychainHelper.saveGoogleIDToken("fixture")
            KeychainHelper.deleteGoogleTokens()
            for id in ["openai", "kimi"] {
                _ = OAuthTokenStore.load(for: id)
                XCTAssertTrue(OAuthTokenStore.save(.init(accessToken: "fixture", refreshToken: nil,
                                                         expiresAt: nil, email: nil), for: id))
                XCTAssertTrue(OAuthTokenStore.delete(for: id))
            }
        }
        #if os(macOS)
        let suffix = ".developer-id"
        #else
        let suffix = ""
        #endif
        let accounts = ["provider.Groq", "provider.DeepSeek"] + Array(repeating: "provider.Groq", count: 5)
            + ["access_token", "refresh_token", "id_token", "access_token", "access_token",
               "refresh_token", "refresh_token", "id_token", "id_token", "access_token", "refresh_token", "id_token"]
            + Array(repeating: "openai", count: 4) + Array(repeating: "kimi", count: 4)
        XCTAssertEqual(requests.count, accounts.count)
        for ((operation, query), account) in zip(requests, accounts) {
            let service = account.hasPrefix("provider.") ? "api-key" :
                account.hasSuffix("_token") ? "google-oauth" : "oauth"
            var expected: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                           kSecAttrAccount as String: account,
                                           kSecAttrService as String: "com.vowrite." + service + suffix]
            #if os(iOS)
            expected[kSecAttrAccessGroup as String] = "C2H6PL267S.com.vowrite.shared"
            #endif
            if operation == "read" {
                expected[kSecReturnData as String] = true
                expected[kSecMatchLimit as String] = kSecMatchLimitOne
            }
            if operation == "add" || operation == "update", service == "oauth" {
                expected[kSecAttrSynchronizable as String] = false
            }
            if operation == "add" {
                expected[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
                let fixture = service == "oauth" ? Data(#"{"accessToken":"fixture"}"#.utf8).base64EncodedString() : "fixture"
                expected[kSecValueData as String] = Data(fixture.utf8)
            }
            XCTAssertEqual(query, expected as NSDictionary, operation)
        }
    }
}

#if os(macOS)
extension KeychainNamespaceTests {
    func testStartupMigrationsNeverRequestLegacyCredentials() {
        let defaults = VowriteStorage.defaults
        let flags = ["minimax_split.migration.v1.complete", "minimax_oauth.purge.v1.complete",
                     StorageKeys.splitAPIMigrationV1Complete]
        let keys = flags + [
            StorageKeys.splitAPISTTProvider, StorageKeys.splitAPISTTModel, StorageKeys.splitAPISTTBaseURL,
            StorageKeys.splitAPIPolishProvider, StorageKeys.splitAPIPolishModel, StorageKeys.splitAPIPolishBaseURL,
            StorageKeys.splitAPISelectedPresetID, StorageKeys.splitAPIInvalidatedPresetID,
            "auth.method.minimax", "auth.method.minimax_cn", "auth.method.minimax_intl",
            "apiProvider", "dualAPI_sttProvider", "dualAPI_polishProvider"
        ]
        let snapshot = keys.map { ($0, defaults.object(forKey: $0)) }
        defer { for (key, value) in snapshot { defaults.set(value, forKey: key) } }
        flags.forEach(defaults.removeObject)
        func unexpected(_ query: CFDictionary) -> OSStatus {
            XCTFail("Startup accessed \((query as NSDictionary)[kSecAttrService] ?? "unknown")")
            return errSecItemNotFound
        }
        let fake = KeychainClient(read: { query, _ in unexpected(query) },
                                  update: { query, _ in unexpected(query) },
                                  add: unexpected, delete: unexpected)
        KeychainClient.$current.withValue(fake) {
            MiniMaxMigration.runIfNeeded()
            MiniMaxOAuthPurge.runIfNeeded()
            APIConfigMigration.runIfNeeded()
        }
        XCTAssertTrue(flags.allSatisfy(defaults.bool))
    }
}
#endif
