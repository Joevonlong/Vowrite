#if HISTORY_UI
import XCTest
@MainActor final class HistoryInteractions: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "com.vowrite.historyProbe")
    func open(_ screen: String) {
        continueAfterFailure = false
        app.launchEnvironment["SCREEN"] = screen
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
    }
    func testSearch() {
        open("history")
        let field = app.textFields.firstMatch; field.tap()
        field.typeText("train")
        XCTAssertTrue(app.staticTexts["找到 1 条"].waitForExistence(timeout: 3))
        field.typeText("\n")
        XCTAssertEqual(field.value as? String, "train")
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        XCTAssertTrue(app.staticTexts["找到 1 条"].exists)
    }
    func testWord() {
        open("words")
        let count = app.cells.count
        app.buttons["SwiftUI"].tap()
        XCTAssertTrue(app.navigationBars["改这个词"].waitForExistence(timeout: 3))
        app.textFields["词"].tap(); app.textFields["词"].typeText("X")
        let edited = app.textFields["词"].value as! String
        XCTAssertTrue(edited.contains("X"))
        app.buttons["保存"].tap()
        XCTAssertTrue(app.buttons[edited].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["SwiftUI"].exists)
        XCTAssertTrue(app.staticTexts["已保存"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.cells.count, count)
    }
    func testCompactSettings() {
        open("settings")
        let scenes = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '写作场景'")).firstMatch
        scenes.tap()
        XCTAssertTrue(app.buttons["新建场景"].waitForExistence(timeout: 3))
        app.swipeRight()
        XCTAssertTrue(scenes.waitForExistence(timeout: 3))
    }
    func testDetail() {
        open("insert")
        app.buttons.matching(NSPredicate(format: "label CONTAINS '周五'")).firstMatch.tap()
        app.buttons["Insert"].tap()
        XCTAssertFalse(app.navigationBars["记录"].waitForNonExistence(timeout: 1))
        app.buttons["删除这条"].tap()
        app.alerts.buttons["删除记录"].tap()
        XCTAssertTrue(app.staticTexts["3 条"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS '新增'")).firstMatch.exists)
    }

    #if DUO_UI
    // On the iOS 27.2 Duo runtime, have the host send the marked hinge and rotation
    // events with duo.sh. XCUIHinge isn't supported by that runtime.
    private func cycle(_ poses: [String] = ["closed", "open", "portrait", "landscape"], _ check: () -> Void) {
        for pose in poses {
            print("DUO_POSE \(pose)")
            let wide = pose == "open" || pose == "landscape"
            let changed = NSPredicate { _, _ in
                (self.app.windows.firstMatch.frame.width >= 840) == wide
            }
            expectation(for: changed, evaluatedWith: app)
            waitForExpectations(timeout: 25)
            check()
        }
    }

    func testDuoEntry() {
        open("history")
        let train = app.buttons.matching(NSPredicate(format: "label CONTAINS 'train'")).firstMatch
        train.tap()
        XCTAssertTrue(train.isSelected)
        cycle { XCTAssertTrue(self.app.staticTexts["请把这句话翻成英文"].waitForExistence(timeout: 4)) }
        app.buttons["删除这条"].tap()
        app.alerts.buttons["删除记录"].tap()
        XCTAssertTrue(app.staticTexts["周五给小林回电话"].waitForExistence(timeout: 4))
    }

    func testDuoFoldAfterDeletion() {
        open("history")
        button("The train").tap()
        XCTAssertTrue(app.staticTexts["请把这句话翻成英文"].waitForExistence(timeout: 4))
        app.buttons["删除这条"].tap()
        app.alerts.buttons["删除记录"].tap()
        let next = app.staticTexts["周五给小林回电话"]
        XCTAssertTrue(next.waitForExistence(timeout: 4))
        cycle(["closed", "open"]) {
            XCTAssertTrue(self.app.textFields.firstMatch.waitForExistence(timeout: 4))
            XCTAssertFalse(next.exists)
        }
    }

    func testDuoSearch() {
        open("history")
        let field = app.textFields.firstMatch
        field.tap()
        field.typeText("train\n")
        XCTAssertTrue(app.staticTexts["请把这句话翻成英文"].waitForExistence(timeout: 4))
        cycle {
            XCTAssertTrue(field.waitForExistence(timeout: 4))
            XCTAssertEqual(field.value as? String, "train")
            if self.app.windows.firstMatch.frame.width >= 840 {
                XCTAssertTrue(self.app.staticTexts["请把这句话翻成英文"].waitForExistence(timeout: 4))
            } else {
                XCTAssertFalse(self.app.staticTexts["请把这句话翻成英文"].exists)
            }
        }
        field.tap()
        field.typeText("xyz")
        XCTAssertTrue(app.staticTexts["没有找到"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["请把这句话翻成英文"].exists)
    }

    private func button(_ prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    func testDuoAutomatic() {
        open("history")
        XCTAssertTrue(app.staticTexts["下午三点讨论设计"].waitForExistence(timeout: 4))
        cycle {
            XCTAssertTrue(self.app.textFields.firstMatch.waitForExistence(timeout: 4))
        }
        button("The train").tap()
        app.buttons["选择"].firstMatch.tap()
        button("周五").tap()
        cycle {
            XCTAssertTrue(self.app.buttons["完成"].firstMatch.waitForExistence(timeout: 4))
            XCTAssertTrue(self.button("周五").isSelected)
        }
    }

    func testDuoLast() {
        open("history")
        button("记得带伞").tap()
        app.buttons["删除这条"].tap()
        app.alerts.buttons["删除记录"].tap()
        XCTAssertTrue(app.staticTexts["周五给小林回电话"].waitForExistence(timeout: 4))
        app.buttons["选择"].firstMatch.tap()
        button("周五").tap()
        button("The train").tap()
        app.buttons["删除"].firstMatch.tap()
        app.alerts.buttons["删除记录"].tap()
        XCTAssertTrue(app.staticTexts["下午三点讨论设计"].waitForExistence(timeout: 4))
    }

    func testDuoPreferences() {
        open("settings")
        button("写作偏好").tap()
        let field = app.textFields["写作偏好"].firstMatch
        field.tap()
        field.typeText("Draft")
        button("写作场景").tap()
        button("写作偏好").tap()
        XCTAssertEqual(field.value as? String, "Draft")
        XCTAssertFalse(app.buttons["返回"].exists)
        app.buttons["保存偏好"].firstMatch.tap()
        XCTAssertTrue(button("写作偏好").label.contains("已填写"))
    }

    func testDuoPlan() {
        open("provider")
        button("OpenAI").tap()
        XCTAssertTrue(button("模型和密钥").label.contains("OpenAI"))
    }

    func testDuoSceneCount() {
        open("scenes")
        let scenes = button("写作场景")
        let before = scenes.label
        app.buttons["新建场景"].firstMatch.tap()
        for label in ["名称", "想写成什么样"] {
            let field = app.textFields[label].firstMatch
            field.tap()
            field.typeText("Sample")
        }
        app.buttons["完成"].firstMatch.tap()
        XCTAssertTrue(button("Sample").waitForExistence(timeout: 4))
        XCTAssertNotEqual(scenes.label, before)
    }

    func testDuoKey() {
        open("provider")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '填密钥'")).firstMatch.tap()
        let field = app.secureTextFields.firstMatch
        field.tap()
        field.typeText("draft")
        let masked = field.value as? String
        XCTAssertEqual(masked?.count, 5)
        cycle { XCTAssertEqual(field.value as? String, masked) }
    }

    func testDuoScene() {
        open("provider")
        let scenes = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '写作场景'")).firstMatch
        scenes.tap()
        XCTAssertTrue(scenes.isSelected)
        app.buttons["新建场景"].firstMatch.tap()
        let field = app.textFields["名称"].firstMatch
        field.tap()
        field.typeText("Draft")
        cycle { XCTAssertEqual(field.value as? String, "Draft") }
    }
    #endif
}
#elseif targetEnvironment(simulator)
import SwiftData
import SwiftUI
import VowriteKit
@testable import VowriteIOS
// Standalone arm64 simulator test. From repository root with U set to a disposable booted UDID:
// T=$(mktemp -d); P=$T/dd/Build/Products/Debug-iphonesimulator; A=$T/Probe.app
// xcodebuild -project VowriteIOS/VowriteIOS.xcodeproj -scheme VowriteIOS -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath "$T/dd" -disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGNING_ALLOWED=NO ARCHS=arm64 build
// mkdir "$A"; cp -R "$P/VowriteKit_VowriteKit.bundle" "$P/VowriteIOS.app/Info.plist" "$A/"; plutil -replace CFBundleIdentifier -string com.vowrite.historyProbe "$A/Info.plist"
// grep -v '/VowriteApp.o$' "$T/dd/Build/Intermediates.noindex/VowriteIOS.build/Debug-iphonesimulator/VowriteIOS.build/Objects-normal/arm64/VowriteIOS.LinkFileList" > "$T/objects"
// xcrun --sdk iphonesimulator swiftc -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" -target arm64-apple-ios17.0-simulator -module-name HistoryProbe -parse-as-library -I "$P" VowriteIOS/Tests/HistoryDictionaryTests.swift @"$T/objects" -o "$A/VowriteIOS"
// xcrun simctl install "$U" "$A"
// SIMCTL_CHILD_SCREEN=test SIMCTL_CHILD_NSUnbufferedIO=YES xcrun simctl launch --console --terminate-running-process "$U" com.vowrite.historyProbe
// Stop after HISTORY_TESTS_PASS. For measurements repeat with SCREEN=seed then SCREEN=bench, waiting for SEED_DONE and BENCH_DONE.
@main struct HistoryDictionaryTests: App {
    let app = AppState()
    let store: ModelContainer
    let screen = ProcessInfo.processInfo.environment["SCREEN"] ?? "history"
    @State var target: HistoryTarget?
    @State var settingsTarget: SettingsTarget?
    init() {
        store = try! ModelContainer(for: DictationRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = store.mainContext
        let examples = [("下午三点讨论设计", "下午三点讨论设计稿。"), ("请把这句话翻成英文", "The train leaves at noon."),
                        ("周五给小林回电话", "周五给小林回电话。"), ("记得带伞", "记得带伞。")]
        let time = Calendar.current.date(bySettingHour: 10, minute: 30, second: 30, of: Date())!
        for (i, pair) in examples.enumerated() {
            let item = DictationRecord(rawTranscript: pair.0, polishedText: pair.1, duration: 12, detectedLanguage: nil, wasTranslation: i == 1)
            item.createdAt = Calendar.current.date(byAdding: .day, value: -(i / 2), to: time)!.addingTimeInterval(Double(-i))
            if screen == "insert" && i == 2 { item.createdAt = time.addingTimeInterval(-2) }
            context.insert(item)
            if i == 0 && screen == "entry" { _target = State(initialValue: .entry(item.id)) }
        }
        try! context.save()
        if screen == "day" { _target = State(initialValue: .day(StatsSnapshot.day())) }
        if screen == "search" { _target = State(initialValue: .search("英文")) }
        if screen == "provider" { _settingsTarget = State(initialValue: .provider) }
        if screen == "scenes" { _settingsTarget = State(initialValue: .scenes) }
        VocabularyManager.shared.words = ["Vowrite", "林晓", "SwiftUI", "Nordlicht"]
        ReplacementManager.shared.rules = [ReplacementRule(trigger: "伏莱特", replacement: "Vowrite")]
    }
    var body: some Scene {
        WindowGroup {
            content
        }
    }
    @ViewBuilder private var content: some View {
        if screen == "seed" || screen == "bench" { ProgressView().task { try! await benchmark() } }
        else if screen == "words" || screen == "rules" { DictionaryView(rules: screen == "rules") }
        else if screen == "scene-editor" { ModeEditorSheet(existingMode: nil) }
        else if ["settings", "provider", "scenes"].contains(screen) {
            SettingsView(target: $settingsTarget).environmentObject(app)
        }
        else if screen == "home" {
            HomeView(history: { _ in }, settings: { _ in }).modelContainer(store).environmentObject(app)
        }
        else { HistoryView(target: $target).modelContainer(store).environmentObject(app).task {
            if screen == "test" { try! await checks() }
        }.safeAreaInset(edge: .bottom) {
            if screen == "insert" { Button("Insert") {
                store.mainContext.insert(DictationRecord(rawTranscript: "新", polishedText: "新增", duration: 1, detectedLanguage: nil))
                try! store.mainContext.save()
            } }
        } }
    }

    // Run seed and bench in separate processes so the seed context cannot warm the measured fetch.
    func benchmark() async throws {
        let url = URL.documentsDirectory.appending(path: "history-fixture.store")
        let fixture = try ModelContainer(for: DictationRecord.self, configurations: ModelConfiguration(url: url))
        let context = fixture.mainContext
        let request = FetchDescriptor<DictationRecord>()
        if screen == "seed" {
            try context.delete(model: DictationRecord.self)
            let now = Date()
            for i in 0..<5000 {
                let word = i.isMultiple(of: 20) ? "蓝莓" : "苹果"
                let row = DictationRecord(rawTranscript: "第\(i)次讨论，那个\(word)的样品啊，周四开会前整理一下再送到会议室。",
                                          polishedText: "第\(i)次讨论：请在周四开会前整理好\(word)样品，送到会议室。",
                                          duration: 12, detectedLanguage: nil)
                row.createdAt = now.addingTimeInterval(-Double(i * 1800))
                context.insert(row)
            }
            try context.save()
            print("SEED_DONE")
            return
        }
        let count = try context.fetchCount(request)
        precondition(count == 5000)
        let base = footprint()
        var groups = [[HistoryEntry]]()
        for (index, label) in ["open", "refresh", "search"].enumerated() {
            if index == 1 {
                context.insert(DictationRecord(rawTranscript: "新增", polishedText: "新增。", duration: 2, detectedLanguage: nil))
                try context.save()
            }
            let start = ContinuousClock.now
            let next = try await HistoryFilter(query: index == 2 ? "蓝莓" : "").load(fixture)
            let elapsed = start.duration(to: .now)
            let increment = footprint() - base
            groups = next
            let rows = groups.reduce(0) { $0 + $1.count }
            precondition(rows == [5000, 5001, 250][index])
            print("\(label) \(elapsed) rows=\(rows) deltaBytes=\(increment)")
        }
        print("BENCH_DONE")
    }

    private func footprint() -> Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let capacity = Int(count)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        precondition(status == KERN_SUCCESS)
        return Int64(info.phys_footprint)
    }
    func checks() async throws {
        precondition(DictionaryView.split(" A， B , , C \r\nD\nE") == ["A", "B", "C", "D", "E"])
        let groups = try await HistoryFilter().load(store)
        precondition(groups.map(\.count) == [2, 2])
        let today = try await HistoryFilter(day: StatsSnapshot.day()).load(store)
        precondition(today.count == 1 && today[0].count == 2)
        let raw = try await HistoryFilter(query: "英文").load(store)
        let text = try await HistoryFilter(query: "TRAIN").load(store)
        let id = raw[0][0].id
        precondition(text[0][0].id == id)
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let hidden = try HistoryFilter.remove([id], visible: [], container: store, start: 0, defaults: defaults)
        precondition(!hidden && defaults.dictionary(forKey: HistoryFilter.deletionKey) == nil)
        let ok = try HistoryFilter.remove([id], visible: [id], container: store, start: 0, defaults: defaults)
        precondition(ok && defaults.dictionary(forKey: HistoryFilter.deletionKey)?[String(StatsSnapshot.day())] as? Int == 1)
        let remaining = try await HistoryFilter().load(store)
        precondition(remaining.map(\.count) == [1, 2])
        print("HISTORY_TESTS_PASS")
    }
}
#endif
