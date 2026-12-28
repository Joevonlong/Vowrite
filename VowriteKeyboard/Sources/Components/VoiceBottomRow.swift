import SwiftUI
import UIKit
import VowriteKit

/// The keys around the microphone. Every screen keeps the globe, so the user can always leave.
struct VoiceKeys: View {
    @ObservedObject var state: KeyboardState
    let showsScene: Bool
    @State private var showModes = false

    var body: some View {
        VStack(spacing: 10) {
            Spacer(minLength: 0)
            HStack {
                GlobeKey(state: state)
                Spacer()
                VoiceDeleteButton(state: state).frame(width: 48, height: 48)
            }
            .zIndex(1) // The delete popup opens above the row's own bounds.
            HStack(spacing: 8) {
                if showsScene {
                    Button { showModes = true } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "pencil").font(.body.weight(.medium))
                            Text(state.currentMode.name).lineLimit(1)
                            Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                        }
                        .font(.subheadline)
                        .keyCap()
                    }
                    .popover(isPresented: $showModes) {
                        ModePopover(state: state, isPresented: $showModes)
                    }
                    .accessibilityLabel(tr("当前场景：\(state.currentMode.name)", "Scene: \(state.currentMode.name)"))
                    .accessibilityHint(tr("点按更换", "Tap to change"))
                }
                Button { state.insertReturn() } label: {
                    Text(tr("换行", "return")).font(.subheadline.weight(.medium)).keyCap(fills: true)
                }
                Button { state.insertText("@") } label: {
                    Image(systemName: "at").font(.body.weight(.medium)).frame(width: 20).keyCap()
                }
                .accessibilityLabel("@")
            }
            .buttonStyle(KeyStyle())
        }
        .padding(12)
    }
}

struct GlobeKey: View {
    let state: KeyboardState

    var body: some View {
        GlobeKeyButton(inputViewController: state.viewController)
            .frame(width: 48, height: 48)
            .accessibilityLabel(tr("下一个键盘", "Next keyboard"))
    }
}

struct KeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.brightness(configuration.isPressed ? -0.08 : 0)
    }
}

extension View {
    /// The capsule every key of the voice panel sits on.
    func keyCap(fills: Bool = false) -> some View {
        foregroundStyle(VW.Colors.Text.primary)
            .padding(.horizontal, 14)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: 48, maxHeight: 48)
            .background(VW.Colors.Key.fill, in: Capsule())
            .contentShape(Capsule())
    }
}

// MARK: - F-067 Delete Button (relocated from TopBar)

struct VoiceDeleteButton: View {
    @ObservedObject var state: KeyboardState

    @GestureState private var touching = false
    @State private var pressActive = false
    @State private var pressStartedAt: Date?
    @State private var popupVisible = false
    @State private var fingerOnPopup = false
    @State private var popupHoldStartedAt: Date?
    @State private var popupFrame: CGRect = .zero
    @State private var popupRevealWorkItem: DispatchWorkItem?
    @State private var tierHapticWorkItems: [DispatchWorkItem] = []
    @State private var continuousDelete: Task<Void, Never>?

    private let coordSpace = "voicebottomrow.delete"
    private let longPressThreshold: TimeInterval = 0.4
    private let popupOffsetAboveButton: CGFloat = 48

