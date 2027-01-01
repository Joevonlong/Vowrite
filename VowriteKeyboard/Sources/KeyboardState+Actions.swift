import SwiftUI
import VowriteKit

extension KeyboardState {
    /// What the voice panel shows. The recording itself is driven by `viewState`.
    enum Stage { case ready, preparing, listening, working }
    var stage: Stage {
        if viewState == .processing || isStopping { return .working }
        if viewState == .recording { return .listening }
        return isPreparing ? .preparing : .ready
    }

    enum ViewState: Equatable {
        case idle, recording, processing, error(String)
        /// Non-blocking notice after ordinary dictation fell back to the transcript.
        case warning(String)
        /// Ended for a reason the user did not ask for. Stays until dismissed or the next recording.
        case stopped(RecordingStop)
        /// The text is ready, but only the user can confirm that this is the right field.
        case awaitingInsert
        case noFullAccess, noAPIKey, noMicAccess, bgServiceNotRunning
    }

    enum InputMode: Equatable { case voice, keyboard }
    enum KeyboardLayout: Equatable { case letters, numbers, symbols }
    enum ShiftMode: Equatable { case off, shift, capsLock }

    func dismissStop() {
        _ = RecordingStop.takeRecent(in: VowriteStorage.defaults)
        reloadConfiguration()
    }

    func switchMode(to mode: Mode) {
        ModeManager.shared.select(mode)
        syncMode()
    }

    func changeLevel(_ level: PolishLevel) {
        ModeManager.shared.changeMicLevel(level)
        syncMode()
    }

    func syncMode() {
        currentMode = ModeManager.shared.currentMode
        aiEnabled = currentMode.polishEnabled
        if let styleId = currentMode.outputStyleId {
            currentStyleName = styles.first { $0.id == styleId }?.name ?? "None"
        } else {
            currentStyleName = "None"
        }
    }

    func selectStyle(_ style: OutputStyle) {
        currentStyleName = style.name
    }

    func toggleAI() {
        aiEnabled.toggle()
    }

    // MARK: - Translation target

    /// The mode the next translation uses. See `RecordingRequest.start`.
    var translation: Mode? {
        currentMode.isTranslation ? currentMode : modes.first { $0.isTranslation }
    }
    var targetLanguage: SupportedLanguage {
        translation?.targetLanguage.flatMap { SupportedLanguage(rawValue: $0) } ?? .en
    }

    var orderedTargets: [SupportedLanguage] {
        KeyboardTranslationTargets.all(current: targetLanguage, in: VowriteStorage.defaults)
    }

    var recentTargets: [SupportedLanguage] {
        Array(KeyboardTranslationTargets.ordered(current: targetLanguage, in: VowriteStorage.defaults).prefix(3))
    }

    /// Same place as the app's setting. It applies from the next recording on.
    func setTarget(_ language: SupportedLanguage) {
        let manager = ModeManager.shared
        manager.reload() // Do not write back what the app changed meanwhile.
        guard let id = translation?.id, var mode = manager.modes.first(where: { $0.id == id }) else { return }
        let previous = mode.targetLanguage.flatMap(SupportedLanguage.init(rawValue:)) ?? .en
        mode.targetLanguage = language.rawValue
        manager.updateMode(mode)
        modes = manager.modes
        if currentMode.id == id { currentMode = mode }
        KeyboardTranslationTargets.switched(from: previous, to: language, in: VowriteStorage.defaults)
    }

    // MARK: - Keyboard actions

    func advanceToNextKeyboard() {
        inputViewController?.advanceToNextInputMode()
    }

    /// Returns the UIInputViewController for UIKit globe button integration
    var viewController: UIInputViewController? {
        inputViewController
    }

    func insertSpace() {
        inputViewController?.textDocumentProxy.insertText(" ")
    }

    func insertReturn() {
        inputViewController?.textDocumentProxy.insertText("\n")
    }

    func deleteBackward() {
        inputViewController?.textDocumentProxy.deleteBackward()
    }

    // MARK: - F-067 Bulk Delete

