import CryptoKit
import Foundation

public enum PolishLevel: String, Codable, CaseIterable, Sendable {
    case raw, light, smooth, rewrite

    public var title: String {
        switch self {
        case .raw: "原样"
        case .light: "轻清理"
        case .smooth: "通顺"
        case .rewrite: "改写"
        }
    }

    static func read(from store: UserDefaults) -> Self {
        if let value = store.string(forKey: StorageKeys.polishLevel), let level = Self(rawValue: value) {
            return level
        }
        let selected = store.string(forKey: StorageKeys.vowriteCurrentModeId).flatMap(UUID.init(uuidString:))
            ?? Mode.legacyModes[1].id
        guard let mic = Mode.legacyModes.prefix(2).first(where: { $0.id == selected }) else { return .smooth }
        if let data = store.data(forKey: StorageKeys.vowriteModes),
           let saved = try? JSONDecoder().decode([Mode].self, from: data),
           let mode = saved.first(where: { $0.id == selected }) {
            return mode.polishEnabled ? .smooth : .raw
        }
        return mic.polishEnabled ? .smooth : .raw
    }

    func save(to store: UserDefaults) {
        store.set(rawValue, forKey: StorageKeys.polishLevel)
    }
}

public enum WritingScene: String, CaseIterable, Sendable {
    case x, message, email, ai, notes

    public var title: String {
        switch self {
        case .x: "X 推文"
        case .message: "消息"
        case .email: "邮件"
        case .ai: "给 AI 写指令"
        case .notes: "笔记"
        }
    }

    public var summary: String {
        switch self {
        case .x: "一条能直接发的推文"
        case .message: "微信、WhatsApp 那种短消息"
        case .email: "有称呼、正文、结尾，不编名字"
        case .ai: "把口述整理成清楚的提示词，不替 AI 回答"
        case .notes: "一条一个要点"
        }
    }

    public var keyboardTitle: String { self == .ai ? "AI 指令" : title }
    public var level: PolishLevel { self == .message ? .smooth : .rewrite }
    public var modeID: UUID {
        let suffix: String
        switch self {
        case .x: suffix = "09"
        case .message: suffix = "04"
        case .email: suffix = "03"
        case .ai: suffix = "10"
        case .notes: suffix = "05"
        }
        return UUID(uuidString: "00000000-0000-0000-0000-0000000000" + suffix)!
    }

    var mode: Mode {
        var mode = Mode.legacyModes.first { $0.id == modeID } ?? Mode(
            id: modeID, name: title, icon: self == .x ? "text.bubble" : "terminal",
            isBuiltin: true, sttModel: nil, language: nil, polishEnabled: true,
            polishModel: nil, systemPrompt: "", userPrompt: "", temperature: 0.3,
            autoPaste: true, outputStyleId: nil, shortcutIndex: nil
        )
        mode.name = title
        mode.systemPrompt = prompt
        mode.polishLevel = level
        mode.outputStyleId = nil
        return mode
    }
}

extension Mode {
    public var writingScene: WritingScene? {
        isBuiltin ? WritingScene.allCases.first { $0.modeID == id } : nil
    }

    public static func customScene(name: String, prompt: String, level: PolishLevel = .smooth) -> Mode? {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let instructions = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 12, !instructions.isEmpty, instructions.count <= 500,
              level != .raw else { return nil }
        var mode = Mode(
            id: UUID(), name: title, icon: "pencil", isBuiltin: false,
            sttModel: nil, language: nil, polishEnabled: true, polishModel: nil,
            systemPrompt: instructions, userPrompt: "", temperature: 0.3,
            autoPaste: true, outputStyleId: nil, shortcutIndex: nil
        )
        mode.polishLevel = level
        return mode
    }

    static let mobileModes: [Mode] = {
        var clean = legacyModes[1]
        clean.systemPrompt = ""
        return [legacyModes[0], clean] + WritingScene.allCases.map(\.mode) + legacyModes.suffix(3)
    }()

    // Clean before and at 3782e80, Note before 3782e80. Match only the original ID and exact bytes.
    private func matchesDefault(_ original: Mode) -> Bool {
        if systemPrompt == original.systemPrompt { return true }
        let digest = SHA256.hash(data: Data(systemPrompt.utf8)).map { String(format: "%02x", $0) }.joined()
        switch id {
        case Self.legacyModes[1].id:
            return systemPrompt.isEmpty || digest == "5163f3930d92d892e3a364e568ae8b5b486de573a20790c6c7beba867d8d9ed7"
        case WritingScene.notes.modeID:
            return digest == "833a7802f10403900914e5333446d296a40b05c79c34ebd9b8341c45955f93a1"
        default: return false
        }
    }

    // Caller holds the same cross-process lock as other mode writers.
    static func migrateScenes(in store: UserDefaults) {
        store.synchronize() // A false result does not mean the stored values are unavailable.
        if store.object(forKey: StorageKeys.polishLevel) == nil {
            PolishLevel.read(from: store).save(to: store)
        }
        let migrated = store.bool(forKey: StorageKeys.scenesMigrated)
        if let data = store.data(forKey: StorageKeys.vowriteModes) {
            guard var modes = try? JSONDecoder().decode([Mode].self, from: data) else { return }
            var changed = false
            for i in modes.indices {
                let mode = modes[i]
                if mode.writingScene == .x, !mode.isTranslation,
                   mode.systemPrompt.utf8.elementsEqual(WritingScene.originalXPrompt.utf8) {
                    modes[i].systemPrompt = WritingScene.x.prompt
                    changed = true
                }
                guard !migrated, mode.isBuiltin, !mode.isTranslation,
                      let old = legacyModes.first(where: { $0.id == mode.id }),
                      let new = mobileModes.first(where: { $0.id == mode.id }),
                      mode.matchesDefault(old), mode.userPrompt == old.userPrompt,
                      mode.polishLevel == nil else { continue }
                if mode.name == old.name { modes[i].name = new.name }
                if mode.outputStyleId == old.outputStyleId { modes[i].outputStyleId = new.outputStyleId }
                modes[i].systemPrompt = new.systemPrompt
                modes[i].polishLevel = new.polishLevel
            }
            guard !migrated || changed else { return }
            guard let encoded = try? JSONEncoder().encode(modes) else { return }
            store.set(encoded, forKey: StorageKeys.vowriteModes)
        }
        if !migrated { store.set(true, forKey: StorageKeys.scenesMigrated) }
    }
}
