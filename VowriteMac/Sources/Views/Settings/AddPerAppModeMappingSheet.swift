import VowriteKit
import SwiftUI
import AppKit

// MARK: - Add Per-App Mode Mapping Sheet (F-081)
//
// Two ways to pick a target app: choose from currently-running regular apps
// (NSWorkspace.runningApplications filtered to .activationPolicy == .regular,
// same filter Dock-visible apps use — background/agent processes are noise
// here), or type a bundle id manually for an app that isn't running right
// now. Either way, a Mode must be chosen before "Add" is enabled.

struct AddPerAppModeMappingSheet: View {
    @ObservedObject var perAppModeManager: PerAppModeManager
    @ObservedObject var modeManager: ModeManager

    @Environment(\.dismiss) private var dismiss

    private enum Source: String, CaseIterable, Identifiable {
        case runningApps = "Running Apps"
        case manual = "Manual Entry"
        var id: String { rawValue }
    }

    @State private var source: Source = .runningApps
    @State private var selectedBundleID: String?
    @State private var manualBundleID: String = ""
    @State private var selectedModeId: UUID

    init(perAppModeManager: PerAppModeManager, modeManager: ModeManager) {
        self.perAppModeManager = perAppModeManager
        self.modeManager = modeManager
        _selectedModeId = State(initialValue: modeManager.currentMode.id)
    }

    private var runningApps: [NSRunningApplication] {
        let myBundleID = Bundle.main.bundleIdentifier
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != myBundleID }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    private var resolvedBundleID: String? {
        switch source {
        case .runningApps:
            return selectedBundleID
        case .manual:
            let trimmed = manualBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
    }

    private var canAdd: Bool { resolvedBundleID != nil }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: VW.Spacing.xxl) {
                Picker(interfaceText("选择方式", "Selection method"), selection: $source) {
                    ForEach(Source.allCases) { s in
                        Text(s == .manual ? interfaceText("手填标识", "Manual entry") : interfaceText("正在运行", "Running apps")).tag(s)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, VW.Spacing.section)
                .padding(.top, VW.Spacing.section)

                Group {
                    switch source {
                    case .runningApps:
                        runningAppsList
                    case .manual:
                        manualEntryForm
                    }
                }
                .padding(.horizontal, VW.Spacing.section)

                Divider()
                    .padding(.horizontal, VW.Spacing.section)

                HStack {
                    Text(interfaceText("场景", "Scene"))
                        .font(.body.weight(.semibold))
                    Spacer()
                    Picker(interfaceText("场景", "Scene"), selection: $selectedModeId) {
                        ForEach(modeManager.modes) { mode in
                            Text(mode.macTitle).tag(mode.id)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 180)
                }
                .padding(.horizontal, VW.Spacing.section)
                .padding(.bottom, VW.Spacing.section)
            }
            .settingsPageStyle()
            .interactiveDismissDisabled(!manualBundleID.isEmpty || selectedBundleID != nil)
            .navigationTitle(interfaceText("加一个 App", "Add App Mapping"))
            .frame(minWidth: 460, idealWidth: 480, minHeight: 420, idealHeight: 460)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(interfaceText("取消", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(interfaceText("添加", "Add")) {
                        guard let bundleID = resolvedBundleID else { return }
                        perAppModeManager.setMapping(bundleID: bundleID, modeId: selectedModeId)
                        dismiss()
                    }
                    .disabled(!canAdd)
                }
            }
        }
    }

    private var runningAppsList: some View {
        Group {
            if runningApps.isEmpty {
                Text(interfaceText("没找到正在运行的 App。", "No running apps found."))
                    .font(.caption)
                    .foregroundColor(VW.Colors.Text.secondary)
            } else {
                ScrollView {
                    VStack(spacing: VW.Spacing.xs) {
                        ForEach(runningApps, id: \.bundleIdentifier) { app in
                            appRow(app)
                        }
                    }
                }
                .frame(maxHeight: 220)
            }
        }
    }

    private func appRow(_ app: NSRunningApplication) -> some View {
        let bundleID = app.bundleIdentifier ?? ""
        let isSelected = selectedBundleID == bundleID
        return Button {
            selectedBundleID = bundleID
        } label: {
            HStack(spacing: VW.Spacing.lg) {
                if let icon = app.icon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 32, height: 32)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.localizedName ?? bundleID)
                        .font(.callout)
                        .foregroundColor(VW.Colors.Text.primary)
                    Text(bundleID)
                        .font(.caption2)
                        .foregroundColor(VW.Colors.Text.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(VW.Colors.Action.primary)
                }
            }
            .padding(VW.Spacing.xl)
            .background(isSelected ? VW.Colors.Action.soft : VW.Colors.Surface.panel)
            .cornerRadius(VW.Radius.control)
        }
        .buttonStyle(.plain)
    }

    private var manualEntryForm: some View {
        VStack(alignment: .leading, spacing: VW.Spacing.md) {
            Text(interfaceText("App 标识", "Bundle Identifier"))
                .font(.body.weight(.semibold))
            TextField(interfaceText("例如 com.tinyspeck.slackmacgap", "e.g. com.tinyspeck.slackmacgap"), text: $manualBundleID)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
            Text(interfaceText("可在终端用 osascript 查询 App 标识。", "Look up the bundle identifier using osascript in Terminal."))
                .font(.caption)
                .foregroundColor(VW.Colors.Text.secondary)
        }
    }
}
