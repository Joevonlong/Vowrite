import VowriteKit
import SwiftUI
import AppKit

// MARK: - Per-App Modes Section (F-081)
//
// Extracted into its own View (rather than a computed property on
// PersonalizationPageView, like the Scenes/Learning sections there) to keep
// PersonalizationPageView's struct body under SwiftLint's type_body_length
// limit — same reasoning GeneralPage.swift already applies to
// TranslationLanguagesContent/PermissionsContent/etc.

struct PerAppModesSectionView: View {
    @ObservedObject private var perAppModeManager = PerAppModeManager.shared
    @ObservedObject private var modeManager = ModeManager.shared
    @State private var isAddingAppMapping = false

    private var autoSwitchDescription: String {
        interfaceText("手动选择的场景优先，直到切到另一个指定了场景的 App。", "Manual changes take priority until you switch to another mapped app.")
    }

    var body: some View {
        SettingsSection(icon: "square.stack.3d.up", title: interfaceText("按 App 换场景", "Scenes by App")) {
            VStack(alignment: .leading, spacing: VW.Spacing.xl) {
                SettingsRow(title: interfaceText("录音时按当前 App 自动换", "Auto-switch by app"), description: autoSwitchDescription) {
                    Toggle(interfaceText("按 App 换场景", "Scene by app"), isOn: Binding(
                        get: { perAppModeManager.enabled },
                        set: { perAppModeManager.enabled = $0 }
                    ))
                    .labelsHidden().toggleStyle(.switch)
                }

                if perAppModeManager.enabled {
                    Divider()
                    mappingList
                    HStack {
                        Spacer()
                        Button {
                            isAddingAppMapping = true
                        } label: {
                            Label(interfaceText("加一个 App", "Add App"), systemImage: "plus")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
        .sheet(isPresented: $isAddingAppMapping) {
            AddPerAppModeMappingSheet(
                perAppModeManager: perAppModeManager,
                modeManager: modeManager
            )
        }
    }

    // MARK: - Mapping list

    private struct MappingEntry {
        let bundleID: String
        let modeId: UUID
    }

    private var sortedMappingEntries: [MappingEntry] {
        perAppModeManager.mapping
            .map { MappingEntry(bundleID: $0.key, modeId: $0.value) }
            .sorted { displayName(for: $0.bundleID) < displayName(for: $1.bundleID) }
    }

    @ViewBuilder
    private var mappingList: some View {
        if sortedMappingEntries.isEmpty {
            Text(interfaceText("还没有为 App 指定场景。", "No apps mapped yet."))
                .font(.caption)
                .foregroundColor(VW.Colors.Text.secondary)
        } else {
            VStack(spacing: VW.Spacing.lg) {
                ForEach(sortedMappingEntries, id: \.bundleID) { entry in
                    mappingRow(entry)
                    if entry.bundleID != sortedMappingEntries.last?.bundleID {
                        Divider()
                    }
                }
            }
        }
    }

    private func mappingRow(_ entry: MappingEntry) -> some View {
        HStack(spacing: VW.Spacing.md) {
            appIconImage(for: entry.bundleID)
                .resizable()
                .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 1) {
                Text(displayName(for: entry.bundleID))
                    .font(.body)
                Text(entry.bundleID)
                    .font(.caption2)
                    .foregroundColor(VW.Colors.Text.secondary)
                    .textSelection(.enabled)
                    .lineLimit(2)
            }

            Spacer()

            mappedModePicker(for: entry)

            Button {
                withAnimation(VW.Anim.easeQuick) {
                    perAppModeManager.removeMapping(bundleID: entry.bundleID)
                }
            } label: {
                Image(systemName: "trash")
                    .foregroundColor(VW.Colors.Text.secondary)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .help(interfaceText("移除关联", "Remove mapping"))
            .accessibilityLabel(interfaceText("移除 \(displayName(for: entry.bundleID)) 的关联", "Remove mapping for \(displayName(for: entry.bundleID))"))
        }
    }

    /// F-081: A mapping whose target Mode was deleted elsewhere (Scenes)
    /// shows "Missing scene" instead of silently looking unmapped or
    /// crashing — the underlying decision (`PerAppModeDecision.lookupMapping`
    /// returning `.missingMode`) already treats it as "no override," this
    /// just makes that visible so the user can re-pick or remove it.
    @ViewBuilder
    private func mappedModePicker(for entry: MappingEntry) -> some View {
        let target = modeManager.modes.first { $0.id == entry.modeId }
        HStack(spacing: VW.Spacing.sm) {
            if target == nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(VW.Colors.Status.warning)
                    .font(.caption2)
                    .help(interfaceText("这个 App 的场景已被删除。", "The scene this app was mapped to was deleted."))
            }
            Picker(displayName(for: entry.bundleID), selection: Binding<UUID>(
                get: { entry.modeId },
                set: { perAppModeManager.setMapping(bundleID: entry.bundleID, modeId: $0) }
            )) {
                if target == nil {
                    Text(interfaceText("场景已丢失", "Missing scene")).tag(entry.modeId)
                }
                ForEach(modeManager.modes) { mode in
                    Text(mode.macTitle).tag(mode.id)
                }
            }
            .labelsHidden()
            .frame(width: 140)
        }
    }

    // MARK: - App name/icon lookup

    private func displayName(for bundleID: String) -> String {
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
           let name = running.localizedName {
            return name
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path)
                .replacingOccurrences(of: ".app", with: "")
        }
        return bundleID
    }

    private func appIconImage(for bundleID: String) -> Image {
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
           let icon = running.icon {
            return Image(nsImage: icon)
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
        }
        return Image(systemName: "app.dashed")
    }
}
