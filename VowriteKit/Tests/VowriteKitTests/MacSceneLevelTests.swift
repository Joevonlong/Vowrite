import XCTest
@testable import VowriteKit

final class MacSceneLevelTests: XCTestCase {
    private let store = UserDefaults(suiteName: UUID().uuidString)!

    private var custom: Mode {
        Mode(id: UUID(), name: "Custom", icon: "mic", isBuiltin: false,
             sttModel: "speech", language: "de", polishEnabled: true, polishModel: "model",
             systemPrompt: "  Use {clipboard}\n{text}  ", userPrompt: "{selected}\n",
             temperature: 0.37, autoPaste: false, outputStyleId: UUID(), shortcutIndex: 4)
    }

    private func roundTrip(_ mode: Mode) throws -> Mode {
        try JSONDecoder().decode(Mode.self, from: JSONEncoder().encode(mode))
    }

    // Contract of the pre-level desktop initializer, including inactive fields.
    private func assertLegacy(_ mode: Mode, expected: Mode) {
        let config = ModeConfig(from: mode, mobile: false, store: store)
        XCTAssertEqual(config.polishEnabled, expected.polishEnabled)
        XCTAssertEqual(config.polishModel, expected.polishModel)
        XCTAssertEqual(config.sttModel, expected.sttModel)
        XCTAssertEqual(config.language, expected.language)
        XCTAssertEqual(Array(config.systemPrompt.utf8), Array(expected.systemPrompt.utf8))
        XCTAssertEqual(Array(config.userPrompt.utf8), Array(expected.userPrompt.utf8))
        XCTAssertEqual(config.temperature, expected.temperature)
        XCTAssertEqual(config.autoPaste, expected.autoPaste)
        XCTAssertEqual(config.modeName, expected.name)
        XCTAssertEqual(config.outputStyleId, expected.outputStyleId)
        XCTAssertEqual(config.isTranslation, expected.isTranslation)
        XCTAssertEqual(config.targetLanguage, expected.targetLanguage)
        XCTAssertFalse(config.usesSceneRules)
        XCTAssertEqual(config.expandsVariables, !expected.isTranslation)
    }

    func testUpgradeAndMetadataEditsKeepLegacyContract() throws {
        XCTAssertEqual(Mode.legacyModes.count, 8)
        var disabled = custom
        disabled.polishEnabled = false
        var imported = custom
        imported.polishLevel = .rewrite
        for original in Mode.legacyModes + [custom, disabled, imported] {
            var saved = try roundTrip(original)
            assertLegacy(saved, expected: original)
            var renamed = original
            renamed.name = "Renamed"
            saved.name = renamed.name
            assertLegacy(try roundTrip(saved), expected: renamed)
            saved.icon = "heart"
            saved.shortcutIndex = 8
            assertLegacy(try roundTrip(saved), expected: renamed)
        }
    }

