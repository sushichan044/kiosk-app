import Foundation
import Testing

@testable import yamagoya_kiosk

@MainActor
struct KioskSettingsTests {
    private let suite: String
    private let defaults: UserDefaults

    init() throws {
        let suite = UUID().uuidString
        self.suite = suite
        defaults = try #require(UserDefaults(suiteName: suite))
    }

    @Test func preservesExistingPreferences() {
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(" HTTPS://Example.COM:443?view=1#page ", forKey: "pageURL")
        defaults.set(15, forKey: "refreshSeconds")
        defaults.set("landscape", forKey: "orientation")

        let settings = KioskSettings(defaults: defaults)
        #expect(settings.url?.absoluteString == "https://example.com/?view=1#page")
        #expect(settings.refreshSeconds == 15)
        #expect(settings.orientation == .landscape)

        defaults.removePersistentDomain(forName: suite)
        settings.save(to: defaults)
        #expect(defaults.string(forKey: "pageURL") == "https://example.com/?view=1#page")
        #expect(defaults.integer(forKey: "refreshSeconds") == 15)
        #expect(defaults.string(forKey: "orientation") == "landscape")
    }

    @Test(arguments: ["ftp://example.com", "https://user:password@example.com", "https://", "/path"])
    func rejectsInvalidAddresses(_ address: String) {
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(address, forKey: "pageURL")
        #expect(KioskSettings(defaults: defaults).url == nil)
    }

    @Test(arguments: [14, 86_401])
    func rejectsOutOfRangeEdits(_ seconds: Int) {
        #expect(KioskSettings(address: "https://example.com", refreshSeconds: seconds, orientation: .portrait) == nil)
    }

    @Test func fallsBackForInvalidPreferences() {
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("unknown", forKey: "orientation")
        #expect(KioskSettings(defaults: defaults).orientation == .portrait)
        for seconds in [14, 86_401] {
            defaults.set(seconds, forKey: "refreshSeconds")
            #expect(KioskSettings(defaults: defaults).refreshSeconds == 300)
        }
        defaults.set(86_400, forKey: "refreshSeconds")
        #expect(KioskSettings(defaults: defaults).refreshSeconds == 86_400)
    }
}

@MainActor
struct ReloadSchedulerTests {
    @Test func repeatedFailuresKeepTheFirstRetry() throws {
        let scheduler = ReloadScheduler()
        defer { scheduler.cancel() }
        scheduler.schedule(after: 300) {}
        let original = try #require(scheduler.deadline)
        scheduler.retry {}
        let retry = try #require(scheduler.deadline)
        #expect(retry < original)
        scheduler.retry {}
        #expect(scheduler.deadline == retry)
        #expect(scheduler.isRetrying)
    }

    @Test func imminentRefreshTakesPrecedence() throws {
        let scheduler = ReloadScheduler()
        defer { scheduler.cancel() }
        scheduler.schedule(after: 2) {}
        let original = try #require(scheduler.deadline)
        scheduler.retry {}
        #expect(scheduler.deadline == original)
        #expect(!scheduler.isRetrying)
    }

    @Test func cancellationClearsRetry() {
        let scheduler = ReloadScheduler()
        scheduler.retry {}
        scheduler.cancel()
        #expect(scheduler.deadline == nil)
        #expect(!scheduler.isRetrying)
    }
}

extension KioskSettingsTests {
    @Test func onlyFragmentChangesAreAllowed() throws {
        let settings = try #require(
            KioskSettings(address: "https://example.com/display?id=1#top", refreshSeconds: 60, orientation: .portrait))
        let fragment = try #require(URL(string: "https://example.com/display?id=1#bottom"))
        #expect(settings.allowsMainDocument(fragment))
        for address in [
            "https://other.example/display?id=1", "https://example.com/display?id=2", "https://example.com/other?id=1",
            "http://example.com/display?id=1",
        ] {
            let destination = try #require(URL(string: address))
            #expect(!settings.allowsMainDocument(destination))
        }
    }
}
