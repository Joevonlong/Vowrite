import XCTest
@testable import VowriteKit

final class XThreadTests: XCTestCase {
    private func split(_ text: String) throws -> [String] {
        let posts = XPosts.split(text, isBuiltinX: true, translating: false)
        if posts.count > 1 {
            var rest = text[...]
            for (index, post) in posts.enumerated() {
                let prefix = "\(index + 1)/ "
                XCTAssertTrue(post.hasPrefix(prefix))
                XCTAssertLessThanOrEqual(XPosts.length(post), 280)
                let body = post.dropFirst(prefix.count)
                XCTAssertEqual(String(body), body.trimmingCharacters(in: .whitespacesAndNewlines))
                rest = rest.drop(while: { $0.isWhitespace })
                XCTAssertTrue(rest.utf8.starts(with: body.utf8))
                rest = rest.dropFirst(body.count)
            }
            XCTAssertTrue(rest.allSatisfy(\.isWhitespace))
        }
        return posts
    }

    func testLength() throws {
        XCTAssertEqual(XPosts.length("a中日한!"), 8)
        XCTAssertEqual(XPosts.length("👨‍👩‍👧‍👦🇩🇪👍🏽1️⃣❤️"), 10)
        for emoji in ["👨‍👩‍👧‍👦", "🇩🇪", "👍🏽", "1️⃣", "❤️"] {
            XCTAssertEqual(XPosts.length(emoji), 2, emoji)
        }
        XCTAssertEqual(XPosts.length("é e\u{301}"), 3)
        XCTAssertEqual(XPosts.length("看https://example.com/a?q=1。"), 27)
        XCTAssertEqual(XPosts.length("example.org, https://x.com/abc_(foo)!"), 49)
        for url in ["http://test.org", "https://x.com/1", "www.test.com", "vowrite.com/abc"] {
            XCTAssertEqual(XPosts.length("看" + url + "结束"), 29)
            XCTAssertEqual(XPosts.length(url + "，"), 25)
        }
        let exact = String(repeating: "中a", count: 93) + "!"
        XCTAssertEqual(XPosts.length(exact), 280)
        XCTAssertEqual(try split(exact), [exact])
        XCTAssertEqual(try split(exact + "x").count, 2)
        XCTAssertEqual(try split(""), [""])
    }

    func testOnlyXDictation() throws {
        let text = String(repeating: "一", count: 141)
        XCTAssertEqual(XPosts.split(text, isBuiltinX: false, translating: false), [text])
        XCTAssertEqual(XPosts.split(text, isBuiltinX: true, translating: true), [text])
        XCTAssertEqual(try split(text).count, 2)
    }

    func testPrioritiesAndNoLostWhitespace() throws {
        let tail = String(repeating: "末", count: 145)
        XCTAssertEqual(try split("段落\n\n下一句。之后，" + tail).first, "1/ 段落")
        XCTAssertEqual(try split("开头。下一句！之后，" + tail).first, "1/ 开头。下一句！")
        XCTAssertEqual(try split("开头，之后 " + tail).first, "1/ 开头，之后")
        XCTAssertEqual(try split("开头，之后" + tail).first, "1/ 开头，")
        XCTAssertEqual(try split(String(repeating: "末", count: 1500)).count, 11)
    }

    func testBoundariesAndDomains() throws {
        let tail = String(repeating: "尾", count: 150)
        for word in ["3.5", "GPT-5.6", "a.b@example.com", "v1.2.3"] {
            let lead = String(repeating: "长", count: 138)
            XCTAssertEqual(try split(lead + word + tail).first, "1/ " + lead)
            XCTAssertEqual(try split("开头，" + word + tail).first, "1/ 开头，")
        }
        XCTAssertEqual(try split("“完成！”）下面，" + tail).first, "1/ “完成！”）")
        XCTAssertEqual(try split("Done. next, " + tail).first, "1/ Done.")
        XCTAssertEqual(try split("开头，点.后面" + tail).first, "1/ 开头，")
        XCTAssertEqual(XPosts.length("com.a.b.c main.py"), 17)
        XCTAssertEqual(XPosts.length("❤️https://site.test"), 25)
        XCTAssertEqual(XPosts.length("✈️example.dev"), 25)
        XCTAssertEqual(XPosts.length("1️⃣https://x.com"), 25)
        XCTAssertEqual(XPosts.length("first.me@example.com"), 20)
    }

