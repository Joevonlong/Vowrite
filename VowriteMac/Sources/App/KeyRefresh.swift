import Foundation
import VowriteKit

/// Snapshot only the providers selected at upgrade. An empty list is permanent,
/// so a new install, later plan change or deliberate deletion cannot re-arm it.
struct KeyRefresh {
    let defaults: UserDefaults
    static let current = KeyRefresh(defaults: .standard)
    private let key = "developerID.pendingProviders"

    func begin(upgrading: Bool, providers: [APIProvider]) {
        guard defaults.object(forKey: key) == nil else { return }
        defaults.set(upgrading ? providers.filter(\.requiresAPIKey).map(\.providerID) : [], forKey: key)
    }

    private var pending: [String] { defaults.stringArray(forKey: key) ?? [] }

    func resolve(_ provider: APIProvider) {
        guard pending.contains(provider.providerID) else { return }
        defaults.set(pending.filter { $0 != provider.providerID }, forKey: key)
    }

    func dismiss() { defaults.set([String](), forKey: key) }

    func usesLogin(_ provider: APIProvider) -> Bool {
        provider == .openai && defaults.string(forKey: StorageKeys.authMethodOpenAI) == "oauth"
    }

    func message(for provider: APIProvider) -> String? {
        guard pending.contains(provider.providerID) else { return nil }
        if usesLogin(provider) {
            return interfaceText("这次更新更换了应用签名，请重新登录 \(provider.settingsName)",
                                 "This update changed the app signature. Please sign in again to \(provider.settingsName).")
        }
        return interfaceText("这次更新更换了应用签名，请重新填写 \(provider.settingsName) 的 API 密钥",
                             "This update changed the app signature. Please re-enter your \(provider.settingsName) API key.")
    }
}
