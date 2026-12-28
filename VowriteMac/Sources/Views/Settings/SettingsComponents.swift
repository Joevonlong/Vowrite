import VowriteKit
import SwiftUI

// MARK: - Appearance Mode

enum AppearanceMode: String, CaseIterable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var icon: String {
        switch self {
        case .system: return "laptopcomputer"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }
}

// MARK: - Settings Section

struct SettingsPageHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: VW.Spacing.md) {
            Text(title)
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(VW.Colors.Text.primary)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.system(size: 14))
                .foregroundStyle(VW.Colors.Text.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    /// Presentation only: settings continue to own their existing state and actions.
    func settingsPageStyle() -> some View {
        modifier(SettingsPagePresentation())
    }
}

private struct SettingsPagePresentation: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .background(VW.Colors.Surface.canvas)
            .foregroundStyle(VW.Colors.Text.primary)
            .tint(VW.Colors.Action.primary)
            .font(.system(size: 14))
            .controlSize(.large)
            .transaction { transaction in
                if reduceMotion {
                    transaction.animation = nil
                    transaction.disablesAnimations = true
                }
            }
    }
}

struct SettingsSection<Content: View>: View {
    let icon: String
    let title: String
    var rows = false
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: VW.Spacing.md) {
            if !title.isEmpty {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(VW.Colors.Text.primary)
                    .accessibilityAddTraits(.isHeader)
            }

            VStack(alignment: .leading, spacing: rows ? 0 : VW.Spacing.xxl) {
                content
            }
            .settingsDividers()
            .padding(.horizontal, rows ? 14 : VW.Spacing.xxl)
            .padding(.vertical, rows ? 0 : VW.Spacing.xxl)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(VW.Colors.Surface.panel)
            .cornerRadius(VW.Radius.panel)
            .overlay(
                RoundedRectangle(cornerRadius: VW.Radius.panel)
                    .stroke(VW.Colors.Border.standard, lineWidth: 1)
            )
        }
    }
}

// MARK: - Settings Row

/// Layout mode for settings rows.
/// - `.horizontal`: label left, control right (default for toggles, short pickers)
/// - `.vertical`: label top, control below full-width (for long content like model selectors, presets)
enum SettingsRowLayout {
    case horizontal
    case vertical
}

struct SettingsRow<Trailing: View>: View {
    let title: String
    let description: String
    var layout: SettingsRowLayout = .horizontal
    @ViewBuilder let trailing: Trailing

    var body: some View {
        Group {
            switch layout {
            case .horizontal:
                HStack(alignment: .center, spacing: VW.Spacing.xxl) {
                    labelView
                        .frame(maxWidth: .infinity, alignment: .leading)
                    trailing
                        .frame(maxWidth: 360, alignment: .trailing)
                }
            case .vertical:
                VStack(alignment: .leading, spacing: VW.Spacing.lg) {
                    labelView
                    trailing
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .settingsLine()
    }

    private var labelView: some View {
        VStack(alignment: .leading, spacing: VW.Spacing.xs) {
            Text(title).font(.system(size: 14))
            if !description.isEmpty {
                Text(description)
                    .font(.system(size: 13))
                    .foregroundStyle(VW.Colors.Text.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SettingsPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VW.Spacing.section) {
                Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                content
            }
            .padding(VW.Spacing.pageLarge)
            .frame(maxWidth: 800, alignment: .leading)
        }.settingsPageStyle()
    }
}

struct SettingsPrimaryButton: ButtonStyle {
    var secondary = false
    var outlineWhenDisabled = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let outlined = outlineWhenDisabled && !enabled
        let disabledText = scheme == .light ? Color(red: 55/255, green: 70/255, blue: 87/255) : VW.Colors.Text.secondary
        let shape = RoundedRectangle(cornerRadius: VW.Radius.control)
        configuration.label.fontWeight(.medium)
            .padding(.horizontal, VW.Spacing.xl).padding(.vertical, VW.Spacing.md)
            .foregroundStyle(outlined ? disabledText : (secondary ? VW.Colors.Text.primary : VW.Colors.Ink.onFill))
            .background(secondary || outlined ? VW.Colors.Surface.secondary : VW.Colors.Ink.fill, in: shape)
            .overlay { if outlined { shape.strokeBorder(VW.Colors.Border.standard) } }
            .opacity(enabled || outlined ? (configuration.isPressed ? 0.75 : 1) : 0.8)
    }
}

extension View {
    func settingsSwitch() -> some View {
        toggleStyle(.switch).tint(Color(red: 29/255, green: 122/255, blue: 62/255))
    }

    func settingsLine() -> some View {
        controlSize(.regular)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            .anchorPreference(key: RowBounds.self, value: .bounds) { [$0] }
    }

    func settingsDividers() -> some View {
        overlayPreferenceValue(RowBounds.self) { rows in
            GeometryReader { proxy in
                ForEach(0..<max(0, rows.count - 1), id: \.self) { i in
                    Divider().offset(y: proxy[rows[i]].maxY)
                }
            }.allowsHitTesting(false)
        }
    }
}

private struct RowBounds: PreferenceKey {
    static var defaultValue: [Anchor<CGRect>] { [] }
    static func reduce(value: inout [Anchor<CGRect>], nextValue: () -> [Anchor<CGRect>]) {
        value += nextValue()
    }
}
