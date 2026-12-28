import VowriteKit
import SwiftUI
import AppKit
import BuiltinVoiceEffects

struct RecordingIndicatorView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        Group {
            if let wait = appState.wait {
                WaitOverlay(engine: appState.engine, wait: wait).id(wait.id)
            } else if let effect = BuiltinVoiceEffectSelection.shared.selectedEffect {
                BuiltinVoiceEffectOverlay(appState: appState, effect: effect)
                    .padding(.top, 12)
            } else {
                switch IndicatorPreset.current {
                case .classicBar: RecordingBarView(appState: appState).padding(.top, 12)
                case .orbPulse: OrbPulseIndicator(appState: appState)
                case .rippleRing: RippleRingIndicator(appState: appState)
                case .spectrumArc: SpectrumArcIndicator(appState: appState)
                case .minimalDot: MinimalDotIndicator(appState: appState)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

private struct BuiltinVoiceEffectOverlay: View {
    @ObservedObject var appState: AppState
    let effect: BuiltinVoiceEffect
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var capsuleSize: BuiltinVoiceEffectCapsuleSize {
        OverlayStyle.current == .compact ? .compact : .normal
    }

    private var durationText: String {
        let total = Int(appState.recordingDuration)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private var sessionBadge: (icon: String, label: String)? {
        if appState.engine.isInTranslateSession, let raw = appState.engine.sessionTranslationTarget {
            return ("globe", "→ \(SupportedLanguage(rawValue: raw)?.shortLabel ?? raw.uppercased())")
        }
        if appState.engine.isInPerAppModeSession, let name = appState.sessionModeTitle {
            return ("theatermasks", name)
        }
        return nil
    }

    var body: some View {
        BuiltinVoiceEffectCapsule(
            effect: effect,
            frame: BuiltinVoiceEffectFrame(
                phase: appState.state == .recording ? .listening : .processing,
                time: reduceMotion ? 0 : Date.timeIntervalSinceReferenceDate,
                level: reduceMotion ? 0.5 : Double(appState.audioLevel),
                reducedMotion: reduceMotion
            ),
            size: capsuleSize,
            durationText: durationText,
            onCancel: { appState.cancelRecording() },
            onFinish: { appState.stopRecording() }
        )
        // The panel already casts a shadow. Clip the capsule’s own blur before adding the badge.
        .clipShape(Capsule())
        .overlay(alignment: .topTrailing) {
            if let badge = sessionBadge {
                Label(badge.label, systemImage: badge.icon)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .foregroundStyle(VW.Colors.Text.primary)
                    .background(VW.Colors.Action.soft, in: Capsule())
                    .overlay(Capsule().stroke(VW.Colors.Border.standard))
                    .frame(maxWidth: 156)
                    .help(badge.label)
                    .offset(x: -8, y: -10)
            }
        }
    }

}

/// The compact capsule exposes only the existing recording actions. Processing
/// is shared across all recording presets and effects.
struct RecordingBarView: View {
    @ObservedObject var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isCompact: Bool { OverlayStyle.current == .compact }
    private var width: CGFloat { OverlayStyle.current.barSize.width }
    private var height: CGFloat { OverlayStyle.current.barSize.height }
    private var durationText: String {
        let total = Int(appState.recordingDuration)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private var sessionBadge: (icon: String, label: String)? {
        if appState.engine.isInTranslateSession, let raw = appState.engine.sessionTranslationTarget {
            return ("globe", "→ \(SupportedLanguage(rawValue: raw)?.shortLabel ?? raw.uppercased())")
        }
        if appState.engine.isInPerAppModeSession, let name = appState.sessionModeTitle {
            return ("theatermasks", name)
        }
        return nil
    }

    var body: some View {
        Group {
            switch appState.state {
            case .recording: recordingBar
            default: EmptyView()
            }
        }
        .animation(reduceMotion ? nil : VW.Anim.easeStandard, value: appState.state)
    }

    private var recordingBar: some View {
        HStack(spacing: 8) {
            capsuleButton(interfaceText("取消录音", "Cancel recording"), icon: "xmark", primary: false) { appState.cancelRecording() }
            VStack(spacing: 2) {
                WaveformView(level: appState.audioLevel, maximumHeight: isCompact ? 22 : 20)
                    .frame(maxWidth: .infinity)
                    .frame(height: isCompact ? 22 : 20)
                    .accessibilityLabel(interfaceText("录音中", "Recording"))
                if !isCompact {
                    Text(durationText).font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            .help(interfaceText("录音中", "Recording") + " · " + durationText)
            capsuleButton(interfaceText("完成录音", "Finish recording"), icon: "checkmark", primary: true) { appState.stopRecording() }
        }
        .padding(.horizontal, 8)
        .frame(width: width, height: height)
        .background(Color(white: 0.035), in: Capsule())
        .overlay(Capsule().stroke(Color(white: 0.38), lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            if let badge = sessionBadge {
                Label(badge.label, systemImage: badge.icon)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .foregroundStyle(VW.Colors.Text.primary)
                    .background(VW.Colors.Action.soft, in: Capsule())
                    .overlay(Capsule().stroke(VW.Colors.Border.standard))
                    .frame(maxWidth: 156)
                    .help(badge.label)
                    .offset(x: -8, y: -10)
            }
        }
    }

    private func capsuleButton(_ label: String, icon: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: isCompact ? 13 : 15, weight: .semibold))
                .frame(width: isCompact ? 28 : 32, height: isCompact ? 28 : 32)
                .foregroundStyle(primary ? Color.black : Color.white)
                .background(primary ? Color.white : Color(white: 0.26), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }


}

/// Visual amplitude is driven by the engine's measured audio level. No random
/// samples or autonomous animation imply speech when the microphone is quiet.
struct WaveformView: View {
    let level: Float
    var maximumHeight: CGFloat = 28
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<13, id: \.self) { index in
                let distance = abs(CGFloat(index) - 6) / 6
                let amplitude = CGFloat(min(1, max(0, level))) * (1 - distance * 0.65)
                Capsule()
                    .fill(Color.white)
                    .frame(width: 3, height: 3 + amplitude * (maximumHeight - 3))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: level)
        .accessibilityHidden(true)
    }
}

/// High-contrast progress for a dark, non-activating recording overlay.
/// A custom style avoids AppKit dimming an inactive native spinner.
struct OverlayProcessingProgressStyle: ProgressViewStyle {
    var diameter: CGFloat = 16

    func makeBody(configuration: Configuration) -> some View {
        OverlayProcessingRing(diameter: diameter)
    }
}

private struct OverlayProcessingRing: View {
    let diameter: CGFloat
    var translation = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { context in
            let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)
            ZStack {
                Circle().stroke(Color.white.opacity(0.3), lineWidth: 2)
                Circle().trim(from: 0, to: 0.5)
                    .stroke(translation ? Color(red: 147/255, green: 180/255, blue: 1) : .white, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(reduceMotion ? -90 : phase * 360 - 90))
            }
            .frame(width: diameter, height: diameter)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(interfaceText("处理中", "Processing"))
    }
}

func waitLabel(_ zh: String, _ en: String) -> String {
    Locale.preferredLanguages.first?.hasPrefix("zh") == true ? zh : en
}

extension DictationWait {
    var title: String {
        switch phase {
        case .recognizing: return waitLabel("正在识别", "Transcribing")
        case .polishing: return waitLabel("正在整理", "Polishing")
        case .translating: return waitLabel("正在翻译", "Translating")
        case .translationFailed: return waitLabel("翻译失败，没有输入", "Translation failed. Nothing inserted")
        case .permission: return waitLabel("请开启辅助功能权限以粘贴文字", "Accessibility required to paste text into apps")
        case .moved: return waitLabel("输入框变了，文字还没输入", "Text field changed. Nothing inserted")
        case .audioTimeout: return waitLabel("识别超时，录音还在", "Timed out. Recording kept")
        case .audioFailed: return waitLabel("识别失败，录音还在", "Transcription failed. Recording kept")
        case .cancelled:
            if text.isEmpty { return waitLabel("已取消，录音还在", "Cancelled. Recording kept") }
            if translation { return waitLabel("已取消翻译", "Translation cancelled") }
            return waitLabel("已取消，没有输入", "Cancelled. Nothing inserted")
        case .saved: return waitLabel("整理超时，原文已保存", "Timed out. Original saved")
        case .inserted: return waitLabel("已输入原文", "Original inserted")
        case .retained: return ""
        }
    }

    var panelSize: NSSize {
        if card { return NSSize(width: 340, height: 156) }
        let large = OverlayStyle.current == .normal
        let zh = waitLabel("zh", "en") == "zh"
        let width: Int
        if busy { width = translation ? (zh ? 184 : 204) : (zh ? 258 : 292) }
        else if phase == .saved { width = zh ? 168 : 210 }
        else if phase == .inserted { width = zh ? 120 : 160 }
        else if phase == .audioTimeout || phase == .audioFailed { width = zh ? 244 : 336 }
        else if text.isEmpty { width = zh ? 192 : 240 }
        else { width = translation ? (zh ? 192 : 272) : (zh ? 224 : 300) }
        return NSSize(width: width + (large ? 40 : 0), height: large ? 48 : 40)
    }
}

private struct WaitOverlay: View {
    let engine: DictationEngine
    let wait: DictationWait
    @State private var copied = false
    @Environment(\.colorScheme) private var scheme
    private var large: Bool { OverlayStyle.current == .normal }
    private var height: CGFloat { large || wait.card ? 32 : 28 }
    private let ink = Color(red: 23/255, green: 32/255, blue: 43/255)
    private var insert: String { waitLabel("输入原文", "Insert original") }
    private var retry: String { waitLabel("重试", "Retry") }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: wait.card ? 16 : 24)
        Group {
            if wait.card { card }
            else if wait.busy {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    processing(seconds: wait.seconds())
                }
            } else {
                HStack(spacing: 8) {
                    Text(wait.title).padding(.leading, wait.phase == .inserted || wait.phase == .saved ? 0 : 8)
                    if wait.phase != .inserted && wait.phase != .saved {
                        Spacer(minLength: 0)
                        if wait.phase == .audioTimeout || wait.phase == .audioFailed { close(false) }
                        pill(wait.canRetryAudio ? retry : insert, wait.canRetryAudio ? .retry : .original, true)
                    }
                }
            }
        }
        .font(.system(size: large || wait.card ? 13 : 12, weight: .medium))
        .lineLimit(1).minimumScaleFactor(0.85)
        .buttonStyle(.plain)
        .padding(.horizontal, wait.card ? 12 : large ? 8 : 6)
        .frame(width: wait.panelSize.width, height: wait.panelSize.height)
        .foregroundStyle(.white)
        .background(ink, in: shape)
        .overlay(shape.strokeBorder(.white.opacity(scheme == .dark ? 0.34 : 0.26)))
    }

    private func close(_ cancel: Bool) -> some View {
        let title = cancel ? waitLabel("取消", "Cancel") : waitLabel("关闭", "Close")
        return Button { engine.act(cancel ? .cancel : .close, id: wait.id) } label: {
            HStack(spacing: 4) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                if wait.ownsEscape { Text("esc").font(.system(size: large ? 12 : 11)).opacity(0.78) }
            }
            .frame(width: wait.ownsEscape ? (large ? 58 : 52) : height, height: height)
            .background(.white.opacity(0.16), in: Capsule())
            .contentShape(Capsule())
        }
        .accessibilityLabel(title)
        .help(title + (cancel ? wait.ownsEscape ? " esc" : " ⌃⇧esc" : ""))
    }

