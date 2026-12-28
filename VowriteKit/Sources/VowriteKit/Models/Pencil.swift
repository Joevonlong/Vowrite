import Foundation

public enum Pencil {
    public static let delay = 0.35
    public enum Release: Equatable { case record, cancel, panel, choose(UUID) }
    public enum Route {
        case mic, pencil, translation

        @MainActor public func resolve(_ manager: ModeManager, translation: Mode?) -> Mode {
            switch self {
            case .mic: return manager.dictationMode
            case .pencil: return manager.pencilScene
            case .translation: return translation ?? manager.currentMode
            }
        }
    }

    public static func canCustomize(awaitingInsert: Bool) -> Bool { !awaitingInsert }

    /// Only scene cells supply frames. Scrolled-out cells must not steal a release over the levels.
    public static func release(elapsed: TimeInterval, point: CGPoint, frames: [UUID: CGRect],
                               viewport: CGRect, travel: CGFloat = 0) -> Release {
        guard elapsed >= delay else { return travel > 16 ? .cancel : .record }
        guard viewport.contains(point), let id = frames.first(where: { $0.value.contains(point) })?.key
        else { return .panel }
        return .choose(id)
    }

    public static func columns(width: CGFloat) -> Int { width < 300 ? 2 : 3 }
}

extension ModeManager {
    public var pencilScenes: [Mode] {
        scenes + modes.filter { !$0.isBuiltin && !$0.isTranslation && $0.polishLevel != .raw }
    }

    public var pencilScene: Mode {
        pencilScenes.first { $0.id == currentModeId }
            ?? scenes.first { $0.writingScene == .message } ?? WritingScene.message.mode
    }

    /// The keyboard has two independent keys. Keep the saved scene while changing the mic default.
    public func changeMicLevel(_ level: PolishLevel) {
        let scene = pencilScene
        selectLevel(level)
        select(scene)
    }
}

extension PolishLevel {
    public func label(chinese: Bool) -> String {
        if chinese { return title }
        switch self {
        case .raw: return "As is"
        case .light: return "Light"
        case .smooth: return "Smooth"
        case .rewrite: return "Rewrite"
        }
    }
}

extension Mode {
    public var sceneLevel: PolishLevel { polishEnabled ? (polishLevel ?? writingScene?.level ?? .smooth) : .raw }

    public var usesFactoryPrompt: Bool {
        guard let scene = writingScene else { return false }
        return systemPrompt == scene.prompt || (scene == .x && !isTranslation && systemPrompt.utf8.elementsEqual(WritingScene.originalXPrompt.utf8))
    }

    public var editableInstructions: String { usesFactoryPrompt ? userPrompt : systemPrompt }

    public func losesVariables(level: PolishLevel, instructions: String) -> Bool {
        guard polishLevel == nil, level != sceneLevel else { return false }
        let retained = usesFactoryPrompt ? systemPrompt : userPrompt
        return ["{clipboard}", "{text}", "{selected}"].contains { instructions.contains($0) || retained.contains($0) }
    }

    public func editingScene(name: String, instructions: String, level: PolishLevel, icon: String) -> Mode {
        var result = self
        result.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        result.icon = icon
        if level != sceneLevel {
            result.polishLevel = level
            result.polishEnabled = true
        }
        if instructions != editableInstructions {
            let prompt = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
            if usesFactoryPrompt { result.userPrompt = prompt } else { result.systemPrompt = prompt }
        }
        return result
    }

    public func sceneTitle(chinese: Bool, keyboard: Bool = false) -> String {
        guard let scene = writingScene, name == scene.title else { return name }
        if chinese { return keyboard ? scene.keyboardTitle : scene.title }
        switch scene {
        case .x: return "X post"
        case .message: return "Message"
        case .email: return "Email"
        case .ai: return keyboard ? "AI prompt" : "Prompt for AI"
        case .notes: return "Notes"
        }
    }
}