    /// Tier of the long-press delete popup. Selected based on how long the
    /// finger has rested on the popup before the user lifts.
    enum BulkDeleteTier: Equatable {
        case word, line, paragraph, all

        static func from(elapsed: TimeInterval) -> BulkDeleteTier {
            switch elapsed {
            case ..<0.5:  return .word
            case ..<1.3:  return .line
            case ..<2.5:  return .paragraph
            default:      return .all
            }
        }

        var label: String {
            switch self {
            case .word:      return "删除单词"
            case .line:      return "删除整行"
            case .paragraph: return "删除整段"
            case .all:       return "删除全部"
            }
        }
    }

    /// Delete the chunk of text that corresponds to `tier`, computed by
    /// rewinding through `documentContextBeforeInput`. Each step calls
    /// `deleteBackward()`, which removes one user-perceived character
    /// (grapheme cluster) per call.
    func bulkDelete(tier: BulkDeleteTier) {
        guard let proxy = inputViewController?.textDocumentProxy,
              let context = proxy.documentContextBeforeInput,
              !context.isEmpty
        else { return }

        let count: Int
        switch tier {
        case .word:      count = Self.charsToDeleteForWord(in: context)
        case .line:      count = Self.charsToDeleteForLine(in: context)
        case .paragraph: count = Self.charsToDeleteForParagraph(in: context)
        case .all:       count = context.count
        }

        guard count > 0 else { return }
        for _ in 0..<count {
            proxy.deleteBackward()
        }
    }

    /// Word: skip trailing whitespace from the cursor, then walk back until
    /// the next whitespace or punctuation. CJK text (no spaces) collapses to
    /// "delete back to the previous punctuation" — typically a sentence,
    /// which is still a sensible smallest tier.
    static func charsToDeleteForWord(in text: String) -> Int {
        var idx = text.endIndex
        // Skip trailing whitespace.
        while idx > text.startIndex {
            let prev = text.index(before: idx)
            if text[prev].isWhitespace { idx = prev } else { break }
        }
        // Walk back the word body.
        while idx > text.startIndex {
            let prev = text.index(before: idx)
            let c = text[prev]
            if c.isWhitespace || c.isPunctuation { break }
            idx = prev
        }
        let count = text.distance(from: idx, to: text.endIndex)
        return max(count, 1)
    }

    /// Line: rewind to the position just after the previous `\n`, or the
    /// start of context if none.
    static func charsToDeleteForLine(in text: String) -> Int {
        if let nl = text.lastIndex(of: "\n") {
            return text.distance(from: text.index(after: nl), to: text.endIndex)
        }
        return text.count
    }

    /// Paragraph: rewind to just after the previous `\n\n`, or the start of
    /// context if none.
    static func charsToDeleteForParagraph(in text: String) -> Int {
        if let range = text.range(of: "\n\n", options: .backwards) {
            return text.distance(from: range.upperBound, to: text.endIndex)
        }
        return text.count
    }

    func insertText(_ text: String) {
        inputViewController?.textDocumentProxy.insertText(text)
    }

    func typeLetter(_ char: String) {
        let output = keyboardShift == .off ? char.lowercased() : char.uppercased()
        insertText(output)
        if keyboardShift == .shift { keyboardShift = .off }
    }

    func dismissKeyboard() {
        inputViewController?.dismissKeyboard()
    }

    // MARK: - Container App Deep Link

    /// Open the container app via URL scheme.
    /// Used as a fallback when the `Link`-based approach isn't available
    /// (e.g., StatusBanner action buttons, edge cases in startRecording).
    func openContainerApp(path: String = "activate") {
        guard let url = URL(string: "vowrite://\(path)") else { return }

        // Primary: SwiftUI openURL action (works on iOS 18+)
        if let openURL = openURLAction {
            openURL(url)
            return
        }

        // Fallback: responder chain (works on iOS ≤17)
        let selector = NSSelectorFromString("openURL:")
        var responder: UIResponder? = inputViewController
        while let r = responder {
            if r.responds(to: selector) {
                r.perform(selector, with: url)
                return
            }
            responder = r.next
        }
    }
}
