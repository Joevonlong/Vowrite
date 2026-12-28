// VowriteMac/Sources/Views/Settings/OpenAICodexOAuthCard.swift
import SwiftUI
import VowriteKit
import AuthenticationServices

/// Compact OAuth section shown below the standard OpenAI API Key row.
/// Allows ChatGPT Plus/Pro users to sign in with their subscription account
/// as an alternative to providing an API Key.
struct OpenAICodexOAuthSection: View {
    var changed: () -> Void = {}
    @State private var isAuthenticating = false
    @State private var authError: String?

    @State private var warning = OAuthTokenStore.loginWarning
    private var hasOAuth: Bool { KeyVault.hasValidOAuthToken(for: .openai) }
    private var isOAuthMode: Bool { KeyVault.preferredAuthMethod(for: .openai) == "oauth" }
    private var storedToken: OAuthToken? { OAuthTokenStore.load(for: "openai") }
    private var isExpired: Bool { storedToken?.isExpired ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: VW.Spacing.xl) {
            Text(interfaceText("用 ChatGPT Plus 或 Pro 订阅登录。", "Connect with your ChatGPT Plus or Pro subscription."))
                .font(.system(size: 13))
                .foregroundStyle(VW.Colors.Text.secondary)
                .onReceive(NotificationCenter.default.publisher(for: OAuthTokenStore.loginChanged).receive(on: RunLoop.main)) { _ in
                    warning = OAuthTokenStore.loginWarning
                }
            if isOAuthMode, let warning, OAuthTokenStore.loginWarning != nil {
                Text(warning).foregroundStyle(VW.Colors.Status.warning)
            }
            if isOAuthMode && hasOAuth {
                // Active OAuth session
                HStack(spacing: VW.Spacing.md) {
                    Image(systemName: "person.circle.fill").foregroundColor(VW.Colors.Status.success)
                    if let email = storedToken?.email {
                        Text(email).font(.caption)
                    }
                    Text(interfaceText("已连接 ChatGPT", "ChatGPT connected")).font(.caption).foregroundColor(VW.Colors.Text.secondary)
                    Spacer()
                    Button(interfaceText("使用密钥", "Use API Key")) {
                        KeyVault.setPreferredAuthMethod("apiKey", for: .openai)
                        changed()
                    }
                    .font(.caption).buttonStyle(.borderless)
                    Button(interfaceText("退出登录", "Sign Out")) {
                        OpenAICodexOAuthService.signOut()
                        changed()
                    }
                    .font(.caption).buttonStyle(.borderless).foregroundColor(VW.Colors.Status.error)
                }
            } else if isOAuthMode && isExpired {
                // Expired OAuth session
                HStack(spacing: VW.Spacing.md) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundColor(VW.Colors.Status.warning)
                    Text(interfaceText("ChatGPT 登录已过期", "ChatGPT session expired")).font(.caption).foregroundColor(VW.Colors.Text.secondary)
                    Spacer()
                    Button(interfaceText("重新登录", "Sign In Again")) { startOAuthFlow() }
                        .font(.caption).buttonStyle(.borderless)
                    Button(interfaceText("使用密钥", "Use API Key")) {
                        KeyVault.setPreferredAuthMethod("apiKey", for: .openai)
                        changed()
                    }
                    .font(.caption).buttonStyle(.borderless)
                }
            } else {
                // Default: show sign-in option
                HStack(spacing: VW.Spacing.md) {
                    Button {
                        startOAuthFlow()
                    } label: {
                        Label(interfaceText("用 ChatGPT 登录", "Sign In with ChatGPT"), systemImage: "person.circle")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .disabled(isAuthenticating)
                }
            }

            if isAuthenticating {
                HStack(spacing: VW.Spacing.md) {
                    ProgressView().controlSize(.small)
                    Text(interfaceText("等待登录…", "Waiting for sign-in…"))
                        .font(.system(size: 13))
                        .foregroundStyle(VW.Colors.Text.secondary)
                }
            }

            if let error = authError {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.system(size: 13))
                    .foregroundColor(VW.Colors.Status.error)
            }
        }
    }

    private func startOAuthFlow() {
        isAuthenticating = true
        authError = nil
        Task { @MainActor in
            do {
                let anchor = NSApp.keyWindow ?? NSApp.windows.first ?? ASPresentationAnchor()
                _ = try await OpenAICodexOAuthService.signIn(presentationAnchor: anchor)
                KeyVault.setPreferredAuthMethod("oauth", for: .openai)
                changed()
            } catch is CancellationError {
                // User cancelled
            } catch let error as OpenAICodexOAuthError {
                switch error {
                case .storageFailed: authError = error.localizedDescription
                case .invalidState: authError = interfaceText("无法验证登录请求，请重新登录。", error.localizedDescription)
                case .noAuthorizationCode: authError = interfaceText("没有收到授权码，请重新登录。", error.localizedDescription)
                case .authSessionFailed, .tokenExchangeFailed:
                    authError = interfaceText("无法完成 ChatGPT 登录，请重试。", "Couldn’t sign in to ChatGPT. Try again.")
                }
            } catch {
                authError = error.localizedDescription
            }
            isAuthenticating = false
        }
    }
}