    func testThreadTapDelay() {
        let t = ContinuousClock.now
        XCTAssertTrue(XThreadRemainder.acceptsTap(after: nil))
        XCTAssertFalse(XThreadRemainder.acceptsTap(after: t, now: t + .milliseconds(499)))
        XCTAssertTrue(XThreadRemainder.acceptsTap(after: t, now: t + .milliseconds(500)))
    }

    func testAtomicUnits() throws {
        let lead = String(repeating: "界", count: 138)
        for token in ["@example_42", "don't", "high-quality", "👩🏿‍💻", "https://example.org/" + String(repeating: "z", count: 400)] {
            let posts = try split(lead + token + "最后")
            XCTAssertEqual(posts.first, "1/ " + lead)
            XCTAssertEqual(posts.last, "2/ " + token + "最后")
        }
        let long = "前" + String(repeating: "a", count: 281) + "后"
        XCTAssertEqual(try split(long), [long])
    }

    func testResumeOnlyOnTapInCurrentField() throws {
        let posts = try split(String(repeating: "文", count: 330))
        var queue = try XCTUnwrap(XThreadRemainder(afterFirst: posts))
        let first = posts[0]
        var next = ""
        XCTAssertEqual(queue.inserted, 1)
        XCTAssertTrue(queue.canCombine)
        queue.insert { next += $0 }
        XCTAssertEqual(first, posts[0])
        XCTAssertEqual(next, posts[1])
        XCTAssertFalse(queue.canCombine)
        var last = ""
        queue.insert { last += $0 }
        XCTAssertEqual(last, posts[2])
        XCTAssertTrue(queue.finished)
        queue.insert { _ in XCTFail("Already inserted") }
    }

    func testDiscardAndCombine() throws {
        let block = String(repeating: "长", count: 138) + "a"
        let bodies = [block, "中  间" + String(block.dropLast(5)), block, block]
        let posts = try split("  " + bodies.joined(separator: "  \n\n ") + "\n")
        XCTAssertEqual(posts, bodies.enumerated().map { "\($0.offset + 1)/ " + $0.element })
        XCTAssertNil(XThreadRemainder(afterFirst: ["short"]))
        var queue = try XCTUnwrap(XThreadRemainder(afterFirst: posts))
        var individual = [posts[0]]
        for _ in posts.dropFirst() { queue.insert { individual.append($0) } }
        XCTAssertEqual(individual, posts)
        queue = try XCTUnwrap(XThreadRemainder(afterFirst: posts))
        queue.discard()
        XCTAssertTrue(queue.finished)
        XCTAssertEqual(queue.inserted, 1)
        queue.insert { _ in XCTFail("Discarded") }
        queue = try XCTUnwrap(XThreadRemainder(afterFirst: posts))
        var field = posts[0]
        queue.insert { field += "\n\n" + $0 }
        queue.insert(combine: true) { field += $0 }
        XCTAssertEqual(field, posts.joined(separator: "\n\n"))
        XCTAssertTrue(queue.finished)
    }

    func testUpgradeAfterSceneMigration() throws {
        let suite = "XThreadTests." + UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        store.set(true, forKey: StorageKeys.scenesMigrated)
        var x = WritingScene.x.mode
        x.systemPrompt = WritingScene.originalXPrompt
        x.userPrompt = "keep my style"
        XCTAssertTrue(x.usesFactoryPrompt)
        var custom = x
        custom.systemPrompt += " "
        XCTAssertFalse(custom.usesFactoryPrompt)
        var other = WritingScene.notes.mode
        other.systemPrompt = x.systemPrompt
        store.set(try JSONEncoder().encode([x, custom, other]), forKey: StorageKeys.vowriteModes)
        Mode.migrateScenes(in: store)
        Mode.migrateScenes(in: store)
        let data = try XCTUnwrap(store.data(forKey: StorageKeys.vowriteModes))
        let saved = try JSONDecoder().decode([Mode].self, from: data)
        XCTAssertEqual(saved.map(\.systemPrompt), [WritingScene.x.prompt, custom.systemPrompt, other.systemPrompt])
        XCTAssertTrue(saved[0].usesFactoryPrompt)
        XCTAssertEqual(saved[0].editableInstructions, x.userPrompt)
    }
}
