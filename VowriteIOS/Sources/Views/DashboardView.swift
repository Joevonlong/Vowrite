import SwiftUI
import VowriteKit

private struct VWIOSForm: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(VW.Colors.Surface.canvas)
            .tint(VW.Colors.Action.primary)
            .accentColor(VW.Colors.Action.primary)
            .transaction { transaction in
                if reduceMotion { transaction.animation = nil; transaction.disablesAnimations = true }
            }
    }
}

extension View {
    func vwIOSForm() -> some View { modifier(VWIOSForm()) }
}

/// On an unfolded display the illustration or interactive card sits beside
/// the instructions, leaving the actions at the bottom of the first column.
private struct SetupDetail: LayoutValueKey { static let defaultValue = false }

extension View {
    func setupDetail() -> some View { layoutValue(key: SetupDetail.self, value: true) }
}

struct SetupColumns: Layout {
    let minimumHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        let heights = [false, true].map { detail in
            subviews.filter { $0[SetupDetail.self] == detail }.reduce(CGFloat.zero) {
                $0 + $1.sizeThatFits(column(width)).height + 14
            }
        }
        return CGSize(width: width, height: max(minimumHeight, heights.max() ?? 0))
    }

    private func column(_ width: CGFloat) -> ProposedViewSize {
        ProposedViewSize(width: max(0, width / 2 - 24), height: nil)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let size = column(bounds.width)
        for detail in [false, true] {
            let items = subviews.filter { $0[SetupDetail.self] == detail }
            let heights = items.map { $0.sizeThatFits(size).height }
            let space = bounds.height - heights.reduce(0, +) - CGFloat(max(0, items.count - 1)) * 14
            let gaps = heights.filter { $0 == 0 }.count
            var y = bounds.minY
            for (item, height) in zip(items, heights) {
                let x = detail ? bounds.midX + 24 : bounds.minX
                let h = height == 0 ? max(0, space) / CGFloat(max(1, gaps)) : height
                item.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: size.width, height: h))
                y += h + 14
            }
        }
    }
}

func setupLayout<Content: View>(wide: Bool, height: CGFloat, @ViewBuilder content: () -> Content) -> some View {
    let layout = wide ? AnyLayout(SetupColumns(minimumHeight: height)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
    return layout { content() }
}
