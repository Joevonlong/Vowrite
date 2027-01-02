import SwiftUI
import UIKit
import VowriteKit

/// The voice keyboard: translate above, microphone below, keys around them.
///
/// The microphone's touch layer always exists and never moves. Everything visible is drawn
/// around it, so switching screens under a resting finger cannot end the touch.
struct VoicePanel: View {
    @ObservedObject var state: KeyboardState
    @Binding var choosesLanguage: Bool
    let height: CGFloat
    @Environment(PencilPanel.self) private var pencil

    private enum Touch: Equatable {
        case mic(MicPress), finish(cancels: Bool, repeated: Bool)
        /// Its recording ended or never began. Nothing happens until the finger lifts.
        case ignored
    }

    @State private var touch: Touch?
    @State private var lastMicTap: ContinuousClock.Instant?
    @State private var holdTimer: DispatchWorkItem?
    @State private var hint: String?
    @State private var cancelFrame = CGRect.zero
    /// Resets even when the system takes the touch away.
    @GestureState private var touching = false

    private static let micTop: CGFloat = 106
    // The host's 280-point request includes space SwiftUI may not get (262 on an open Duo).
    // Keep the gesture, trace and visible slab identical through every recording stage.
    @ScaledMetric(relativeTo: .footnote) private var hintHeight: CGFloat = 16
    private var micSize: CGSize {
        if height >= 280 { return CGSize(width: 164, height: 88) }
        let available = height - VoiceKeys.bottomHeight - Self.micTop - hintHeight - 10
        return CGSize(width: 164, height: min(88, max(44, available)))
    }

    private var messageGap: CGFloat {
        let spare = height - VoiceKeys.bottomHeight - 48 - 108 - 2 - 48
        return min(10, max(4, spare))
    }

    private var messageHeight: CGFloat {
        let sideKeysTop = height - VoiceKeys.bottomHeight - messageGap - 48
        return min(108, max(48, sideKeysTop - 48 - 2))
    }

    private var hold: MicPress? {
        if case .mic(let press) = touch, press.isHolding { return press }
        return nil
    }
    private var translates: Bool { state.isInTranslateSession }
    private var language: String { KeyboardText.name(of: state.targetLanguage) }