    private func pill(_ label: String, _ action: DictationWait.Action?, _ primary: Bool) -> some View {
        Button {
            guard engine.wait?.id == wait.id else { return }
            if let action { engine.act(action, id: wait.id) }
            else {
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(wait.text, forType: .string)
            }
        } label: {
            Text(label).fontWeight(.semibold).fixedSize()
                .padding(.horizontal, wait.card ? 14 : large ? 13 : 11).frame(height: height)
                .foregroundStyle(primary ? ink : .white)
                .background(.white.opacity(primary ? 1 : 0.16), in: Capsule())
                .contentShape(Capsule())
        }
        .accessibilityLabel(label)
    }

    private func processing(seconds: Int?) -> some View {
        HStack(spacing: 8) {
            close(true)
            HStack(spacing: 6) {
                OverlayProcessingRing(diameter: 14, translation: wait.translation).accessibilityHidden(true)
                Text(wait.title)
                if let seconds {
                    Text(String(seconds) + waitLabel(" 秒", " s")).monospacedDigit().opacity(0.78).accessibilityHidden(true)
                }
            }.frame(maxWidth: .infinity)
            if !wait.translation {
                pill(waitLabel("用原文", "Use original"), .original, seconds != nil && wait.phase == .polishing)
                    .disabled(wait.phase == .recognizing)
            }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(wait.title).fontWeight(.semibold)
                Spacer()
                close(false)
            }
            Text(wait.text).lineLimit(3).lineSpacing(3).opacity(0.78)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Spacer()
                if wait.phase == .moved || wait.phase == .permission {
                    pill(copied ? waitLabel("已复制", "Copied") : waitLabel("复制", "Copy"), nil, false)
                    if wait.phase == .permission {
                        Button(waitLabel("打开设置", "Open Settings")) {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"),
                               NSWorkspace.shared.open(url) { return }
                            DispatchQueue.global().async { MacPermissionManager.requestAccessibilityAccess() }
                        }.buttonStyle(.borderedProminent)
                    } else { pill(waitLabel("输入到光标处", "Insert at cursor"), .here, true) }
                } else {
                    pill(insert, .original, false)
                    pill(retry, .retry, true)
                }
            }
        }.padding(.vertical, 12)
    }
}
