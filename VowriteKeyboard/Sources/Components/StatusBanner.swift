import SwiftUI
import VowriteKit

/// One sentence and what the user can do about it. Stays until they choose.
struct KeyboardMessage: View {
    enum Action {
        case run(() -> Void)
        /// A path in the containing app. `Link` opens it on every supported iOS version.
        case open(String)
    }

    let icon: String
    var bad = false
    let primary: (String, Action)
    var secondary: (String, () -> Void)?
    var discard: (() -> Void)?
    var discardLabel = ("其余不要了", "Discard the rest")
    let text: String

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.body.weight(.medium))
                    .foregroundStyle(bad ? VW.Colors.Status.error : VW.Colors.Text.primary)
                    .accessibilityHidden(true)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(VW.Colors.Text.primary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: 330)
            HStack(spacing: 10) {
                switch primary.1 {
                case .run(let action):
                    Button(action: action) { primaryLabel }
                case .open(let path):
                    Link(destination: URL(string: "vowrite://\(path)")!) { primaryLabel }
                }
                if let secondary {
                    Button(action: secondary.1) { Text(secondary.0).font(.subheadline.weight(.medium)).keyCap() }
                }
                if let discard {
                    Button(action: discard) { Image(systemName: "xmark").frame(width: 44, height: 44)
                        .background(Color(uiColor: .keyboardHitArea)).contentShape(Rectangle()) }
                        .accessibilityLabel(tr(discardLabel.0, discardLabel.1))
                }
            }
            .buttonStyle(KeyStyle())
        }
        .padding(.horizontal, 12)
    }

    private var primaryLabel: some View {
        Text(primary.0)
            .font(.callout.weight(.semibold))
            .foregroundStyle(VW.Colors.Ink.onFill)
            .padding(.horizontal, 20)
            .frame(height: 48)
            .background(VW.Colors.Ink.fill, in: Capsule())
    }
}
