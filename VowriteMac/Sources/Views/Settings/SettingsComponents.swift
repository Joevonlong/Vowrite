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
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: VW.Spacing.md) {
            HStack(spacing: VW.Spacing.md) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(VW.Colors.Text.primary)
                    .accessibilityAddTraits(.isHeader)
            }

            VStack(alignment: .leading, spacing: VW.Spacing.xxl) {
                content
            }
            .padding(VW.Spacing.xxl)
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
        .frame(minHeight: 44)
        .padding(.vertical, VW.Spacing.xs)
    }

    private var labelView: some View {
        VStack(alignment: .leading, spacing: VW.Spacing.xs) {
            Text(title).font(.system(size: 14, weight: .semibold))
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
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.fontWeight(.medium)
            .padding(.horizontal, VW.Spacing.xl).padding(.vertical, VW.Spacing.md)
            .foregroundStyle(secondary ? VW.Colors.Text.primary : VW.Colors.Ink.onFill)
            .background(secondary ? VW.Colors.Surface.secondary : VW.Colors.Ink.fill, in: RoundedRectangle(cornerRadius: VW.Radius.control))
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.5)
    }
}
