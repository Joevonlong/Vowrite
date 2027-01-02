import XCTest
import Network

@MainActor final class Probe: XCTestCase {
    var a = XCUIApplication()
    var translate: XCUIElement { a.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Translate to '")).element(boundBy: 1) }
    var mic: XCUIElement { a.buttons.matching(NSPredicate(format:"label == 'Dictate' AND identifier != 'dictation'")).firstMatch }
    var finish: XCUIElement { a.buttons["Finish"].firstMatch }

    private func checkVoiceFrames() {
        let hint = a.staticTexts["Tap to speak"].firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 6))
        let text = hint.frame
        let row = a.buttons["return"].firstMatch.frame
        let microphone = mic.frame
        print("Voice frames", a.windows.firstMatch.frame, microphone, text, row)
        XCTAssertFalse(text.isEmpty)
        XCTAssertLessThanOrEqual(translate.frame.maxY, microphone.minY + 0.5)
        XCTAssertLessThanOrEqual(microphone.maxY, text.minY)
        XCTAssertLessThanOrEqual(text.maxY, row.minY)
        XCTAssertFalse(text.intersects(a.buttons["Scene: Message"].firstMatch.frame))
        XCTAssertFalse(text.intersects(a.buttons["@"].firstMatch.frame))
    }

    func testAdd() {
        continueAfterFailure = false
        a.launchArguments = ["probe"]
        a.launch()
        let s = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        s.launch()
        for (i,label) in ["General","Keyboard","Keyboards","Add New Keyboard","Vowrite","Vowrite"].enumerated() {
            if (i == 3 || i == 4) && s.cells["com.vowrite.ios.keyboard"].exists { continue }
            let cell = s.cells.containing(.staticText, identifier: label).firstMatch
            let item = i == 3 ? s.cells["AddNewKeyboard"] : cell.exists ? cell :
                s.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
            for _ in 0..<4 {
                if item.waitForExistence(timeout: 1.5) && item.isHittable { break }
                let window = s.windows.firstMatch
                if i > 0 && window.frame.width > window.frame.height {
                    // On the unfolded Duo, swipe the detail pane instead of the Settings sidebar.
                    let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.8))
                    start.press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.35)),
                                withVelocity: .slow, thenHoldForDuration: 0.2)
                } else { s.swipeUp() }
            }
            guard item.isHittable else { print(s.debugDescription); XCTFail(label); return }
            item.tap()
        }
        let access = s.switches["Allow Full Access"].firstMatch
        if access.value as? String == "1" { return }
        access.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let allow = s.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 2) { allow.tap() }
        else { XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"].firstMatch.tap() }
        XCTAssertEqual(access.value as? String, "1")
    }

    func enter(_ direct: Bool, flags: [String] = []) {
        continueAfterFailure = false
        a.launchArguments = ["probe"] + (direct ? ["direct"] : []) + flags
        a.launch()
        a.textFields.firstMatch.tap()
        selectKeyboard()
    }

    private func selectKeyboard() {
        for attempt in 0..<3 {
            // First launch of an extension can leave both switchers absent for several seconds.
            if translate.waitForExistence(timeout: attempt == 0 ? 4 : 15) { return }
            let next = a.buttons["Next keyboard"].firstMatch
            guard next.waitForExistence(timeout: 4) else { continue }
            if translate.exists { return }
            next.tap()
        }
        XCTAssertTrue(translate.waitForExistence(timeout: 2))
    }

    func testBlankNote() {
        enter(false, flags: ["unsure"])
        translate.tap()
        XCTAssertTrue(finish.waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 1)
        finish.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let confirm = a.buttons["Insert at cursor"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        XCTAssertTrue(a.staticTexts["app-closed"].exists)
        XCTAssertEqual(a.textFields.firstMatch.value as? String, "Input")
        confirm.tap()
        XCTAssertEqual(a.textFields.firstMatch.value as? String, "Translated")
    }

    func testAfterAdd() {
        // Check the system-provided keyboard height on ordinary runs as well.
        enter(false, flags: ["delete"])
        checkVoiceFrames()
        a.buttons["Delete"].firstMatch.tap()
        XCTAssertEqual(a.textFields.firstMatch.value as? String, "Vowrit")
    }
    func testKeyboardLifecycle() {
        enter(false)
        for index in 0..<20 {
            if index != 0 { a.textFields.firstMatch.tap() }
            XCTAssertTrue(mic.exists || mic.waitForExistence(timeout: 3))
            a.buttons["Dismiss input"].tap()
            XCTAssertTrue(!mic.exists || mic.waitForNonExistence(timeout: 3))
        }
        XCUIDevice.shared.press(.home)
        a.activate()
        a.textFields.firstMatch.tap()
        XCTAssertTrue(translate.waitForExistence(timeout: 4))
        mic.tap()
        XCTAssertTrue(finish.waitForExistence(timeout: 3))
        finish.tap()
        XCTAssertTrue(a.staticTexts["app-closed"].waitForExistence(timeout: 3))
        XCTAssertEqual(a.textFields.firstMatch.value as? String, "Dictated")
    }

    func testApp() { exercise(false) }
    func testKeyboard() { exercise(true) }
    func exercise(_ direct: Bool) {
        enter(direct)
        sequence(field: a.textFields.firstMatch, route: direct ? "direct" : "app")
    }

    private func sequence(field: XCUIElement, route: String?, modes: [Bool] = [false, true]) {
        var expected = ""
        for translation in modes {
            for action in ["finish","up","down","cancel"] {
                let start = translation ? translate : mic
                XCTAssertTrue(start.exists || start.waitForExistence(timeout: 3))
                start.tap()
                if let route { XCTAssertTrue(a.staticTexts[route + "-open"].waitForExistence(timeout: 3)) }
                XCTAssertTrue(finish.exists || finish.waitForExistence(timeout: 3))
                Thread.sleep(forTimeInterval: 0.75)
                switch action {
                case "finish": finish.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                case "cancel": a.buttons["Cancel"].firstMatch.tap()
                default: drag(finish, by: action == "up" ? -80 : 78)
                }
                if action == "finish" || action == "up" {
                    expected += translation ? "Translated" : "Dictated"
                    if route == nil {
                        let insert = a.buttons["Insert at cursor"].firstMatch
                        if insert.exists { insert.tap() }
                    }
                }
                XCTAssertTrue(mic.exists || mic.waitForExistence(timeout: 3), "\(translation) \(action)")
                if let route {
                    let closed = a.staticTexts[route + "-closed"]
                    XCTAssertTrue(closed.exists || closed.waitForExistence(timeout: 3))
                }
                // The host can expose the ready keyboard before applying insertText.
                if (action == "finish" || action == "up"), field.value as? String != expected {
                    let inserted = expectation(for: NSPredicate(format: "value == %@", expected), evaluatedWith: field)
                    wait(for: [inserted], timeout: 2)
                }
                XCTAssertEqual(field.value as? String, expected)
            }
        }
        guard let route else { return }
        mic.press(forDuration: 1.2)
        XCTAssertTrue(mic.waitForExistence(timeout: 3))
        XCTAssertTrue(a.staticTexts[route + "-closed"].waitForExistence(timeout: 3))
        XCTAssertFalse(finish.exists)
        XCTAssertEqual(field.value as? String, expected)
        for y in [-80, 78] {
            drag(mic, by: CGFloat(y))
            if y < 0 { expected += "Translated" }
            XCTAssertTrue(mic.waitForExistence(timeout: 3))
            XCTAssertTrue(a.staticTexts[route + "-closed"].waitForExistence(timeout: 3))
            XCTAssertEqual(field.value as? String, expected)
        }
    }

    private func drag(_ key: XCUIElement, by y: CGFloat) {
        let start = key.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 1.25, thenDragTo: start.withOffset(CGVector(dx: 0, dy: y)),
                    withVelocity: .slow, thenHoldForDuration: 0.4)
    }
    func testDoubleTap() {
        enter(false)
        mic.doubleTap()
        XCTAssertTrue(a.staticTexts["app-open"].waitForExistence(timeout: 2))
        XCTAssertTrue(finish.exists)
        finish.tap()
        XCTAssertTrue(a.staticTexts["app-closed"].waitForExistence(timeout: 2))
        XCTAssertEqual(a.textFields.firstMatch.value as? String, "Dictated")
    }

    #if DUO_CYCLE
    // run.sh with DUO=1 DUO_POSE=open DUO_CYCLE=1 drives the actual extension.
    // The 27.2 inner landscape panel has 262 usable points inside its 280-point host.
    func testDuoHint() {
        enter(false)
        for (pose, width) in [("landscape", 951), ("portrait", 669), ("landscape", 951),
                              ("closed", 466), ("landscape", 678), ("portrait", 466), ("open", 951)] {
            print("DUO_POSE \(pose)")
            expectation(for: NSPredicate { _, _ in
                abs(self.a.windows.firstMatch.frame.width - CGFloat(width)) < 1
            }, evaluatedWith: a)
            waitForExpectations(timeout: 25)
            if !mic.waitForExistence(timeout: 2) {
                a.textFields.firstMatch.tap()
                selectKeyboard()
            }
            checkVoiceFrames()
            print("DUO_IDLE \(width)")
            mic.tap()
            XCTAssertTrue(finish.waitForExistence(timeout: 5))
            XCTAssertTrue(a.staticTexts["app-open"].waitForExistence(timeout: 5))
            print("DUO_RECORDING \(width)")
            let cancel = a.buttons["Cancel"].firstMatch
            XCTAssertFalse(cancel.frame.intersects(finish.frame))
            cancel.tap()
            XCTAssertTrue(a.staticTexts["app-closed"].waitForExistence(timeout: 5))
            XCTAssertTrue(mic.waitForExistence(timeout: 5))
        }
    }

    func testDuoRecording() {
        enter(false)
        mic.tap()
        let recording = a.staticTexts["app-open"]
        XCTAssertTrue(recording.waitForExistence(timeout: 3))
        for pose in ["closed", "open", "portrait", "landscape"] {
            print("DUO_POSE \(pose)")
            let wide = pose == "open" || pose == "landscape"
            expectation(for: NSPredicate { _, _ in
                (self.a.windows.firstMatch.frame.width >= 840) == wide
            }, evaluatedWith: a)
            waitForExpectations(timeout: 25)
            XCTAssertTrue(recording.exists)
        }
        finish.tap()
        XCTAssertTrue(a.staticTexts["app-closed"].waitForExistence(timeout: 3))
        XCTAssertEqual(a.textFields.firstMatch.value as? String, "Dictated")
    }
    #endif

    func testLateSignal() {
        enter(false, flags: ["lag"])
        mic.tap()
        Thread.sleep(forTimeInterval: 0.4)
        XCTAssertTrue(a.staticTexts["heard"].exists)
        XCTAssertTrue(a.staticTexts["Getting ready"].exists)
        finish.tap()
        XCTAssertTrue(a.staticTexts["app-closed"].waitForExistence(timeout: 2))
        XCTAssertEqual(a.textFields.firstMatch.value as? String, "Dictated")
    }

    func testQuickTranslationAndRetryApp() { quickTranslationAndRetry(false) }
    func testQuickTranslationAndRetryKeyboard() { quickTranslationAndRetry(true) }

    private func quickTranslationAndRetry(_ direct: Bool) {
        enter(direct, flags: ["rejectOnce"])
        let route = direct ? "direct" : "app"
        let start = mic.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -80)),
                    withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(a.staticTexts[route + "-open"].waitForExistence(timeout: 3))
        XCTAssertTrue(finish.waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 0.8)
        finish.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let retry = a.buttons["Retry"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 4))
        let message = a.staticTexts.matching(NSPredicate(format: "label CONTAINS 'reach the provider'")).firstMatch.frame
        let discard = a.buttons["Discard"].firstMatch.frame
        let side = a.buttons["Delete"].firstMatch.frame
        let row = a.buttons["return"].firstMatch.frame
        let actions = retry.frame.union(discard)
        print("Retry frames", message, actions, side, row)
        XCTAssertFalse(message.isEmpty)
        XCTAssertLessThanOrEqual(a.buttons["Voice"].firstMatch.frame.maxY, message.minY)
        XCTAssertLessThanOrEqual(message.maxY, actions.minY)
        XCTAssertFalse(retry.frame.intersects(discard))
        XCTAssertLessThanOrEqual(actions.maxY, side.minY)
        XCTAssertLessThanOrEqual(side.maxY, row.minY)
        XCTAssertTrue(a.staticTexts[route + "-closed"].exists)
        XCTAssertEqual(a.textFields.firstMatch.value as? String, "Input")
        retry.tap()
        let inserted = expectation(for: NSPredicate(format: "value == %@", "Translated"),
                                   evaluatedWith: a.textFields.firstMatch)
        wait(for: [inserted], timeout: 4)
        XCTAssertTrue(a.staticTexts[route + "-closed"].exists)
        XCTAssertTrue(mic.exists)
    }

    func testPreparingApp() { preparing(false) }
    func testPreparingKeyboard() { preparing(true) }

    func testQuickSwipeApp() { preparing(false, swipe: true) }
    func testQuickSwipeKeyboard() { preparing(true, swipe: true) }

    private func preparing(_ direct: Bool, swipe: Bool = false) {
        enter(direct, flags: ["silent"])
        let route = direct ? "direct" : "app"
        if swipe {
            mic.press(forDuration: 0.9)
            XCTAssertTrue(a.staticTexts[route + "-closed"].waitForExistence(timeout: 3))
            XCTAssertTrue(mic.waitForExistence(timeout: 3))
            XCTAssertFalse(finish.exists)
            XCTAssertEqual(a.textFields.firstMatch.value as? String, "Input")
            let start = mic.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -80)),
                        withVelocity: .fast, thenHoldForDuration: 0)
        } else {
            mic.tap()
        }
        // Check directly after settling: an extra XCTest polling interval can cross
        // the app's two-second silent-input deadline before Finish is tapped.
        Thread.sleep(forTimeInterval: 0.4)
        XCTAssertTrue(a.staticTexts[route + "-open"].exists)
        XCTAssertTrue(finish.exists)
        XCTAssertTrue(a.staticTexts["Getting ready"].exists)
        finish.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let response = direct ? mic : a.staticTexts["No speech was heard"].firstMatch
        XCTAssertTrue(response.waitForExistence(timeout: 1.5))
        XCTAssertTrue(a.staticTexts[route + "-closed"].exists)
        XCTAssertEqual(a.textFields.firstMatch.value as? String, "Input")
    }

    /// The app must handle the microphone for this separate host. Direct capture is disabled.
    func testSafari() throws { try safari(translation: false) }
    func testSafariTranslation() throws { try safari(translation: true) }

    private func safari(translation: Bool) throws {
        continueAfterFailure = false
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        defer { listener.cancel() }
        let ready = expectation(description: "Loopback page")
        listener.stateUpdateHandler = { if case .ready = $0 { ready.fulfill() } }
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { _, _, _, _ in
                let page = "<meta name=viewport content='width=device-width'><input aria-label='Voice input' style='font-size:20px'>"
                let response = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nConnection: close\r\n\r\n" + page
                connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        listener.start(queue: .global())
        wait(for: [ready], timeout: 5)
        let port = try XCTUnwrap(listener.port)
        a.launchArguments = ["probe", "external"]
        a.launch()
        Thread.sleep(forTimeInterval: 2)
        print("Safari standby", a.staticTexts["PiP unsupported"].exists ? "finite background task" : "PiP")
        let app = a
        a = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        a.open(URL(string: "http://127.0.0.1:\(port.rawValue)/")!)
        let field = a.webViews.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        selectKeyboard()
        XCTAssertEqual(app.state, .runningBackground)
        sequence(field: field, route: nil, modes: [translation])
    }
}

