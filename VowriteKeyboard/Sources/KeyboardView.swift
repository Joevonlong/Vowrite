import SwiftUI
import UIKit
import VowriteKit

// MARK: - Theme

/// The letter keyboard. The voice panel uses the shared `VW.Colors` instead.
enum KeyboardTheme {
    // F-076: backdrop stays CLEAR so the iOS system keyboard backdrop shows
    // through — this gives ONE uniform tone edge-to-edge (matching Typeless).
    // A custom opaque override produced a two-tone seam vs. the system dock
    // band and was reverted. The system dictation mic is suppressed purely by
    // the Info.plist declaration (PrimaryLanguage=mul, IsASCIICapable), the
    // same approach Typeless uses — NOT by painting over the dock. Do not
    // re-introduce a custom opaque background here.
    static let background = Color.clear
    static let titleColor = Color(UIColor.label)
    static let subtitleColor = Color(UIColor.secondaryLabel)

    // Typeless-parity palette. Regular keys ride the system gray ramp so they
    // adapt automatically (light: pale gray, dark: charcoal). The primary
    // action surface (return key) intentionally INVERTS against
    // the backdrop — `label` over `systemBackground` — so it reads as a solid
    // white block on dark and a solid black block on light. Never hardcode a
    // fixed white/black here: the keyboard tracks the system appearance and a
    // fixed color goes invisible in one of the two modes.
    static let keyFill = Color(UIColor.systemGray5)        // letter/space keys
    static let specialKeyFill = Color(UIColor.systemGray4) // 123 / shift / delete
    static let accentFill = Color(UIColor.label)           // return
    static let accentText = Color(UIColor.systemBackground)
    static let keyCornerRadius: CGFloat = 8

    static let chipActiveTop = VW.Colors.Action.soft
    static let chipActiveText = VW.Colors.Action.primary
}

// MARK: - Text

/// The keyboard has no string catalog. `Locale.current` follows the bundle's languages, so ask for the user's.
enum KeyboardText {
    private static let preferred = Locale.preferredLanguages.first ?? "en"
    private static let locale = Locale(identifier: preferred)
    static let isChinese = preferred.hasPrefix("zh")

    /// In the user's language, not in the language it names.
    static func name(of language: SupportedLanguage) -> String {
        locale.localizedString(forIdentifier: language.rawValue) ?? language.displayName
    }
}

func tr(_ chinese: String, _ english: String) -> String { KeyboardText.isChinese ? chinese : english }

// MARK: - Root View

struct KeyboardView: View {
    @ObservedObject var state: KeyboardState
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var choosesLanguage = false
    @State private var pencil = PencilPanel()

    var body: some View {
        GeometryReader { geometry in
            let columns = state.inputMode == .voice ? KeyboardColumns.widths(for: geometry.size.width) : nil
            // On one column the list takes the whole keyboard. The backdrop is clear, so hide what is below.
            let covered = (choosesLanguage || pencil.presented) && columns == nil
            HStack(spacing: 16) {
                if let columns {
                    Group {
                        if choosesLanguage {
                            LanguagePanel(state: state, isPresented: $choosesLanguage)
                        } else {
                            ModePanel(state: state, wide: true)
                        }
                    }
                    .frame(width: columns.side)
                }
                ZStack {
                    Group {
                        if state.inputMode == .voice {
                            VoicePanel(state: state, choosesLanguage: $choosesLanguage, height: geometry.size.height)
                        } else {
                            VStack(spacing: 0) {
                                TopBar(state: state, choosesLanguage: $choosesLanguage).frame(height: 48)
                                KeyboardInputView(state: state)
                            }
                        }
                    }
                    .opacity(covered ? 0 : 1)
                    .allowsHitTesting(!covered || pencil.dragging)
                    .accessibilityHidden(covered)
                    if covered {
                        if choosesLanguage { LanguagePanel(state: state, isPresented: $choosesLanguage) }
                        else { ModePanel(state: state, wide: false) }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .environment(pencil)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge) // The keyboard cannot grow with the text.
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: state.inputMode)
        .background(KeyboardTheme.background.ignoresSafeArea())
        .onAppear {
            state.openURLAction = openURL
            choosesLanguage = false
            pencil.close()
        }
        .onChange(of: choosesLanguage) { if choosesLanguage { pencil.close() } }
        .onChange(of: state.inputMode) { pencil.close() }
        .onChange(of: state.stage) { _, stage in
            if stage != .ready { choosesLanguage = false; pencil.close() }
        }
        .transaction { transaction in
            if reduceMotion { transaction.animation = nil; transaction.disablesAnimations = true }
        }
    }
}