    var body: some View {
        let message = self.message
        ZStack(alignment: .top) {
            Color.clear
            if let hold {
                HoldGuide(press: hold, language: language, preparing: state.stage == .preparing,
                          heard: state.heardSpeech, level: state.audioLevel)
                    .frame(width: 370, height: 264)
                    .frame(height: min(height, 264), alignment: .top)
                    .offset(y: 4)
                    .allowsHitTesting(false)
            } else if state.stage == .ready {
                TopBar(state: state, choosesLanguage: $choosesLanguage)
                    .frame(height: 48)
                    .overlay(alignment: .leading) {
                        // The language control occupies this space once Full Access is on.
                        if !state.hasFullAccess, let badge = VowriteBrand.badge {
                            Image(uiImage: badge)
                                .resizable().frame(width: 24, height: 24)
                                .padding(.leading, 14).padding(.top, 8)
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                if let message {
                    message.frame(height: messageHeight).padding(.top, 48)
                } else {
                    microphone
                }
                VoiceKeys(messageGap: messageGap, state: state, canRecord: message == nil, choosesLanguage: $choosesLanguage)
            } else {
                busy
            }
            touchLayer(enabled: canFinish || (!pencil.dragging && message == nil && state.stage == .ready))
        }
        .background(PanelTrace { point, width, down in
            let mic = CGRect(x: (width - micSize.width) / 2, y: Self.micTop,
                             width: micSize.width, height: micSize.height)
            if mic.contains(point) {
                if canFinish { state.trace(down ? .downFinish : .upFinish) }
                else if state.stage == .ready { state.trace(down ? .downMic : .upMic) }
                else { state.trace(down ? .busy : .upOther) }
            } else if state.stage != .ready && cancelFrame.contains(point) {
                state.trace(down ? .downCancel : .upCancel)
            } else { state.trace(down ? .downOther : .upOther) }
        })
        .coordinateSpace(name: "voice-panel")
        .onChange(of: touching) { _, touching in
            // Wait a turn, so a normal end always runs first.
            if !touching { DispatchQueue.main.async { if !self.touching { interrupted() } } }
        }
        .onChange(of: announcement, initial: true) { previous, text in
            if let text { AccessibilityNotification.Announcement(text).post() }
            else if previous == recordingStarted, state.stage == .ready {
                // The app may return a result before SwiftUI renders the working stage.
                AccessibilityNotification.Announcement(recordingEnded).post()
            }
        }
        .onChange(of: state.stage) { _, stage in
            if stage != .ready { hint = nil } else { lastMicTap = nil }
            switch touch {
            case .mic(let press) where press.isHolding && stage != .preparing && stage != .listening: touch = .ignored
            case .finish where !canFinish: touch = .ignored
            default: break
            }
        }
        .onDisappear { interrupted(); hint = nil }
        .task(id: state.micClosing) {
            guard state.micClosing else { return }
            hint = nil
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { state.micClosing = false }
        }
        .task(id: hint) {
            guard hint != nil else { return }
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { hint = nil }
        }
    }

    private var closingHint: String {
        tr("麦克风正在关闭，请稍后再点", "Mic closing. Tap again shortly")
    }

    private var warning: String? {
        if case .warning = state.viewState { return tr("没能整理，已插入原文", "Not polished. Inserted as spoken") }
        return nil
    }

    private var recordingStarted: String { tr("录音开始", "Recording started") }
    private var recordingEnded: String { tr("录音结束", "Recording ended") }

    /// Observe only the spoken state, independent of the meter, clock and IPC updates.
    private var announcement: String? {
        switch state.stage {
        case .preparing: return tr("准备中", "Getting ready")
        case .listening: return recordingStarted
        case .working: return state.isRetrying ? tr("正在重试", "Retrying") : recordingEnded
        case .ready: return message?.text ?? (state.micClosing ? closingHint : hint ?? warning)
        }
    }

    // MARK: - Touch

    private var canFinish: Bool { state.stage == .listening || state.stage == .preparing }

    private func touchLayer(enabled: Bool) -> some View {
        RoundedRectangle(cornerRadius: 36)
            .fill(Color(uiColor: .keyboardHitArea))
            .frame(width: micSize.width, height: micSize.height)
            .contentShape(RoundedRectangle(cornerRadius: 36))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($touching) { _, touching, _ in touching = true }
                    .onChanged { moved(to: $0.translation.height) }
                    .onEnded { _ in ended() }
            )
            .allowsHitTesting(enabled || touch != nil)
            .accessibilityElement()
            .accessibilityHidden(!enabled)
            .accessibilityLabel(canFinish ? tr("完成", "Finish") : tr("听写", "Dictate"))
            .accessibilityHint(canFinish ? "" : tr("按住说，上滑松手翻译，直接松手取消", "Hold to speak. Slide up and release to translate, or release in place to cancel."))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                if canFinish {
                    finish(cancels: false)
                } else if state.stage == .ready { state.startRecording() }
            }
            .offset(y: Self.micTop)
    }

    private func moved(to y: CGFloat) {
        switch touch {
        case nil:
            switch state.stage {
            case .ready:
                hint = nil
                guard state.acceptsThreadTap else { state.trace(.debounced); touch = .ignored; return }
                touch = .mic(MicPress())
                let timer = DispatchWorkItem {
                    guard case .mic(var press) = touch, press.hold() else { return }
                    touch = .mic(press)
                    beginHold()
                }
                holdTimer = timer
                DispatchQueue.main.asyncAfter(deadline: .now() + MicPress.holdDelay, execute: timer)
            case .preparing, .listening:
                let repeated = lastMicTap.map { $0.duration(to: .now) < .milliseconds(300) } ?? false
                touch = .finish(cancels: false, repeated: repeated)
            case .working: state.trace(.busy); touch = .ignored
            }
        case .mic(let old):
            var press = old
            let begins = press.move(to: y)
            guard press != old else { return }
            touch = .mic(press)
            if press.zone != old.zone { state.trace(press.zone == .up ? .upZone : press.zone == .down ? .downZone : .center) }
            if begins { beginHold() } else if press.zone != old.zone { UISelectionFeedbackGenerator().selectionChanged() }
        case .finish(let cancels, let repeated):
            guard MicPress.finishCancels(at: y) != cancels else { return }
            touch = .finish(cancels: !cancels, repeated: repeated)
            state.trace(cancels ? .center : .downZone)
            UISelectionFeedbackGenerator().selectionChanged()
        case .ignored: break
        }
    }

