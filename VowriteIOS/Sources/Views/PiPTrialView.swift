import SwiftUI
import VowriteKit

struct RecordingDiagnosticsView: View {
    @ObservedObject var log: PiPRecordingLog
    @State private var snapshot: PiPRecordingLog.Snapshot?
    @State private var rows: [Row] = []
    @State private var revision = 0
    @State private var copied = false
    @State private var clear = false

    private struct Row: Identifiable {
        let line: String
        let occurrence: Int
        var id: String { "\(occurrence):\(line)" }
    }

    var body: some View {
        List {
            Section {
                Button {
                    UIPasteboard.general.string = snapshot?.text
                    copied = true
                } label: {
                    Label(copied ? interfaceText("已复制", "Copied") : interfaceText("复制全部日志", "Copy all logs"), systemImage: "doc.on.doc")
                }.disabled(rows.isEmpty)
                Button(role: .destructive) { clear = true } label: {
                    Label(interfaceText("清空日志", "Clear logs"), systemImage: "trash").foregroundStyle(VW.Colors.Status.error)
                }.disabled(rows.isEmpty)
                .confirmationDialog(interfaceText("清空诊断日志？", "Clear the diagnostic logs?"), isPresented: $clear, titleVisibility: .visible) {
                    Button(interfaceText("清空日志", "Clear logs"), role: .destructive) { log.clear() }
                } message: { Text(interfaceText("不影响历史和统计。", "History and statistics are not affected.")) }
            } footer: {
                Text(interfaceText("报告问题时用。只存在这台手机上，不记文字和声音。", "For reporting problems. Kept on this phone only, without any text or audio."))
            }.listRowBackground(VW.Colors.Surface.panel)
            Section(interfaceText("最近 100 条", "Last 100")) {
                if snapshot == nil { ProgressView() }
                else if rows.isEmpty { Text(interfaceText("还没有日志", "No logs yet")) }
                ForEach(rows) { row in Text(row.line).font(.caption.monospacedDigit()).fixedSize(horizontal: false, vertical: true) }
            }.listRowBackground(VW.Colors.Surface.panel)
        }
        .onReceive(log.objectWillChange) { revision += 1 }
        .task(id: revision) {
            let raw = await log.snapshot()
            let current = await Task.detached(priority: .userInitiated) { localizedSnapshot(raw) }.value
            guard !Task.isCancelled else { return }
            var counts: [String: Int] = [:]
            rows = current.recent.reversed().map { line in
                counts[line, default: 0] += 1
                return Row(line: line, occurrence: counts[line]!)
            }.reversed()
            snapshot = current
            copied = false
        }
    }
}

// The journal's Chinese event names are persisted values shared with earlier versions.
private func localizedSnapshot(_ raw: PiPRecordingLog.Snapshot) -> PiPRecordingLog.Snapshot {
    guard interfaceText("中", "en") == "en" else { return raw }
    let names: [String: String] = [
        "待机开始":"Standby started", "待机结束":"Standby ended", "被系统结束或划掉":"Terminated", "掉线":"Disconnected",
        "待机启动失败":"Standby failed", "画中画开始":"Picture in Picture started", "画中画停止":"Picture in Picture stopped",
        "被打断":"Interrupted", "画中画启动失败":"Picture in Picture failed", "开麦请求至收到首个非零音频包":"Mic request to first sound",
        "关麦":"Mic off", "失败":"Failed", "旧版首声估算":"Legacy first sound estimate", "键盘出现":"Keyboard appeared",
        "键盘收起":"Keyboard hidden", "键盘轮询延迟":"Keyboard polling delay", "键盘中断":"Keyboard interrupted",
        "就绪":"Ready", "准备中":"Preparing", "录音中":"Recording", "处理中":"Processing",
        "按下话筒":"Mic down", "按下完成":"Finish down", "按下取消":"Cancel down", "按下其他":"Other down",
        "抬手话筒":"Mic up", "抬手完成":"Finish up", "抬手取消":"Cancel up", "抬手其他":"Other up",
        "忽略，连续操作":"Repeated action ignored", "忽略，短划":"Short swipe ignored", "上滑未检测到说话，继续听":"No speech on swipe, listening",
        "忽略，上次麦克风尚未关闭":"Waiting for mic to close", "完成时尚无首声，取消":"Cancelled before first sound",
        "点按翻译":"Translate tapped", "忽略，键盘仍在开麦":"Keyboard mic opening", "长按开始":"Hold started",
        "滑入上区":"Entered top", "滑入下区":"Entered bottom", "滑回中区":"Returned to centre", "松手听写":"Release to dictate",
        "松手翻译":"Release to translate", "松手继续听":"Release to listen", "松手忽略，已失效":"Stale release ignored",
        "松手完成":"Release to finish", "松手取消":"Release to cancel", "系统取消手势":"Gesture cancelled by system",
        "忽略，处理中":"Busy", "已请求停止":"Stop requested", "无录音请求":"No request", "未录音":"Not recording",
        "键盘发停止":"Keyboard sent stop", "键盘发取消":"Keyboard sent cancel", "键盘开麦":"Keyboard mic on", "键盘停止":"Keyboard stopped",
        "等待首声超时":"First sound timeout", "转键盘录音":"Keyboard fallback", "开麦失败":"Mic failed", "键盘发开始":"Keyboard sent start",
        "收到开始":"Start received", "收到停止":"Stop received", "收到取消":"Cancel received", "待机到期关闭":"Standby expired",
        "用户停止":"User stopped", "取消":"Cancelled", "键盘失联":"Keyboard disconnected", "两秒无声音包":"No audio for two seconds",
        "时长上限":"Duration limit", "语音识别":"Speech recognition", "润色或翻译":"Polish or translate", "成功":"Success",
        "退回原文":"Used original", "无可用结果":"Empty result", "凭据错误":"Invalid credentials", "配置缺失":"Missing configuration",
        "服务错误":"Service error", "限流或额度":"Rate or quota limit", "待确认插入":"Waiting for confirmation",
        "已请求插入":"Insertion requested", "重试":"Retry", "键盘":"Keyboard", "展开状态未知":"Unknown fold state",
        "展开":"Unfolded", "部分展开":"Partially unfolded", "折叠":"Folded"
    ]
    func line(_ value: String) -> String {
        value.components(separatedBy: " | ").map { part in
            if let name = names[part] { return name }
            return part.replacingOccurrences(of: " 毫秒", with: " ms").replacingOccurrences(of: "电量 ", with: "Battery ")
                .replacingOccurrences(of: "线路 ", with: "Route ").replacingOccurrences(of: "待机 ", with: "Standby ")
                .replacingOccurrences(of: "识别/润色 ", with: "Speech/polish ").replacingOccurrences(of: "系统 ", with: "System ")
                .replacingOccurrences(of: "语音 ", with: "Speech ")
        }.joined(separator: " | ")
    }
    return .init(recent: raw.recent.map(line), text: raw.text.components(separatedBy: "\n").map(line).joined(separator: "\n"))
}
