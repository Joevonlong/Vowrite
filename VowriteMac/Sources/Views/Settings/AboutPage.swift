import VowriteKit
import SwiftUI

typealias AboutPageView = GeneralPageView

struct AboutSections: View {
    @ObservedObject private var updater = MacUpdateManager.shared
    @State private var copied = false
    private let repo = "https://github.com/Joevonlong/Vowrite"
    private var info: String { "macOS \(ProcessInfo.processInfo.operatingSystemVersionString) · \(architecture) · Vowrite \(AppVersion.current)" }
    private var architecture: String {
        #if arch(arm64)
        "Apple Silicon (arm64)"
        #else
        "Intel (x86_64)"
        #endif
    }

    var body: some View {
        SettingsSection(icon: "arrow.triangle.2.circlepath", title: interfaceText("更新", "Updates")) {
            LabeledContent(interfaceText("版本 ", "Version ") + AppVersion.current) {
                Button(interfaceText("检查更新", "Check for updates")) { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
            }
            Toggle(interfaceText("自动检查更新", "Check automatically"),
                   isOn: Binding(get: { updater.automaticallyChecksForUpdates }, set: { updater.setAutomaticChecks($0) }))
                .toggleStyle(.switch)
            link(interfaceText("更新记录", "What’s new"), "", repo + "/blob/main/CHANGELOG.md")
        }
        SettingsSection(icon: "info.circle", title: interfaceText("关于", "About")) {
            link(interfaceText("网站", "Website"), "vowrite.com", "https://vowrite.com")
            link(interfaceText("源代码和问题反馈", "Source code and issues"), "GitHub", repo)
            link(interfaceText("许可", "License"), "MIT", repo + "/blob/main/LICENSE")
            link(interfaceText("用到的开源项目", "Open-source credits"), "Sparkle", "https://sparkle-project.org")
            SettingsRow(title: interfaceText("系统信息", "System information"), description: info) {
                Button(copied ? interfaceText("已复制", "Copied") : interfaceText("复制", "Copy")) {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(info, forType: .string)
                }
            }
        }
    }

    private func link(_ title: String, _ detail: String, _ url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack { Text(title); Spacer(); Text(detail); Image(systemName: "arrow.up.right") }
        }
    }
}
