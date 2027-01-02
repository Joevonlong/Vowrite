import XCTest
import VowriteKit
@testable import VowriteMac

final class KeyRefreshTests: XCTestCase {
    func testFreshInstallNeverBecomesAnUpgrade() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let notice = KeyRefresh(defaults: defaults)
        notice.begin(upgrading: false, providers: [.openai])
        notice.begin(upgrading: true, providers: [.openai])
        XCTAssertNil(notice.message(for: .openai))
    }

    func testOnlyOriginalProvidersUntilSavedOrDismissed() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let notice = KeyRefresh(defaults: defaults)
        notice.begin(upgrading: true, providers: [.openai, .groq])
        XCTAssertNil(notice.message(for: .deepseek))
        defaults.set("oauth", forKey: StorageKeys.authMethodPrefix + APIProvider.groq.providerID)
        XCTAssertTrue(try XCTUnwrap(notice.message(for: .groq)).contains(interfaceText("请填写", "Please enter")))
        defaults.set("oauth", forKey: StorageKeys.authMethodOpenAI)
        XCTAssertTrue(try XCTUnwrap(notice.message(for: .openai)).contains(interfaceText("重新登录", "sign in again")))
        notice.resolve(.groq)
        notice.begin(upgrading: true, providers: [.groq])
        XCTAssertNil(notice.message(for: .groq))
        XCTAssertNotNil(notice.message(for: .openai))
        notice.dismiss()
        XCTAssertNil(KeyRefresh(defaults: defaults).message(for: .openai))
    }
}
