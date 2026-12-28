import XCTest
@testable import VowriteKit

final class PencilTests: XCTestCase {
    func testOnlyReleaseOverVisibleSceneCommits() {
        let id = UUID(), other = UUID()
        let frames = [id: CGRect(x: 0, y: -12, width: 90, height: 44),
                      other: CGRect(x: 96, y: 38, width: 90, height: 44)]
        let viewport = CGRect(x: 0, y: 0, width: 190, height: 78)
        func release(_ seconds: Double, _ x: CGFloat, _ y: CGFloat) -> Pencil.Release {
            Pencil.release(elapsed: seconds, point: CGPoint(x: x, y: y), frames: frames, viewport: viewport)
        }
        XCTAssertEqual(release(0.349, 10, 10), .record)
        XCTAssertEqual(release(0.35, 10, 10), .choose(id))
        XCTAssertEqual(release(1, 120, 45), .choose(other))
        for (x, y) in [(0, -1), (93, 10), (110, 80), (20, 200), (0, 250)] {
            XCTAssertEqual(release(1, CGFloat(x), CGFloat(y)), .panel)
        }
    }

    func testKeyboardWidths() {
        XCTAssertNil(KeyboardColumns.widths(for: 599.99))
        XCTAssertEqual(KeyboardColumns.widths(for: 600)?.side, 200)
        XCTAssertEqual(Pencil.columns(width: 243), 2)
        XCTAssertEqual(Pencil.columns(width: 320), 3)
        XCTAssertEqual(Pencil.columns(width: 410), 3)
    }

    @MainActor func testPencilSurvivesMicChangesAndReload() throws {
        let suite = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let manager = ModeManager(store: store, mobile: true)
        XCTAssertEqual(manager.pencilScene.writingScene, .message)
        XCTAssertEqual(manager.pencilScenes.map(\.writingScene), WritingScene.allCases)
        var custom = try XCTUnwrap(Mode.customScene(name: "Mine", prompt: "brief"))
        manager.addMode(custom)
        manager.select(custom)
        for level in PolishLevel.allCases {
            manager.changeMicLevel(level)
            let reader = ModeManager(store: store, mobile: true)
            XCTAssertEqual(reader.pencilScene, custom)
            XCTAssertEqual(reader.dictationMode.polishLevel, level)
            XCTAssertEqual(reader.dictationMode.polishEnabled, level != .raw)
        }
        custom.name = "Renamed"
        manager.updateMode(custom)
        XCTAssertEqual(manager.pencilScene.name, "Renamed")
        manager.deleteMode(custom)
        XCTAssertEqual(manager.pencilScene.writingScene, .message)
        var email = WritingScene.email.mode
        email.name = "Mail"
        manager.updateMode(email)
        XCTAssertEqual(manager.pencilScenes[2].sceneTitle(chinese: true), "Mail")
        manager.resetBuiltinMode(email)
        XCTAssertEqual(manager.pencilScenes[2].sceneTitle(chinese: false), "Email")
    }

    func testLimitsAndLabels() {
        let name = String(repeating: "字", count: 12), prompt = String(repeating: "a", count: 500)
        XCTAssertNotNil(Mode.customScene(name: name, prompt: prompt))
        XCTAssertNil(Mode.customScene(name: name + "a", prompt: prompt))
        XCTAssertNil(Mode.customScene(name: name, prompt: prompt + "a"))
        XCTAssertNil(Mode.customScene(name: name, prompt: prompt, level: .raw))
        XCTAssertEqual(WritingScene.ai.mode.sceneTitle(chinese: true, keyboard: true), "AI 指令")
        XCTAssertEqual(WritingScene.ai.mode.sceneTitle(chinese: false), "Prompt for AI")
    }
}

extension PencilTests {
    func testDisabledPolishStaysRawUntilAnExplicitChoice() throws {
        var custom = try XCTUnwrap(Mode.customScene(name: "Mine", prompt: "{clipboard}"))
        custom.polishLevel = nil
        for var scene in [WritingScene.email.mode, custom] {
            scene.polishEnabled = false
            XCTAssertEqual(scene.sceneLevel, .raw)
            let saved = scene.editingScene(name: "Renamed", instructions: scene.editableInstructions,
                                           level: scene.sceneLevel, icon: "star")
            XCTAssertFalse(saved.polishEnabled)
            XCTAssertEqual(saved.polishLevel, scene.polishLevel)
            XCTAssertEqual(saved.sceneLevel, .raw)
            XCTAssertEqual(saved.losesVariables(level: .smooth, instructions: saved.editableInstructions), !scene.isBuiltin)
            for level in [PolishLevel.light, .smooth, .rewrite] {
                let enabled = saved.editingScene(name: saved.name, instructions: saved.editableInstructions,
                                                 level: level, icon: saved.icon)
                XCTAssertTrue(enabled.polishEnabled)
                XCTAssertEqual(enabled.polishLevel, level)
                XCTAssertEqual(enabled.sceneLevel, level)
            }
        }
    }

