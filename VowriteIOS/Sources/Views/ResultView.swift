import SwiftUI
import VowriteKit
var historyLocale: Locale { Locale(identifier: interfaceText("zh_CN", "en_US")) }
func historyMetadata(_ date: Date, _ duration: TimeInterval, _ translation: Bool, full: Bool) -> String {
    let time = date.formatted(Date.FormatStyle(date: full ? .abbreviated : .omitted, time: .shortened, locale: historyLocale))
    let seconds = Int(duration)
    let length = seconds < 60 ? interfaceText("\(seconds) 秒", "\(seconds)s") :
        interfaceText("\(seconds / 60) 分 \(seconds % 60) 秒", "\(seconds / 60)m \(seconds % 60)s")
    return time + interfaceText("，", ", ") + length + (translation ? interfaceText("，翻译", ", translation") : "")
}
extension View {
    func historyConfirmation(pending: Binding<Set<UUID>>, multiple: Bool, action: @escaping (Set<UUID>) -> Void) -> some View {
        let title = multiple ? interfaceText("删除选中的记录？", "Delete the selected entries?") : interfaceText("删除这条记录？", "Delete this entry?")
        return alert(title, isPresented: Binding(get: { !pending.wrappedValue.isEmpty }, set: { if !$0 { pending.wrappedValue = [] } }),
                     presenting: pending.wrappedValue) { ids in
            Button(interfaceText("删除记录", multiple ? "Delete entries" : "Delete entry"), role: .destructive) { action(ids) }
            Button(interfaceText("取消", "Cancel"), role: .cancel) {}
        } message: { _ in
            Text(interfaceText("删除后无法恢复。首页的统计不变。", "This can’t be undone. Your statistics stay the same."))
        }
    }
}
struct ResultView: View {
    let rawTranscript: String
    let polishedText: String
    let duration: TimeInterval
    let createdAt: Date
    var translation = false
    var recordID: UUID?
    var onDelete: (() -> Void)?
    @State private var copiedRaw: Bool?
    @State private var pending = Set<UUID>()
    @Environment(\.dynamicTypeSize) private var size
    private var layout: AnyLayout {
        size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: VW.Spacing.md)) :
            AnyLayout(HStackLayout(spacing: VW.Spacing.xl))
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VW.Spacing.xxl) {
                Text(historyMetadata(createdAt, duration, translation, full: true)).foregroundStyle(VW.Colors.Text.secondary)
                card(polishedText).font(.title3)
                layout {
                    Button { copy(false) } label: {
                        Label(copiedRaw == false ? interfaceText("已复制", "Copied") : interfaceText("复制", "Copy"),
                              systemImage: copiedRaw == false ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity, minHeight: 44).foregroundStyle(VW.Colors.Ink.onFill)
                    }.buttonStyle(.borderedProminent).tint(VW.Colors.Ink.fill)
                    ShareLink(item: polishedText) {
                        Label(interfaceText("分享", "Share"), systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.bordered)
                }
                layout {
                    Text(interfaceText("说的原话", "What you said")).font(.headline)
                    Spacer()
                    Button(copiedRaw == true ? interfaceText("已复制", "Copied") : interfaceText("复制原话", "Copy original")) {
                        copy(true)
                    }.frame(minHeight: 44)
                }
                card(rawTranscript).foregroundStyle(VW.Colors.Text.secondary)
                if let recordID, let onDelete {
                    Button(role: .destructive) { pending = [recordID] } label: {
                        Text(interfaceText("删除这条", "Delete this entry")).frame(maxWidth: .infinity, minHeight: 44)
                    }.background(VW.Colors.Surface.panel, in: RoundedRectangle(cornerRadius: VW.Radius.panel))
                    .historyConfirmation(pending: $pending, multiple: false) { _ in onDelete() }
                }
            }.padding(VW.Spacing.xxl)
        }
        .background(VW.Colors.Surface.canvas)
        .navigationTitle(interfaceText("记录", "Entry")).navigationBarTitleDisplayMode(.inline)
        .task(id: copiedRaw) {
            if copiedRaw != nil { try? await Task.sleep(for: .seconds(2)); if !Task.isCancelled { copiedRaw = nil } }
        }
    }
    private func copy(_ raw: Bool) {
        UIPasteboard.general.string = raw ? rawTranscript : polishedText
        copiedRaw = raw
    }
    private func card(_ text: String) -> some View {
        Text(text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            .padding(VW.Spacing.xxl).background(VW.Colors.Surface.panel, in: RoundedRectangle(cornerRadius: VW.Radius.panel))
    }
}
