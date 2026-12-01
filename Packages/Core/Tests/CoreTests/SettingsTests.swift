import Foundation
import Testing
@testable import Core

@Suite struct FilterCatalogTests {
    @Test func defaultsMatchTheProductDecision() {
        #expect(FilterCategory.defaultEnabled == [.ads, .privacy, .popups, .security])
        #expect(FilterCategory.security.filterIDs == [256])
        #expect(!FilterCategory.allCases.flatMap(\.filterIDs).contains(255)) // OpenPhish data: no commercial use
        #expect(!FilterCategory.allCases.flatMap(\.filterIDs).contains(17)) // not available for Safari
        #expect(!FilterCategory.allCases.flatMap(\.filterIDs).contains(208))
    }

    @Test func filterIDsAreUniqueAcrossCategoriesAndRegions() {
        let ids = FilterCategory.allCases.flatMap(\.filterIDs) + RegionalFilters.allFilterIDs
        #expect(Set(ids).count == ids.count)
    }

    @Test func regionalFiltersFollowLanguages() {
        #expect(RegionalFilters.filterIDs(forPreferredLanguages: ["tr-TR", "en-US"]) == [13])
        #expect(RegionalFilters.filterIDs(forPreferredLanguages: ["en-US"]) == [])
        #expect(RegionalFilters.filterIDs(forPreferredLanguages: ["pt_BR", "es-ES", "de"]) == [9, 6])
        #expect(RegionalFilters.filterIDs(forPreferredLanguages: ["zh-Hans-CN"]) == [224])
    }
}

@Suite struct UserSettingsTests {
    @Test func defaultFiltersForATurkishDevice() {
        let filters = UserSettings().enabledFilters(preferredLanguages: ["tr-TR", "en-TR"])
        #expect(filters.map(\.id) == [2, 11, 3, 25, 19, 256, 13])
        #expect(filters.first { $0.id == 13 }?.blocker == .general)
        #expect(filters.first { $0.id == 19 }?.blocker == .annoyances)
        #expect(filters.first { $0.id == 256 }?.blocker == .security)
    }

    @Test func noFiltersWhenProtectionIsOff() {
        var settings = UserSettings()
        settings.protectionEnabled = false
        #expect(settings.enabledFilters(preferredLanguages: ["tr"]).isEmpty)
    }

    @Test func manualRegionalChoiceOverridesLanguages() {
        var settings = UserSettings()
        settings.regionalFilterIDs = [6]
        #expect(settings.effectiveRegionalFilterIDs(preferredLanguages: ["tr"]) == [6])
        settings.regionalFilterIDs = []
        #expect(settings.effectiveRegionalFilterIDs(preferredLanguages: ["tr"]) == [])
    }

    @Test func regionalFiltersNeedTheAdsCategory() {
        var settings = UserSettings()
        settings.enabledCategories.remove(.ads)
        #expect(!settings.enabledFilters(preferredLanguages: ["tr"]).contains { $0.id == 13 })
    }

    @Test func hostNormalization() {
        #expect(UserSettings.normalizedHost("https://www.Example.org/path?q=1#x") == "example.org")
        #expect(UserSettings.normalizedHost("  sub.example.com ") == "sub.example.com")
        #expect(UserSettings.normalizedHost("ntv.com.tr/haber") == "ntv.com.tr")
        #expect(UserSettings.normalizedHost("") == nil)
        #expect(UserSettings.normalizedHost("localhost") == nil)
        #expect(UserSettings.normalizedHost("not a host") == nil)
        #expect(UserSettings.normalizedHost("örnek.com.tr") == nil || UserSettings.normalizedHost("örnek.com.tr")?.hasPrefix("xn--") == true)
        #expect(UserSettings.normalizedHost("192.168.1.3:8765/page") == "192.168.1.3")
    }

    @Test func settingsFromAnOlderVersionKeepTheUsersChoices() throws {
        let old = #"{"allowlist":["example.org"],"enabledCategories":["ads","cookies"],"protectionEnabled":false}"#
        let settings = try JSONDecoder().decode(UserSettings.self, from: Data(old.utf8))
        #expect(settings.allowlist == ["example.org"])
        #expect(settings.enabledCategories == [.ads, .cookies])
        #expect(!settings.protectionEnabled)
        #expect(settings.youtube == UserSettings.YouTube())
        #expect(settings.testRules.isEmpty)
    }

    @Test func youtubeHosts() {
        var settings = UserSettings()
        #expect(settings.isYouTube(host: "www.youtube.com"))
        #expect(settings.isYouTube(host: "m.youtube.com"))
        #expect(settings.isYouTube(host: "www.youtube-nocookie.com"))
        #expect(!settings.isYouTube(host: "notyoutube.com"))
        #expect(!settings.isYouTube(host: "192.168.1.3"))
        settings.testYouTubeHosts = ["192.168.1.3"]
        #expect(settings.isYouTube(host: "192.168.1.3"))
    }

    @Test func allowedHostsCoverSubdomains() {
        var settings = UserSettings()
        settings.allowlist = ["example.org"]
        #expect(settings.allows(host: "example.org"))
        #expect(settings.allows(host: "News.Example.org"))
        #expect(!settings.allows(host: "notexample.org"))
        #expect(!settings.allows(host: "example.org.evil.com"))
    }

    @Test func settingsRoundTripAndFallback() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let container = SharedContainer(rootURL: url)
        #expect(container.loadSettings() == UserSettings())

        var settings = UserSettings()
        settings.enabledCategories = [.ads, .cookies]
        settings.allowlist = ["example.org"]
        settings.regionalFilterIDs = [13, 6]
        try container.save(settings)
        #expect(container.loadSettings() == settings)

        try Data("not json".utf8).write(to: container.settingsURL)
        #expect(container.loadSettings() == UserSettings())
    }
}

@Suite struct UpdateStageTests {
    @Test func stageRoundTripAndDefault() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let container = SharedContainer(rootURL: url)
        #expect(container.loadUpdateStage() == .idle)
        container.save(.reload)
        #expect(container.loadUpdateStage() == .reload)
        try Data("junk".utf8).write(to: container.updateStageURL)
        #expect(container.loadUpdateStage() == .idle)
    }
}
