import SwiftUI
import VowriteKit
import AVFoundation

extension BGServiceDuration {
    var settingsLabel: String {
        switch self {
        case .fiveMinutes: interfaceText("5 分钟", "5 minutes")
        case .tenMinutes: interfaceText("10 分钟", "10 minutes")
        case .oneHour: interfaceText("1 小时", "1 hour")
        case .oneDay: interfaceText("24 小时", "24 hours")
        case .always: interfaceText("一直开着", "Always on")
        }
    }
}

struct VoiceServiceView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.scenePhase) private var phase
    @State private var duration = BGServiceDuration.persisted(in: VowriteStorage.defaults)
    @State private var allowed = KeyboardAccess().allowed
    @State private var slow = false
    @State private var revision = 0

    var body: some View {
        Form {
            if !allowed {
                WarningBanner(interfaceText("没有麦克风权限，不能录音", "No microphone access, so recording is off"),
                              button: interfaceText("去处理", "Fix access")) {
                    KeyboardAccess.request {
                        allowed = KeyboardAccess().allowed
                        if allowed && app.bgServiceError != nil { retry() }
                    }
                }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            } else if app.bgServiceError != nil {
                WarningBanner(interfaceText("系统现在不让用麦克风，比如正在通话。通话结束后回到 Vowrite，会自动再试。",
                                            "The system isn’t giving Vowrite the microphone, for example during a call. It will try again when you come back after the call."),
                              button: interfaceText("重试", "Retry"), action: retry)
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            } else if slow && app.bgServiceActive {
                Text(interfaceText("开始录音会慢一点。可能是别的画中画视频占着，关掉它再试试。",
                                   "Recording may start more slowly. Close any other Picture in Picture video and try again."))
                    .foregroundStyle(VW.Colors.Status.warning)
            }
            if app.bgServiceError != nil {
                Button(interfaceText("不用了，关掉", "Turn off instead")) { toggle(false) }
                    .listRowBackground(VW.Colors.Surface.panel)
            }
            Section {
                Toggle(interfaceText("语音服务", "Voice service"), isOn: Binding(get: { app.bgServiceActive }, set: toggle))
                if app.bgServiceRecording { Label(interfaceText("正在录音", "Recording"), systemImage: "mic.fill") }
            } footer: {
                Text(interfaceText("开着时一点就录，也不打断正在放的声音。没在说话时，麦克风是关的。",
                                   "When on, recording starts at once and other audio keeps playing. The microphone is off unless you are speaking."))
            }.listRowBackground(VW.Colors.Surface.panel)
            Section {
                ForEach(BGServiceDuration.allCases) { choice in
                    Button { start(choice) } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(choice.settingsLabel).foregroundStyle(VW.Colors.Text.primary)
                                if choice == duration, choice != .always, app.bgServiceActive, let left = app.bgServiceRemainingTime {
                                    let end = Date().addingTimeInterval(left).formatted(date: .omitted, time: .shortened)
                                    let time = Duration.seconds(left.rounded(.up)).formatted(.time(pattern: .hourMinuteSecond))
                                    Text(interfaceText("还剩 \(time)，到 \(end)", "\(time) left, until \(end)"))
                                        .font(.footnote).monospacedDigit().foregroundStyle(VW.Colors.Text.secondary)
                                }
                            }
                            Spacer()
                            if choice == duration { Image(systemName: "checkmark") }
                        }.frame(minHeight: VW.Spacing.section)
                    }.accessibilityAddTraits(choice == duration ? .isSelected : [])
                }
            } header: { Text(interfaceText("开多久", "Keep it on for")) } footer: {
                if !app.bgServiceActive { Text(interfaceText("选一个时长会同时打开。", "Choosing a time also turns it on.")) }
            }.listRowBackground(VW.Colors.Surface.panel)
        }
        .onChange(of: phase) { _, value in
            guard value == .active else { return }
            allowed = KeyboardAccess().allowed
            if allowed && app.bgServiceError != nil { retry() }
        }
        .onReceive(app.backgroundService.session.log.objectWillChange) { revision += 1 }
        .task(id: revision) {
            let recent = await app.backgroundService.session.log.snapshot().recent
            let failures = recent.prefix { !$0.contains("画中画开始") && !$0.contains("待机开始") }.filter { $0.contains("画中画启动失败") }
            if !Task.isCancelled { slow = failures.count > 1 }
        }
    }

    private func retry() { start(BGServiceDuration.persisted(in: VowriteStorage.defaults)) }
    private func toggle(_ on: Bool) {
        if on { retry(); return }
        app.backgroundService.deactivate()
        app.backgroundService.activationError = nil
        VowriteStorage.defaults.set(false, forKey: "bgServiceEnabled")
        VowriteStorage.defaults.removeObject(forKey: "bgServiceActivatedAt")
    }

    private func start(_ choice: BGServiceDuration) {
        duration = choice
        let store = VowriteStorage.defaults
        store.set(true, forKey: "bgServiceEnabled")
        store.set(choice.rawValue, forKey: "bgServiceDuration")
        store.removeObject(forKey: "bgServiceActivatedAt")
        app.backgroundService.activate(duration: choice)
    }
}
