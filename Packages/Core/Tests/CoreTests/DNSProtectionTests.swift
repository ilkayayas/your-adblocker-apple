import Foundation
import Testing
@testable import Core

@Suite struct DNSProtectionTests {
    @Test func defaults() {
        let dns = DNSProtection()
        #expect(!dns.enabled)
        #expect(dns.mode == .local)
        // No service is preselected; the user has to choose one.
        #expect(dns.nativeServerURL == nil)
        #expect(!DNSProvider.all.contains { $0.url.contains("adguard") })
    }

    @Test func providersHaveDistinctIDsAndHTTPSAddresses() {
        #expect(Set(DNSProvider.all.map(\.id)).count == DNSProvider.all.count)
        for provider in DNSProvider.all {
            #expect(DNSProtection.validatedDoHURL(provider.url) != nil, "\(provider.id)")
            #expect(provider.id != DNSProvider.customID)
        }
    }

    @Test func customAddressMustBeHTTPS() {
        var dns = DNSProtection()
        dns.providerID = DNSProvider.customID
        dns.customURL = "  https://dns.example.org/dns-query "
        #expect(dns.nativeServerURL?.absoluteString == "https://dns.example.org/dns-query")
        for bad in ["", "dns.example.org", "http://dns.example.org/dns-query", "https://localhost/x", "tls://dns.example.org"] {
            dns.customURL = bad
            #expect(dns.nativeServerURL == nil, "\(bad)")
        }
    }

    @Test func choosingAService() {
        var dns = DNSProtection()
        dns.providerID = "libredns"
        #expect(dns.nativeServerURL?.absoluteString == "https://doh.libredns.gr/noads")
        dns.providerID = "gone"
        #expect(dns.nativeServerURL == nil)
    }

    @Test func countersPerDay() {
        var counters = DNSCounters()
        let day1 = Date(timeIntervalSince1970: 1_800_000_000)
        counters.add(total: 10, blocked: 3, on: day1)
        counters.add(total: 5, blocked: 1, on: day1)
        counters.add(total: 7, blocked: 7, on: day1 + 86400)
        #expect(counters.day(day1) == DNSCounters.Day(total: 15, blocked: 4))
        #expect(counters.day(day1 + 86400) == DNSCounters.Day(total: 7, blocked: 7))
        for offset in 2..<40 {
            counters.add(total: 1, blocked: 0, on: day1 + Double(offset) * 86400)
        }
        #expect(counters.days.count == 31)
        #expect(counters.day(day1) == DNSCounters.Day())
    }

    @Test func allowedSitesBecomeDNSExceptions() {
        var settings = UserSettings()
        settings.allowlist = ["example.org", "ntv.com.tr"]
        #expect(settings.dnsAllowlistRules == "@@||example.org^\n@@||ntv.com.tr^")
    }

    @Test func wifiExceptions() {
        var dns = DNSProtection()
        dns.addWiFiException("  Office ")
        dns.addWiFiException("home")
        dns.addWiFiException("Office")
        dns.addWiFiException("   ")
        #expect(dns.wifiExceptions == ["home", "Office"])
    }

    @Test func settingsWithoutDNSKeepWorking() throws {
        let old = #"{"allowlist":[],"enabledCategories":["ads"],"protectionEnabled":true}"#
        let settings = try JSONDecoder().decode(UserSettings.self, from: Data(old.utf8))
        #expect(settings.dns == DNSProtection())
    }
}