    var body: some View {
        ZStack {
            Circle().fill(VW.Colors.Key.fill)
            Image(systemName: "delete.left")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(VW.Colors.Text.primary)
        }
        .scaleEffect(pressActive && !popupVisible ? 0.94 : 1.0)
        .animation(.easeOut(duration: 0.12), value: pressActive)
        .contentShape(Circle())
        .accessibilityElement()
        .accessibilityLabel(tr("删除", "Delete"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { state.deleteBackward() }
        .accessibilityAction(named: tr("删除单词", "Delete word")) { state.bulkDelete(tier: .word) }
        .accessibilityAction(named: tr("删除整行", "Delete line")) { state.bulkDelete(tier: .line) }
        .accessibilityAction(named: tr("删除整段", "Delete paragraph")) { state.bulkDelete(tier: .paragraph) }
        .accessibilityAction(named: tr("删除全部", "Delete all")) { state.bulkDelete(tier: .all) }
        .overlay(alignment: .topTrailing) {
            if popupVisible {
                BulkDeletePopupView(
                    fingerOnPopup: fingerOnPopup,
                    popupHoldStartedAt: popupHoldStartedAt,
                    coordSpaceName: coordSpace,
                    frameUpdate: { popupFrame = $0 }
                )
                .offset(y: -popupOffsetAboveButton)
                .allowsHitTesting(false)
                .transition(.scale(scale: 0.75, anchor: .bottomTrailing).combined(with: .opacity))
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named(coordSpace))
                .updating($touching) { _, touching, _ in touching = true }
                .onChanged { handleDragChanged(value: $0) }
                .onEnded { _ in handleDragEnded() }
        )
        .onChange(of: touching) { _, active in
            // GestureState also resets on cancellation, when onEnded never runs.
            if !active {
                stopContinuousDelete()
                // Allow a normal release to commit its tap or bulk action first.
                DispatchQueue.main.async { if !self.touching { resetPress() } }
            }
        }
        .onDisappear { resetPress() }
        .coordinateSpace(name: coordSpace)
    }

    private func handleDragChanged(value: DragGesture.Value) {
        if !pressActive {
            pressActive = true
            pressStartedAt = Date()
            scheduleRevealPopup()
        }
        guard popupVisible else { return }
        let inside = popupFrame.contains(value.location)
        if inside, !fingerOnPopup {
            fingerOnPopup = true
            popupHoldStartedAt = Date()
            stopContinuousDelete()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            scheduleTierHaptics()
        } else if !inside, fingerOnPopup {
            fingerOnPopup = false
            popupHoldStartedAt = nil
            cancelTierHaptics()
            startContinuousDelete()
        }
    }

    private func resetPress() {
        popupRevealWorkItem?.cancel()
        popupRevealWorkItem = nil
        cancelTierHaptics()
        stopContinuousDelete()

        pressActive = false
        pressStartedAt = nil
        fingerOnPopup = false
        popupHoldStartedAt = nil

        if popupVisible {
            withAnimation(.easeOut(duration: 0.22)) { popupVisible = false }
        }
    }

    private func handleDragEnded() {
        defer { resetPress() }
        let now = Date()
        if popupVisible, fingerOnPopup, let start = popupHoldStartedAt {
            let tier = KeyboardState.BulkDeleteTier.from(elapsed: now.timeIntervalSince(start))
            state.bulkDelete(tier: tier)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            return
        }

        if !popupVisible, let start = pressStartedAt,
           now.timeIntervalSince(start) < longPressThreshold {
            state.deleteBackward()
        }
    }

    private func scheduleRevealPopup() {
        let work = DispatchWorkItem {
            guard touching, pressActive, !popupVisible, state.stage == .ready else { return }
            withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                popupVisible = true
            }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            startContinuousDelete()
        }
        popupRevealWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + longPressThreshold, execute: work)
    }

    private func scheduleTierHaptics() {
        cancelTierHaptics()
        for delay in [0.5, 1.3, 2.5] as [TimeInterval] {
            let work = DispatchWorkItem { UISelectionFeedbackGenerator().selectionChanged() }
            tierHapticWorkItems.append(work)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func cancelTierHaptics() {
        tierHapticWorkItems.forEach { $0.cancel() }
        tierHapticWorkItems.removeAll()
    }

    private func startContinuousDelete() {
        stopContinuousDelete()
        continuousDelete = Task { @MainActor in
            var delay = 100
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(delay))
                guard !Task.isCancelled, touching, state.stage == .ready else { return }
                state.deleteBackward()
                delay = 90
            }
        }
    }

    private func stopContinuousDelete() {
        continuousDelete?.cancel()
        continuousDelete = nil
    }
}

// MARK: - F-067 Popup (moved from TopBar)

private struct BulkDeletePopupView: View {
    let fingerOnPopup: Bool
    let popupHoldStartedAt: Date?
    let coordSpaceName: String
    let frameUpdate: (CGRect) -> Void

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.08, paused: !(fingerOnPopup && popupHoldStartedAt != nil))) { context in
            let tier: KeyboardState.BulkDeleteTier? = {
                guard fingerOnPopup, let start = popupHoldStartedAt else { return nil }
                return KeyboardState.BulkDeleteTier.from(elapsed: context.date.timeIntervalSince(start))
            }()
            content(tier: tier)
        }
    }

    @ViewBuilder
    private func content(tier: KeyboardState.BulkDeleteTier?) -> some View {
        let label = tier.map { tier in
            switch tier {
            case .word: return tr("删除单词", "Delete word")
            case .line: return tr("删除整行", "Delete line")
            case .paragraph: return tr("删除整段", "Delete paragraph")
            case .all: return tr("删除全部", "Delete all")
            }
        } ?? tr("上滑，删得更多", "Slide up to delete more")
        HStack(spacing: 8) {
            Image(systemName: "trash.fill").font(.system(size: 17, weight: .semibold))
            Text(label)
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(Capsule().fill(Color.black.opacity(0.88)))
        .scaleEffect(fingerOnPopup ? 1.05 : 1.0)
        .shadow(color: .black.opacity(fingerOnPopup ? 0.30 : 0.18), radius: 10, y: 4)
        .animation(.spring(response: 0.22, dampingFraction: 0.85), value: fingerOnPopup)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: PopupFrameKey.self,
                                       value: proxy.frame(in: .named(coordSpaceName)))
            }
        )
        .onPreferenceChange(PopupFrameKey.self) { frameUpdate($0) }
    }
}

private struct PopupFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}