    private func beginHold() {
        holdTimer?.cancel()
        state.startTranslateRecording()
        state.trace(.hold)
        if !state.defersMicHaptic { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
        if state.stage == .ready { touch = .ignored }
    }

    private func ended() {
        holdTimer?.cancel()
        let last = touch
        touch = nil
        switch last {
        case .mic(let press):
            switch press.release(heardSpeech: state.heardSpeech) {
            case .nothing: state.trace(.shortSwipe)
            case .keepListening: state.trace(.quiet)
            case .dictate:
                lastMicTap = .now
                state.startRecording()
                state.trace(.dictate)
            case .translate: state.trace(.translate); state.stopRecording()
            case .cancel: cancel()
            }
        case .finish(let cancels, let repeated):
            if repeated && !cancels { state.trace(.debounced) }
            else { finish(cancels: cancels) }
        case .ignored, nil: state.trace(.ignored)
        }
    }

    private func finish(cancels: Bool) {
        if cancels { cancel() }
        else if state.waitingWithoutCapture { state.trace(.early); cancel() }
        else { state.trace(.liftFinish); state.stopRecording() }
    }

    private func interrupted() {
        if touch != nil { state.trace(.systemCancel) }
        holdTimer?.cancel()
        let held = hold != nil
        touch = nil
        if held { cancel() }
    }

    private func cancel() {
        state.trace(.liftCancel)
        state.cancelRecording()
        hint = tr("已取消，没有插入文字", "Cancelled. Nothing was inserted")
    }

    // MARK: - Ready

    @ViewBuilder private var microphone: some View {
        RoundedRectangle(cornerRadius: 40)
            .fill(VW.Colors.Action.soft)
            .frame(width: 172, height: 54 + micSize.height + 4)
            .offset(y: 52)
        Button { state.startTranslateRecording(); state.trace(.tapTranslation) } label: {
            VStack(spacing: 0) {
                Image(systemName: "chevron.up").font(.caption2.weight(.semibold)).opacity(0.75)
                Label(tr("翻译", "Translate"), systemImage: "character.bubble").font(.callout.weight(.medium))
            }
            .foregroundStyle(VW.Colors.Action.primary)
            .frame(width: 172, height: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(KeyStyle())
        .accessibilityLabel(tr("翻译成\(language)", "Translate to \(language)"))
        .offset(y: 52)
        slab(VW.Colors.Ink.fill) {
            Image(systemName: "mic.fill").font(.system(size: 30, weight: .medium)).foregroundStyle(VW.Colors.Ink.onFill)
        }
        .scaleEffect(touch == nil ? 1 : 0.97)
        .accessibilityHidden(true)
        hintLine.offset(y: min(197, Self.micTop + micSize.height + 6))
    }

    /// A dictation that could not be polished was still inserted. Say so without blocking the microphone.
    private var hintLine: some View {
        let warns = warning != nil && hint == nil && !state.micClosing
        let text = announcement ?? tr("点一下说话", "Tap to speak")
        return Text(text)
            .font(.footnote)
            .foregroundStyle(warns ? VW.Colors.Status.warning : VW.Colors.Text.secondary)
            .lineLimit(1)
    }

    /// The one shape in the microphone's place: dictate, finish, working.
    private func slab<Content: View>(_ fill: Color, @ViewBuilder content: () -> Content) -> some View {
        RoundedRectangle(cornerRadius: 36)
            .fill(fill)
            .frame(width: micSize.width, height: micSize.height)
            .overlay { content() }
            .offset(y: Self.micTop)
            .allowsHitTesting(false)
    }

    // MARK: - Recording and working

    @ViewBuilder private var busy: some View {
        let accent = translates ? VW.Colors.Action.primary : VW.Colors.Text.primary
        if state.stage != .working {
            VStack(spacing: 4) {
                if state.stage == .preparing {
                    Text(tr("准备中", "Getting ready")).frame(height: 36)
                } else {
                    HStack(spacing: 10) {
                        WaveBars(level: state.audioLevel)
                        Text(clock).monospacedDigit().accessibilityLabel(tr("已录 \(clock)", "Recorded \(clock)"))
                    }
                    .frame(height: 36)
                }
                if translates {
                    Text(tr("译成\(language)", "To \(language)"))
                } else if let scene = state.recordingScene, state.stage == .listening {
                    Text(tr("写成\(scene)", "As \(scene)")).lineLimit(1).minimumScaleFactor(0.7)
                } else if state.stage == .listening {
                    Text(tr("正在听", "Listening"))
                }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(accent)
            .offset(y: 8)
        }
        switch state.stage {
        case .working:
            let text = translates ? tr("正在翻译", "Translating") : tr("正在整理", "Polishing")
            slab(VW.Colors.Key.fill) {
                HStack(spacing: 8) { ProgressView().tint(VW.Colors.Text.primary); Text(text) }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(VW.Colors.Text.primary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
        default:
            let cancels = finishCancels
            let fill = cancels ? VW.Colors.Status.error : translates ? VW.Colors.Action.primary : VW.Colors.Ink.fill
            slab(state.stage == .listening ? fill : VW.Colors.Key.secondary) {
                Label(cancels ? tr("松手，取消", "Release to cancel") : tr("完成", "Finish"),
                      systemImage: cancels ? "xmark" : "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(state.stage == .listening ? VW.Colors.Action.onPrimary : VW.Colors.Text.secondary)
            }
            .accessibilityHidden(true) // The touch layer speaks for it.
        }
        VStack(alignment: .leading, spacing: 10) {
            Spacer(minLength: 0)
            GlobeKey(state: state)
            Button(action: cancel) {
                Label(tr("取消", "Cancel"), systemImage: "xmark").font(.subheadline.weight(.medium)).keyCap()
            }
            .buttonStyle(KeyStyle())
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("voice-panel")) } action: { cancelFrame = $0 }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }

    private var finishCancels: Bool {
        if case .finish(true, _) = touch { return true }
        return false
    }

    private var clock: String {
        let seconds = max(0, Int(state.recordingDuration))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

// MARK: - Messages

private extension VoicePanel {
    /// None of these disappears by itself.
    var message: KeyboardMessage? {
        let open = tr("打开 Vowrite", "Open Vowrite")
        let addKey = tr("去填密钥", "Add key")
        let again = (tr("再说一次", "Try again"), KeyboardMessage.Action.run { state.startAgain() })
        let close = (tr("关闭", "Close"), { state.dismissStop() })
        if state.micClosing, state.stage == .ready {
            switch state.viewState {
            case .stopped, .error:
                return KeyboardMessage(icon: "mic", primary: again, secondary: close, text: closingHint)
            default: break
            }
        }
        switch state.viewState {
        case .idle, .warning:
            guard state.needsActivation else { return nil }
            return off(open)
        case .bgServiceNotRunning: return off(open)
        case .recording, .processing: return nil
        case .noFullAccess:
            return KeyboardMessage(icon: "keyboard", bad: true, primary: (open, .open("setup")),
                text: tr("还没允许完全访问，键盘不能录音", "Full Access is off, so the keyboard can’t record"))
        case .noMicAccess:
            return KeyboardMessage(icon: "mic.slash", bad: true, primary: (open, .open("settings")),
                text: tr("还没允许使用麦克风", "Microphone access is off"))
        case .noAPIKey:
            return KeyboardMessage(icon: "key", primary: (addKey, .open("settings")),
                text: tr("还没填语音服务的密钥", "The speech service needs a key"))
        case .awaitingInsert: // Never shows the text itself.
            if let thread = state.thread {
                let n = thread.total, k = thread.inserted
                let prompt = k == 1 ? "推文太长，分成 \(n) 条，已插入第 1 条" : "分成 \(n) 条，已插入第 \(k) 条"
                let warning = thread.usedOriginal ? tr("没能整理，已插入原文。", "Not polished. Inserted as spoken. ") : ""
                return KeyboardMessage(icon: "xmark",
                    primary: (tr("插入第 \(k + 1) 条", "Insert \(k + 1)"), .run { state.insertNext(after: k) }),
                    secondary: thread.canCombine ? (tr("其余放在一起", "Insert all"), { state.insertNext(after: k, combine: true) }) : nil,
                    discard: { state.discardThread() },
                    discardLabel: ("其余不要了", "Discard the rest"),
                    text: warning + tr(prompt, "Split into \(n). Post \(k) inserted."))
            }
            return KeyboardMessage(icon: "character.cursor.ibeam",
                primary: (tr("插入到光标处", "Insert at cursor"), .run { state.insertHeld() }),
                secondary: (tr("丢弃", "Discard"), { state.discardHeld() }),
                text: tr("输入框变了，文字还没插入", "The text field changed. Nothing was inserted yet"))
        case .stopped(.nothingUsable):
            return KeyboardMessage(icon: "mic", primary: again, secondary: close, text: tr("没听到声音", "No speech was heard"))
        case .stopped(let reason):
            return KeyboardMessage(icon: "exclamationmark.triangle", primary: again, secondary: close, text: explain(reason))
        case .error(KeyboardMicStart.unavailable):
            return KeyboardMessage(icon: "mic.slash", primary: again, secondary: close,
                text: tr("麦克风没打开，再点一次试试", "Couldn't open the microphone. Tap to try again."))
        case .error("Missing configuration"), .error("Translate mode not configured"):
            return KeyboardMessage(icon: "key", primary: (addKey, .open("settings")), secondary: close,
                text: state.lastWasTranslation ? tr("翻译还差“整理和翻译”的密钥", "Translation needs the polish key")
                    : tr("服务还没设置好", "The service isn’t set up yet"))
        case .error(RecordingRetry.gone):
            return KeyboardMessage(icon: "mic", primary: again, secondary: close,
                text: tr("录音已经没有了，请再说一次", "The recording is gone. Please speak again."))
        case .error(RecordingRejection.invalidKey.rawValue):
            return KeyboardMessage(icon: "key", bad: true, primary: (tr("更换密钥", "Replace key"), .open("settings")),
                secondary: close, text: tr("密钥无效或没有访问权限，请检查密钥", "The key is invalid or lacks access. Check your key."))
        case .error(RecordingRejection.tooLong.rawValue):
            return KeyboardMessage(icon: "mic", primary: (tr("再说一次", "Record again"), again.1), secondary: close,
                text: tr("这段录音太长，请分段再说", "This recording is too long. Record shorter sections."))
        case .error(let text):
            let retry = (tr("重试", "Retry"), KeyboardMessage.Action.run { state.retryRecording() })
            let drop = (tr("丢弃录音", "Discard"), { state.cancelRecording() })
            if let notice = LimitNotice(text) {
                let name = notice.provider.rawValue
                switch notice.kind {
                case .quota:
                    let reason = notice.translation
                        ? tr("\(name) 的额度用完了，这段没有翻译", "\(name)’s quota is used up. This one was not translated.")
                        : tr("\(name) 的额度用完了，这段没有转成文字", "\(name)’s quota is used up. This one was not transcribed.")
                    return KeyboardMessage(icon: "key", primary: (tr("换服务商", "Switch provider"), .open("settings")),
                        secondary: state.canRetry ? (retry.0, { state.retryRecording() }) : close,
                        discard: state.canRetry ? drop.1 : nil,
                        discardLabel: ("丢弃录音", "Discard recording"), text: reason)
                case .minute:
                    if state.canRetry {
                        return KeyboardMessage(icon: "exclamationmark.triangle", primary: retry, secondary: drop,
                            text: tr("\(name) 用得太密，到了限额。录音还在，稍等一会儿再重试",
                                     "\(name)’s limit is reached. Your recording is kept. Retry shortly."))
                    }
                    return KeyboardMessage(icon: "exclamationmark.triangle", primary: again, secondary: close,
                        text: tr("\(name) 用得太密，到了限额。稍等一会儿，再说一次",
                                 "\(name)’s limit is reached. Wait a bit, then speak again."))
                }
            }
            if state.canRetry {
                return KeyboardMessage(icon: "exclamationmark.triangle", bad: true, primary: retry, secondary: drop,
                    text: tr("连不上服务商，录音还在", "Can’t reach the provider. Your recording is kept."))
            }
            let reason = text.hasPrefix("Recording interrupted")
                ? tr("录音被电话或其他声音打断了", "A call or other audio interrupted the recording")
                : state.lastWasTranslation ? tr("没能翻译，这段录音没有保留", "Couldn’t translate. The recording wasn’t kept")
                : tr("没转成文字，这段录音没有保留", "Couldn’t get the text. The recording wasn’t kept")
            return KeyboardMessage(icon: "exclamationmark.triangle", bad: true, primary: again, secondary: close, text: reason)
        }
    }

    func off(_ open: String) -> KeyboardMessage {
        KeyboardMessage(icon: "power", primary: (open, .open("activate")),
            text: tr("键盘现在录不了，打开 Vowrite 激活一次", "The keyboard can’t record. Open Vowrite once"))
    }

    /// The code identifies the exact path on a screenshot.
    func explain(_ reason: RecordingStop) -> String {
        guard KeyboardText.isChinese else { return reason.message }
        let text = switch reason {
        case .fieldChanged, .fieldUnconfirmed: "输入框变了，这段没有插入"
        case .keyboardClosed, .keyboardReloaded, .leaseExpired: "键盘中途收起过，这段没有插入"
        case .accessLost: "完全访问被关掉了，录音停了"
        case .timedOut, .noAnswer, .serviceStopped: "Vowrite 没有回应，这段没有插入"
        case .resultExpired: "等太久没有插入，文字已丢弃"
        default: "录音中断了，这段没有插入"
        }
        return "\(text)（K\(reason.rawValue)）"
    }
}

// MARK: - Hold guide

/// What a held finger sees: the language on an arc above, a dome that fades out below.
private struct HoldGuide: View {
    let press: MicPress
    let language: String
    let preparing: Bool
    let heard: Bool
    let level: Float
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let up = press.zone == .up, down = press.zone == .down
        ZStack(alignment: .top) {
            Color.clear
            // Drawn once per appearance. Only the opacity follows the finger.
            Group {
                art(.band).opacity(down ? 0.45 : 1)
                art(.bandActive).opacity(up ? 1 : down ? 0 : press.upProgress * 0.22)
                art(.dome).opacity(down ? 0 : 1 - press.upProgress * 0.6)
                art(.cancel).opacity(down ? 1 : 0)
            }
            .animation(.easeOut(duration: 0.15), value: press.zone)

            if press.zone == .center { small(tr("上滑翻译", "Slide up to translate")).offset(y: 4) }
            Text(!up ? language : heard ? tr("松手，输出\(language)", "Release for \(language)")
                    : tr("松手，接着说", "Release, keep talking"))
                .foregroundStyle(up ? VW.Colors.Action.onPrimary : VW.Colors.Text.primary)
                .offset(y: 43)
            if !up {
                Text(tr("松手，取消", "Release to cancel"))
                    .foregroundStyle(VW.Colors.Text.primary)
                    .offset(y: 103)
            }
            if !preparing {
                WaveBars(level: level)
                    .foregroundStyle(down ? VW.Colors.Status.error : VW.Colors.Action.primary)
                    .offset(y: 136)
            }
        }
        .font(.callout.weight(.semibold))
        .accessibilityHidden(true)
    }

    private func small(_ text: String) -> some View {
        Text(text).font(.footnote.weight(.medium)).foregroundStyle(VW.Colors.Text.secondary)
    }

    private func art(_ glow: Glow) -> some View { Image(uiImage: glow.image(dark: scheme == .dark)) }
}

/// The soft shapes as bitmaps, about 2 MB per appearance.
private enum Glow: Hashable {
    case band, bandActive, dome, cancel

    private struct Key: Hashable { let glow: Glow, dark: Bool }
    @MainActor private static var cache: [Key: UIImage] = [:]
    private static let fade: [(CGFloat, CGFloat)] = [
        (0, 0), (0.08, 0.08), (0.18, 0.36), (0.3, 0.74), (0.42, 0.96), (0.5, 1),
        (0.58, 0.96), (0.7, 0.74), (0.82, 0.36), (0.92, 0.08), (1, 0)
    ]
    private static let fall: [(CGFloat, CGFloat)] = [(0, 1), (0.18, 0.72), (0.42, 0.36), (0.7, 0.1), (1, 0)]

    @MainActor func image(dark: Bool) -> UIImage {
        let key = Key(glow: self, dark: dark)
        if let image = Self.cache[key] { return image }
        let image = draw(dark: dark)
        Self.cache[key] = image
        return image
    }

    private func draw(dark: Bool) -> UIImage {
        let isBand = self == .band || self == .bandActive
        let (color, strength): (Color, CGFloat) = switch self {
        case .band: (VW.Colors.Glow.translate, dark ? 0.2 : 0.21)
        case .bandActive: (VW.Colors.Action.primary, 1)
        case .dome: (VW.Colors.Glow.translate, dark ? 0.38 : 0.36)
        case .cancel: (VW.Colors.Glow.cancel, dark ? 0.46 : 0.42)
        }
        let base = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.preferredRange = .standard
        format.scale = isBand ? 2 : 1 // The dome is meant to be soft.
        let size = CGSize(width: 370, height: isBand ? 110 : 264)
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            func paint(_ stops: [(CGFloat, CGFloat)], _ color: UIColor, from start: CGPoint, to end: CGPoint) {
                let colors = stops.map { color.withAlphaComponent($0.1).cgColor } as CFArray
                let space = CGColorSpaceCreateDeviceRGB()
                guard let gradient = CGGradient(colorsSpace: space, colors: colors, locations: stops.map(\.0)) else { return }
                let options: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                context.drawLinearGradient(gradient, start: start, end: end, options: options)
            }
            let path = CGMutablePath()
            context.saveGState()
            if isBand {
                path.move(to: CGPoint(x: 42, y: 74))
                path.addQuadCurve(to: CGPoint(x: 328, y: 74), control: CGPoint(x: 185, y: 34))
                context.addPath(path.copy(strokingWithWidth: 44, lineCap: .round, lineJoin: .round, miterLimit: 10))
            } else {
                path.move(to: CGPoint(x: 0, y: 130))
                path.addQuadCurve(to: CGPoint(x: 370, y: 130), control: CGPoint(x: 185, y: 42))
                path.addLine(to: CGPoint(x: 370, y: 264))
                path.addLine(to: CGPoint(x: 0, y: 264))
                path.closeSubpath()
                context.addPath(path)
            }
            context.clip()
            let stops = isBand ? [(0, 1), (1, self == .band ? 0.35 : 0.72)] : Self.fall
            paint(stops.map { ($0.0, $0.1 * strength) }, base,
                  from: CGPoint(x: 0, y: isBand ? 32 : 86), to: CGPoint(x: 0, y: isBand ? 100 : 236))
            context.restoreGState()
            guard !isBand else { return }
            context.setBlendMode(.destinationIn)
            paint(Self.fade, .black, from: .zero, to: CGPoint(x: 370, y: 0))
        }
    }
}

// MARK: - Wave bars

/// Full height while a voice is heard, low in silence. The level arrives ten times a second, so
/// a linear meter would barely move for quiet speech. One canvas, 30 frames a second.
struct WaveBars: View {
    let level: Float
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let heights: [CGFloat] = [8, 16, 24, 14, 30, 20, 34, 18, 26, 12, 20, 9]

    var body: some View {
        let hears = level > 0.05
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                for (index, height) in Self.heights.enumerated() {
                    let wobble = reduceMotion ? 1 : 0.78 + 0.22 * sin(time * 5 + Double(index) * 0.9)
                    let bar = height * wobble
                    let rect = CGRect(x: CGFloat(index) * 7, y: (size.height - bar) / 2, width: 4, height: bar)
                    context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .foreground)
                }
            }
        }
        .frame(width: 81, height: 36)
        .scaleEffect(y: hears ? 1 : 0.35)
        .animation(reduceMotion ? nil : .easeOut(duration: hears ? 0.12 : 0.32), value: hears)
        .accessibilityHidden(true)
    }
}


/// Observe the panel independently of the button gestures, including a tap that never reached them.
/// Never recognizes, delays or cancels touches. Only the button category leaves the panel.
private struct PanelTrace: UIViewRepresentable {
    let report: (CGPoint, CGFloat, Bool) -> Void

    final class Observer: UIGestureRecognizer {
        weak var panel: UIView?
        var report: ((CGPoint, CGFloat, Bool) -> Void)?
        override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
        override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let panel, let point = touches.first?.location(in: panel), panel.bounds.contains(point)
            else { state = .failed; return }
            report?(point, panel.bounds.width, true)
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            if let panel, let point = touches.first?.location(in: panel) { report?(point, panel.bounds.width, false) }
            state = .failed
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
    }

    final class Panel: UIView {
        let observer = Observer()
        override func didMoveToWindow() {
            observer.view?.removeGestureRecognizer(observer)
            observer.panel = self
            observer.cancelsTouchesInView = false
            observer.delaysTouchesEnded = false
            window?.addGestureRecognizer(observer)
        }
    }

    func makeUIView(context: Context) -> Panel {
        let panel = Panel()
        panel.isUserInteractionEnabled = false
        return panel
    }
    func updateUIView(_ panel: Panel, context: Context) { panel.observer.report = report }
}
