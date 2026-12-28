import SwiftUI

/// On-device standby and microphone timings, with explicit copy and clear actions.
struct RecordingDiagnosticsView: View {
    @ObservedObject var log: PiPRecordingLog

    @State private var snapshot: PiPRecordingLog.Snapshot?
    @State private var revision = 0

    var body: some View {
        List {
            Section {
                Button("拷贝全部记录") { UIPasteboard.general.string = snapshot?.text }
                    .disabled(snapshot == nil)
                Button("清空记录", role: .destructive) { log.clear() }
            } footer: {
                Text("只存在这台手机上，不记文字和声音内容。")
            }
            Section("最近 100 条") {
                if let snapshot {
                    ForEach(snapshot.recent.indices, id: \.self) { index in
                        Text(snapshot.recent[index]).font(.caption.monospacedDigit())
                    }
                } else { ProgressView() }
            }
        }
        .onReceive(log.objectWillChange) { revision += 1; snapshot = nil }
        .task(id: revision) {
            let current = await log.snapshot()
            if !Task.isCancelled { snapshot = current }
        }
        .navigationTitle("录音诊断")
        .navigationBarTitleDisplayMode(.inline)
    }
}
