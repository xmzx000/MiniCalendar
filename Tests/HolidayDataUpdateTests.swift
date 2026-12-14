import CryptoKit
import Foundation

@main
struct HolidayDataUpdateTests {
    @MainActor static func main() async {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("holiday-update-tests-\(UUID().uuidString)")
        let cache = root.appendingPathComponent("cache", isDirectory: true)
        try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = "MiniCalendar-holiday-update-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let privateKey = Curve25519.Signing.PrivateKey()
        let primary = URL(string: "https://primary.invalid/data/")!
        let fallback = URL(string: "https://fallback.example/data/")!
        let downloader = FixtureDownloader()
        let rawYear = try! Data(contentsOf: Bundle.main.resourceURL!.appendingPathComponent("HolidayData/2026.json"))

        // The checked-in distribution must match the public key embedded in the app.
        let publishedManifest = try! Data(contentsOf: URL(fileURLWithPath: "HolidayDataDistribution/manifest.json"))
        let publishedSignatureText = try! String(contentsOfFile: "HolidayDataDistribution/manifest.sig", encoding: .utf8)
        let publishedSignature = Data(base64Encoded: publishedSignatureText.trimmingCharacters(in: .whitespacesAndNewlines))!
        let publishedKey = try! Curve25519.Signing.PublicKey(rawRepresentation:
            Data(base64Encoded: HolidayDataUpdateConfiguration.publicKeyBase64)!)
        precondition(publishedKey.isValidSignature(publishedSignature, for: publishedManifest))

        // Missing current-year data retries immediately, then at most once every 24 hours.
        let missingSuite = "MiniCalendar-holiday-update-missing-\(UUID().uuidString)"
        let missingDefaults = UserDefaults(suiteName: missingSuite)!
        defer { missingDefaults.removePersistentDomain(forName: missingSuite) }
        var missingDate = Date.from(string: "2026-12-31")!.addingTimeInterval(23 * 60 * 60)
        let previousYearDownloader = FixtureDownloader()
        let previousYearUpdates = HolidayDataUpdateService(
            holidays: HolidayService(resourceDirectory: Bundle.main.resourceURL!.appendingPathComponent("HolidayData")),
            defaults: missingDefaults, downloader: previousYearDownloader, endpoints: [fallback],
            publicKey: privateKey.publicKey.rawRepresentation,
            cacheRoot: root.appendingPathComponent("previous-year-cache"), now: { missingDate }
        )
        _ = await previousYearUpdates.performCheck()
        precondition(previousYearDownloader.requested.count == 1)

        let missingDownloader = FixtureDownloader()
        missingDate = Date.from(string: "2027-01-01")!
        let missingUpdates = HolidayDataUpdateService(
            holidays: HolidayService(resourceDirectory: nil), defaults: missingDefaults,
            downloader: missingDownloader, endpoints: [fallback],
            publicKey: privateKey.publicKey.rawRepresentation,
            cacheRoot: root.appendingPathComponent("missing-cache"), now: { missingDate }
        )
        missingUpdates.checkIfNeeded()
        _ = await missingUpdates.waitForCheck()
        precondition(missingDownloader.requested.count == 1,
                     "Missing current year must check immediately even after a recent regular check")
        missingDate = missingDate.addingTimeInterval(23 * 60 * 60)
        missingUpdates.checkIfNeeded()
        _ = await missingUpdates.waitForCheck()
        precondition(missingDownloader.requested.count == 1, "Failed check must be throttled for 24 hours")
        missingDate = missingDate.addingTimeInterval(60 * 60)
        missingUpdates.checkIfNeeded()
        _ = await missingUpdates.waitForCheck()
        precondition(missingDownloader.requested.count == 2, "Missing current year must retry after 24 hours")

        // A missing next year does not increase the frequency while the current year is available.
        let regularSuite = "MiniCalendar-holiday-update-regular-\(UUID().uuidString)"
        let regularDefaults = UserDefaults(suiteName: regularSuite)!
        defer { regularDefaults.removePersistentDomain(forName: regularSuite) }
        let regularDownloader = FixtureDownloader()
        var regularDate = Date.from(string: "2026-12-01")!
        let regularUpdates = HolidayDataUpdateService(
            holidays: HolidayService(resourceDirectory: Bundle.main.resourceURL!.appendingPathComponent("HolidayData")),
            defaults: regularDefaults, downloader: regularDownloader, endpoints: [fallback],
            publicKey: privateKey.publicKey.rawRepresentation,
            cacheRoot: root.appendingPathComponent("regular-cache"), now: { regularDate }
        )
        regularUpdates.checkIfNeeded()
        _ = await regularUpdates.waitForCheck()
        precondition(regularDownloader.requested.count == 1)
        regularDate = regularDate.addingTimeInterval(6 * 24 * 60 * 60)
        regularUpdates.checkIfNeeded()
        _ = await regularUpdates.waitForCheck()
        precondition(regularDownloader.requested.count == 1, "Available current year must keep the weekly interval")
        regularDate = regularDate.addingTimeInterval(24 * 60 * 60)
        regularUpdates.checkIfNeeded()
        _ = await regularUpdates.waitForCheck()
        precondition(regularDownloader.requested.count == 2, "Weekly check must resume after seven days")

        func publish(revision: Int, yearData: Data = rawYear, digest: String? = nil) {
            let hash = digest ?? SHA256.hash(data: yearData).map { String(format: "%02x", $0) }.joined()
            let manifest = HolidayDataManifest(schemaVersion: 1, revision: revision, generatedAt: "2026-09-03",
                datasets: [.init(year: 2026, version: "2026.1", path: "years/2026.json", sha256: hash)])
            let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
            let data = try! encoder.encode(manifest)
            let signature = try! privateKey.signature(for: data).base64EncodedData()
            downloader.responses[fallback.appendingPathComponent("manifest.json")] = data
            downloader.responses[fallback.appendingPathComponent("manifest.sig")] = signature
            downloader.responses[fallback.appendingPathComponent("years/2026.json")] = yearData
        }

        publish(revision: 1)
        let holidays = HolidayService(resourceDirectory: nil)
        let updates = HolidayDataUpdateService(holidays: holidays, defaults: defaults, downloader: downloader,
            endpoints: [primary, fallback], publicKey: privateKey.publicKey.rawRepresentation,
            cacheRoot: cache, now: { Date.from(string: "2026-09-03")! })
        let firstUpdate = await updates.performCheck()
        precondition(firstUpdate)
        precondition(holidays.supportedYears == [2026])
        precondition(holidays.isHoliday(date: Date.from(string: "2026-10-01")!))
        precondition(downloader.requested.first?.host == "primary.invalid" && downloader.requested.contains { $0.host == "fallback.example" },
                     "Unavailable primary must fall back to the second endpoint")
        let installed = try! Data(contentsOf: cache.appendingPathComponent("active/2026.json"))
        precondition(installed == rawYear)

        // A correctly signed manifest with a wrong file digest must not replace known-good cached data.
        publish(revision: 2, digest: String(repeating: "0", count: 64))
        let tamperedUpdate = await updates.performCheck()
        precondition(!tamperedUpdate)
        precondition(updates.statusText.contains("未通过校验"))
        precondition(try! Data(contentsOf: cache.appendingPathComponent("active/2026.json")) == rawYear)

        // A validly signed older revision is a replay and must also be rejected.
        publish(revision: 0)
        let replayedUpdate = await updates.performCheck()
        precondition(!replayedUpdate)
        precondition(try! Data(contentsOf: cache.appendingPathComponent("active/2026.json")) == rawYear)

        // Restarting offline still loads the last validated cache.
        let restarted = HolidayService(resourceDirectory: nil)
        _ = HolidayDataUpdateService(holidays: restarted, defaults: defaults, downloader: FixtureDownloader(),
            endpoints: [fallback], publicKey: privateKey.publicKey.rawRepresentation,
            cacheRoot: cache, now: { Date.from(string: "2026-09-03")! })
        precondition(restarted.supportedYears == [2026])
        print("PASS: signed updates, fallback, validation, replay rejection, atomic cache, offline restart and dynamic retry intervals")
    }
}

private final class FixtureDownloader: HolidayDataDownloading {
    var responses: [URL: Data] = [:]
    var requested: [URL] = []
    func download(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = request.url!
        requested.append(url)
        guard let data = responses[url] else { throw URLError(.cannotConnectToHost) }
        return (data, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