extension Probe {
    func testReplaySetup() {
        continueAfterFailure = false
        for zh in [false, true] {
            let language = zh ? "zh-Hans" : "en"
            a.launchArguments = ["-AppleLanguages", "(\(language))", "-hasCompletedOnboarding", "YES"]
            a.launch()
            func shot(_ page: String) {
                let image = XCTAttachment(screenshot: a.screenshot())
                image.name = "\(language)-\(page)"
                image.lifetime = .keepAlways
                add(image)
            }
            a.buttons[zh ? "设置" : "Settings"].firstMatch.tap()
            let entry = a.buttons[zh ? "重新打开使用引导" : "Open the setup guide"].firstMatch
            let window = a.windows.firstMatch
            for _ in 0..<3 where !entry.isHittable {
                window.coordinate(withNormalizedOffset: .init(dx: 0.2, dy: 0.8)).press(forDuration: 0.05,
                    thenDragTo: window.coordinate(withNormalizedOffset: .init(dx: 0.2, dy: 0.3)))
            }
            shot("settings")
            XCTAssertTrue(entry.isHittable)
            entry.tap()
            let start = a.staticTexts[zh ? "用说话代替打字" : "Speak instead of typing"]
            XCTAssertTrue(start.waitForExistence(timeout: 3))
            shot("guide")
            let next = a.buttons[zh ? "继续" : "Continue"]
            next.tap()
            a.buttons[zh ? "关闭" : "Close"].firstMatch.tap()
            XCTAssertTrue(entry.waitForExistence(timeout: 3))
            entry.tap()
            XCTAssertTrue(start.waitForExistence(timeout: 3))
            for _ in 0..<5 { next.tap() }
            a.buttons[zh ? "完成" : "Done"].firstMatch.tap()
            XCTAssertTrue(entry.waitForExistence(timeout: 3))
        }
    }
}
