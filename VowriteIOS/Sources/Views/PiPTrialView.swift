import SwiftUI

/// On-device standby and microphone timings, with explicit copy and clear actions.
struct RecordingDiagnosticsView: View {
    @ObservedObject var log: PiPRecordingLog

    var body: some View {
        List {
            Section {
                Button("拷贝全部记录") { UIPasteboard.general.string = log.text }
                Button("清空记录", role: .destructive) { log.clear() }
            } footer: {
                Text("只存在这台手机上，不记文字和声音内容。")
            }
            Section("最近 100 条") {
                ForEach(Array(log.records.suffix(100).reversed().enumerated()), id: \.offset) { _, record in
                    Text(record.line()).font(.caption.monospacedDigit())
                }
            }
        }
        .navigationTitle("录音诊断")
        .navigationBarTitleDisplayMode(.inline)
    }
}
