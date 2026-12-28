
// Appended to the probe only when UPGRADE_DAY=1. The legacy app wrote three entries.
extension Probe {
    func testUpgradeDay() {
        enter(true)
        let field = a.textFields.firstMatch
        for expected in ["Dictated", "DictatedDictated"] {
            mic.tap()
            XCTAssertTrue(a.staticTexts["direct-open"].waitForExistence(timeout: 3))
            XCTAssertTrue(finish.waitForExistence(timeout: 3))
            Thread.sleep(forTimeInterval: 0.8)
            finish.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            let inserted = expectation(for: NSPredicate(format: "value == %@", expected), evaluatedWith: field)
            wait(for: [inserted], timeout: 4)
            XCTAssertTrue(a.staticTexts["direct-closed"].waitForExistence(timeout: 3))
        }
        a.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        a.launch()
        XCTAssertTrue(a.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '2 dictations,'")).firstMatch.waitForExistence(timeout: 5), a.debugDescription)
        a.buttons["History"].firstMatch.tap()
        XCTAssertTrue(a.staticTexts["5 entries"].waitForExistence(timeout: 5), a.debugDescription)
        a.buttons["Show 2 more from this day"].firstMatch.tap()
        XCTAssertEqual(a.buttons.matching(identifier: "Copy").count, 5)
        for old in ["The ferry is blue.", "The pier is quiet.", "The tide is low."] {
            XCTAssertTrue(a.staticTexts[old].exists)
        }
        XCTAssertEqual(a.staticTexts.matching(identifier: "Dictated").count, 2)
        print("UPGRADE-DAY: history 5, previous 3, new 2")
    }
}