    @MainActor func testLegacySceneUpgradeRenameAndDelete() throws {
        let suite = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        var old = try XCTUnwrap(Mode.customScene(name: "Old", prompt: "Read {clipboard}"))
        old.polishLevel = nil
        store.set(try JSONEncoder().encode([old]), forKey: StorageKeys.vowriteModes)
        Mode.migrateScenes(in: store)
        let manager = ModeManager(store: store, mobile: true)
        let loaded = try XCTUnwrap(manager.pencilScenes.first { $0.id == old.id })
        XCTAssertEqual(loaded.sceneLevel, .smooth)
        let saved = loaded.editingScene(name: "New", instructions: loaded.editableInstructions, level: .smooth, icon: old.icon)
        manager.updateMode(saved)
        manager.reload()
        XCTAssertEqual(manager.pencilScenes.last?.name, "New")
        XCTAssertNil(saved.polishLevel)
        XCTAssertTrue(ModeConfig(from: saved, mobile: true, store: store).expandsVariables)
        XCTAssertFalse(saved.losesVariables(level: .smooth, instructions: saved.systemPrompt))
        XCTAssertTrue(saved.losesVariables(level: .rewrite, instructions: saved.systemPrompt))
        let converted = saved.editingScene(name: "New", instructions: saved.systemPrompt, level: .rewrite, icon: old.icon)
        XCTAssertFalse(ModeConfig(from: converted, mobile: true, store: store).expandsVariables)
        manager.deleteMode(saved)
        XCTAssertFalse(manager.pencilScenes.contains { $0.id == old.id })
    }

    @MainActor func testFactoryAdditionsAndLegacyOverrides() throws {
        let suite = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let manager = ModeManager(store: store, mobile: true)
        let email = WritingScene.email.mode
        XCTAssertEqual(email.editableInstructions, "")
        let edited = email.editingScene(name: "Mail", instructions: "Sign Joe", level: .light, icon: email.icon)
        XCTAssertEqual(edited.systemPrompt, email.systemPrompt)
        XCTAssertEqual(edited.editableInstructions, "Sign Joe")
        let prompt = ModeConfig(from: edited, mobile: true, store: store).systemPrompt
        XCTAssertTrue(prompt.contains(email.systemPrompt))
        XCTAssertTrue(prompt.contains("Sign Joe"))
        manager.updateMode(edited)
        manager.resetBuiltinMode(edited)
        XCTAssertEqual(manager.scenes.first { $0.id == email.id }, email)
        var legacy = email
        legacy.systemPrompt = "Custom email"
        XCTAssertEqual(legacy.editableInstructions, "Custom email")
        let renamed = legacy.editingScene(name: "Old", instructions: legacy.editableInstructions, level: .rewrite, icon: email.icon)
        XCTAssertEqual(renamed.systemPrompt, "Custom email")
    }

    @MainActor func testRetryResolvesCurrentSelection() throws {
        let suite = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let manager = ModeManager(store: store, mobile: true)
        var translate = try XCTUnwrap(manager.modes.first { $0.isTranslation })
        let routes: [Pencil.Route] = [.mic, .pencil, .translation]
        for (level, scene, language) in [(PolishLevel.light, WritingScene.email, "de"), (.raw, .notes, "en")] {
            manager.select(scene.mode)
            manager.changeMicLevel(level)
            translate.targetLanguage = language
            let choices = routes.map { $0.resolve(manager, translation: translate) }
            XCTAssertEqual(choices[0].polishLevel, level)
            XCTAssertEqual(choices[1].writingScene, scene)
            XCTAssertEqual(choices[2].targetLanguage, language)
        }
    }

    func testPendingTextBlocksCustomizeAndFastSlideCancels() {
        XCTAssertFalse(Pencil.canCustomize(awaitingInsert: true))
        XCTAssertTrue(Pencil.canCustomize(awaitingInsert: false))
        for travel: CGFloat in [0, 16, 16.01, 100] {
            XCTAssertEqual(Pencil.release(elapsed: 0.34, point: .zero, frames: [:], viewport: .zero, travel: travel),
                           travel > 16 ? .cancel : .record)
        }
    }
}
