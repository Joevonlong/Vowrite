import XCTest
@testable import VowriteKit

final class KeyboardTranslationTargetsTests: XCTestCase {
    let store = UserDefaults(suiteName: UUID().uuidString)!
    let key = StorageKeys.keyboardTranslationTargets
    typealias Targets = KeyboardTranslationTargets

    func testReadKeepsLegacyRecentsUntilEdited() {
        store.set(["ja", "de"], forKey: StorageKeys.keyboardRecentTranslationTargets)
        XCTAssertEqual(Targets.ordered(current: .fr, in: store), [.fr, .ja, .de])
        XCTAssertNil(store.object(forKey: key))
        Targets.switched(from: .fr, to: .it, in: store)
        XCTAssertEqual(Targets.ordered(current: .it, in: store), [.it, .fr, .ja])
        XCTAssertNil(store.object(forKey: key))
    }

    func testBadValuesAndBounds() {
        store.set([42, "old", "auto", "ja", "ja", "de", "fr", "it", "zh", "en"], forKey: key)
        XCTAssertEqual(Targets.ordered(current: .en, in: store), [.ja, .de, .fr, .it, .zhHans])
        store.set(["auto", "invalid"], forKey: key)
        XCTAssertEqual(Targets.ordered(current: .it, in: store), [.it, .de, .en])
        store.set(["ja"], forKey: key)
        Targets.edit(current: .it, in: store) { $0.removeAll() }
        XCTAssertEqual(Targets.ordered(current: .it, in: store), [.ja])
    }

    func testSwitchPreservesOrderAndShowsOutsideTarget() {
        store.set(["it", "fr", "de", "ja", "zh"], forKey: key)
        Targets.edit(current: .en, in: store) { $0.swapAt(0, 1) }
        Targets.switched(from: .en, to: .zhHant, in: store)
        let all = Targets.all(current: .zhHant, in: store)
        XCTAssertEqual(Array(all.prefix(6)), [.fr, .it, .de, .ja, .zhHans, .zhHant])
        XCTAssertEqual(Set(all).count, all.count)
        XCTAssertEqual(store.stringArray(forKey: key), ["fr", "it", "de", "ja", "zh"])
        XCTAssertNil(store.object(forKey: StorageKeys.keyboardRecentTranslationTargets))
    }
}