    func testExplicitDesktopChoiceUsesLevelAndKeepsInstructions() throws {
        for level in PolishLevel.allCases {
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(custom)) as? [String: Any])
            json["macPolishLevel"] = level.rawValue
            json["polishEnabled"] = level != .raw
            let mode = try JSONDecoder().decode(Mode.self, from: JSONSerialization.data(withJSONObject: json))
            let config = ModeConfig(from: mode, mobile: false, store: store)
            XCTAssertEqual(config.polishEnabled, level != .raw)
            XCTAssertEqual(config.usesSceneRules, level != .raw)
            XCTAssertFalse(config.expandsVariables)
            XCTAssertEqual(config.temperature, 0.37)
            XCTAssertEqual(mode.systemPrompt, custom.systemPrompt)
            XCTAssertEqual(mode.userPrompt, custom.userPrompt)
            if level == .raw {
                XCTAssertEqual(config.systemPrompt, "")
                XCTAssertEqual(config.userPrompt, "")
            } else {
                XCTAssertTrue(config.systemPrompt.hasPrefix(level.instruction))
                XCTAssertTrue(config.systemPrompt.contains(custom.systemPrompt))
                XCTAssertTrue(config.systemPrompt.contains(custom.userPrompt))
                XCTAssertEqual(config.userPrompt, ScenePrompt.closing)
            }
        }
    }

    func testChoosingSmoothForTheFirstTimeStopsExpandingBothPrompts() throws {
        var mode = custom
        let context = PromptContext(selectedText: "selection", clipboardText: "clipboard value")
        func message(_ mode: Mode) -> String {
            SpeculativePolish.messages(for: ModeConfig(from: mode, mobile: false, store: store),
                                       transcript: "speech", context: context).system
        }
        XCTAssertTrue(mode.hasMacTemplateVariables)
        let original = message(mode)
        XCTAssertTrue(original.contains("Use clipboard value\nspeech"))
        XCTAssertTrue(original.contains("selection"))
        mode.selectMacLevel(.smooth)
        XCTAssertTrue(mode.hasMacTemplateVariables)
        let updated = message(try roundTrip(mode))
        XCTAssertTrue(updated.hasPrefix(ScenePrompt.rules))
        XCTAssertTrue(updated.contains("LEVEL: standard"))
        XCTAssertTrue(updated.contains(mode.systemPrompt))
        XCTAssertTrue(updated.contains(mode.userPrompt))
        XCTAssertFalse(updated.contains("clipboard value"))
        mode = try roundTrip(mode)
        mode.restoreMacWritingStyle(opened: mode)
        XCTAssertEqual(message(try roundTrip(mode)), original)
        mode.systemPrompt = ""
        XCTAssertTrue(mode.hasMacTemplateVariables)
        mode.userPrompt = ""
        XCTAssertFalse(mode.hasMacTemplateVariables)
    }

    func testRestoreSavedLevelOrUndoUnsavedChoice() throws {
        for original in Mode.legacyModes + [custom] where !original.isTranslation {
            var mode = original
            mode.selectMacLevel(.rewrite)
            mode.restoreMacWritingStyle(opened: original)
            XCTAssertEqual(mode, original)
            var expected = original
            expected.polishEnabled = true
            mode.selectMacLevel(.raw)
            mode = try roundTrip(mode)
            mode.restoreMacWritingStyle(opened: mode)
            XCTAssertNil(mode.macPolishLevel)
            assertLegacy(try roundTrip(mode), expected: expected)
        }
    }

    func testSelectionSurvivesSavingAndDoesNotMutateMobileLevel() throws {
        var mode = custom
        mode.polishLevel = .light
        for level in PolishLevel.allCases {
            mode.selectMacLevel(level)
            mode = try roundTrip(mode)
            XCTAssertEqual(mode.macPolishLevel, level)
            XCTAssertEqual(mode.polishEnabled, level != .raw)
            XCTAssertEqual(mode.polishLevel, .light)
            XCTAssertEqual(mode.systemPrompt, custom.systemPrompt)
            XCTAssertEqual(mode.userPrompt, custom.userPrompt)
            if level != .raw {
                let mobile = ModeConfig(from: mode, mobile: true, store: store)
                XCTAssertTrue(mobile.systemPrompt.hasPrefix("LEVEL: light"))
            }
        }
    }

    func testTranslationIgnoresDesktopChoice() throws {
        var mode = custom
        mode.selectMacLevel(.rewrite)
        mode.isTranslation = true
        mode.targetLanguage = "en"
        let original = mode
        mode.selectMacLevel(.raw)
        XCTAssertEqual(mode, original)
        XCTAssertFalse(mode.hasMacTemplateVariables)
        let copy = try roundTrip(mode.macCopy(name: "Copy"))
        XCTAssertTrue(copy.isTranslation)
        XCTAssertEqual(copy.macPolishLevel, .rewrite)
        XCTAssertNotEqual(copy.id, mode.id)
        assertLegacy(try roundTrip(mode), expected: original)
    }
}
