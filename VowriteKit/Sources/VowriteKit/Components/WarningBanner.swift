import SwiftUI

public struct WarningBanner: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var size
    private let message: String
    private let title: String
    private let action: () -> Void

    public init(_ message: String, button title: String, action: @escaping () -> Void) {
        self.message = message
        self.title = title
        self.action = action
    }

    // Keep multi-character words together when only a few characters fit on a line.
    private var displayMessage: String {
        guard size.isAccessibilitySize else { return message }
        var result = "", start = message.startIndex
        message.enumerateSubstrings(in: message.startIndex..., options: .byWords) { word, range, _, _ in
            guard let word, word.count > 1, word.unicodeScalars.allSatisfy({ $0.properties.isIdeographic }) else { return }
            result += message[start..<range.lowerBound]
            result += word.map(String.init).joined(separator: "\u{2060}")
            start = range.upperBound
        }
        return result + message[start...]
    }

    public var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        layout {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(VW.Colors.Status.warning).accessibilityHidden(true)
                Text(displayMessage).accessibilityLabel(message).frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: action) {
                Text(title).fontWeight(.medium).multilineTextAlignment(.center)
                    .fixedSize(horizontal: !size.isAccessibilitySize, vertical: true)
                    #if os(macOS)
                    .font(.system(size: 12)).padding(.horizontal, 10).frame(minHeight: 28)
                    .background(VW.Colors.Surface.panel, in: RoundedRectangle(cornerRadius: 8))
                    #else
                    .padding(.horizontal, VW.Spacing.md).padding(.vertical, VW.Spacing.xs)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(VW.Colors.Surface.panel, in: Capsule())
                    #endif
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title + interfaceText("，", ", ") + message)
        }
        .font(.subheadline)
        .foregroundStyle(VW.Colors.Text.primary)
        .padding(VW.Spacing.md)
        .background(scheme == .dark ? Color(red: 58/255, green: 47/255, blue: 18/255)
                                    : Color(red: 1, green: 244/255, blue: 214/255),
                    in: RoundedRectangle(cornerRadius: VW.Radius.overlay))
    }
}
