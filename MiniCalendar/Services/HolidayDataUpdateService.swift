import CryptoKit
import Foundation

enum HolidayDataUpdateConfiguration {
    static let schemaVersion = 1
    static let minimumRevision = 1
    // EdgeOne 作为主源，GitHub Raw 作为备用源。
    static let endpoints: [URL] = [
        URL(string: "https://minicalendar-holiday-data.edgeone.dev/")!,
        URL(string: "https://raw.githubusercontent.com/xmzx000/minicalendar-holiday-data/main/")!
    ]
    static let publicKeyBase64 = "ZxixnbdpcuszkIZYvfqiqgrPgqosM5Fa1kLgZKSJD+4="

    static var cacheRoot: URL {
        HolidayService.downloadedDataDirectory.deletingLastPathComponent()
    }
    static var activeDataDirectory: URL { cacheRoot.appendingPathComponent("active", isDirectory: true) }
}

struct HolidayDataManifest: Codable, Equatable {
    struct Dataset: Codable, Equatable {
        let year: Int
        let version: String
        let path: String
        let sha256: String
    }
    let schemaVersion: Int
    let revision: Int
    let generatedAt: String
    let datasets: [Dataset]
}

protocol HolidayDataDownloading {
    func download(_ request: URLRequest) async throws -> (Data, URLResponse)
}

extension URLSession: HolidayDataDownloading {
    func download(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await data(for: request)
    }
}

@MainActor
final class HolidayDataUpdateService {
    private enum UpdateError: Error { case invalidEndpoint, response, oversized, signature, manifest, digest, year }
    private static let lastAttemptKey = "holidayDataUpdates.lastAttempt"
    private static let lastMissingCurrentYearAttemptKey = "holidayDataUpdates.lastMissingCurrentYearAttempt"
    private static let lastRevisionKey = "holidayDataUpdates.lastRevision"
    private static let regularInterval: TimeInterval = 7 * 24 * 60 * 60
    private static let missingCurrentYearInterval: TimeInterval = 24 * 60 * 60

    private let holidays: HolidayService
    private let defaults: UserDefaults
    private let downloader: HolidayDataDownloading
    private let endpoints: [URL]
    private let publicKey: Data?
    private let cacheRoot: URL
    private let now: () -> Date
    private var task: Task<Bool, Never>?
    private var needsCacheRepair = false

    private(set) var statusText = "尚未检查数据更新"
    private(set) var isChecking = false
    var onDataChanged: (() -> Void)?

    var coverageText: String {
        let years = holidays.supportedYears.map { "\($0) 年" }.joined(separator: "、")
        return years.isEmpty ? "尚无已核验的放假与调休数据" : "已收录：\(years)"
    }

    init(holidays: HolidayService = .shared, defaults: UserDefaults = .standard,
         downloader: HolidayDataDownloading? = nil,
         endpoints: [URL] = HolidayDataUpdateConfiguration.endpoints,
         publicKey: Data? = Data(base64Encoded: HolidayDataUpdateConfiguration.publicKeyBase64),
         cacheRoot: URL = HolidayDataUpdateConfiguration.cacheRoot,
         now: @escaping () -> Date = Date.init) {
        self.holidays = holidays
        self.defaults = defaults
        self.endpoints = endpoints
        self.publicKey = publicKey
        self.cacheRoot = cacheRoot
        self.now = now
        if let downloader = downloader {
            self.downloader = downloader
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 8
            configuration.timeoutIntervalForResource = 15
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            self.downloader = URLSession(configuration: configuration)
        }
        if let publicKey = publicKey, restoreVerifiedCache(publicKeyData: publicKey) {
            statusText = "已加载验证过的数据"
        } else if defaults.integer(forKey: Self.lastRevisionKey) > 0 {
            needsCacheRepair = true
            statusText = "本地更新缓存未通过校验"
        }
    }

    func checkIfNeeded() {
        let checkDate = now()
        let currentYearIsMissing = holidays.schedule(for: checkDate.year) == nil
        let lastAttemptKey = currentYearIsMissing
            ? Self.lastMissingCurrentYearAttemptKey
            : Self.lastAttemptKey
        let last = defaults.object(forKey: lastAttemptKey) as? Date ?? .distantPast
        let interval = currentYearIsMissing || needsCacheRepair ? Self.missingCurrentYearInterval : Self.regularInterval
        guard checkDate.timeIntervalSince(last) >= interval else { return }
        start(force: false)
    }

    func checkNow() { start(force: true) }

    private func start(force: Bool) {
        guard task == nil else { return }
        task = Task { [weak self] in
            guard let self = self else { return false }
            let changed = await self.performCheck(force: force)
            self.task = nil
            return changed
        }
    }

    func waitForCheck() async -> Bool { await task?.value ?? false }

    @discardableResult
    func performCheck(force: Bool = true) async -> Bool {
        guard !isChecking else { return false }
        guard !endpoints.isEmpty, let publicKey = publicKey else {
            statusText = "数据更新地址尚未配置"
            return false
        }
        isChecking = true
        statusText = "正在检查数据…"
        defer { isChecking = false }
        let attemptDate = now()
        defaults.set(attemptDate, forKey: Self.lastAttemptKey)
        if holidays.schedule(for: attemptDate.year) == nil {
            defaults.set(attemptDate, forKey: Self.lastMissingCurrentYearAttemptKey)
        }

        var sawVerifiedManifest = false
        for endpoint in endpoints {
            do {
                let changed = try await update(from: endpoint, publicKeyData: publicKey, force: force)
                statusText = changed ? "放假与调休数据已更新" : "放假与调休数据已是最新"
                return changed
            } catch UpdateError.signature, UpdateError.digest, UpdateError.manifest, UpdateError.year {
                sawVerifiedManifest = true
                continue
            } catch {
                continue
            }
        }
        statusText = sawVerifiedManifest ? "更新数据未通过校验，已保留本地数据" : "暂时无法检查，继续使用本地数据"
        return false
    }

    private func request(_ url: URL) -> URLRequest {
        var value = URLRequest(url: url)
        value.setValue("application/json", forHTTPHeaderField: "Accept")
        value.setValue("MiniCalendar/1", forHTTPHeaderField: "User-Agent")
        return value
    }

    private func fetch(_ url: URL, limit: Int) async throws -> Data {
        let (data, response) = try await downloader.download(request(url))
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) { throw UpdateError.response }
        guard !data.isEmpty, data.count <= limit else { throw UpdateError.oversized }
        return data
    }

    private func update(from base: URL, publicKeyData: Data, force: Bool) async throws -> Bool {
        guard base.scheme == "https", base.host != nil else { throw UpdateError.invalidEndpoint }
        let manifestData = try await fetch(base.appendingPathComponent("manifest.json"), limit: 256 * 1024)
        let signatureText = try await fetch(base.appendingPathComponent("manifest.sig"), limit: 1024)
        guard let signature = Data(base64Encoded: String(decoding: signatureText, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKeyData),
              key.isValidSignature(signature, for: manifestData) else { throw UpdateError.signature }

        let manifest = try JSONDecoder().decode(HolidayDataManifest.self, from: manifestData)
        let previousRevision = defaults.integer(forKey: Self.lastRevisionKey)
        try validate(manifest, previousRevision: previousRevision)
        if manifest.revision == previousRevision && !force { return false }
        if manifest.revision == previousRevision,
           FileManager.default.fileExists(atPath: cacheRoot.appendingPathComponent("manifest.json").path) { return false }

        var files: [(String, Data)] = []
        for dataset in manifest.datasets {
            let data = try await fetch(base.appendingPathComponent(dataset.path), limit: 128 * 1024)
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest == dataset.sha256 else { throw UpdateError.digest }
            let decoded = try HolidayService.validateDownloadedData(data, filename: "\(dataset.year).json")
            guard decoded.year == dataset.year, decoded.version == dataset.version else { throw UpdateError.year }
            files.append(("\(dataset.year).json", data))
        }
        try install(files: files, manifest: manifestData, signature: signatureText)
        holidays.reloadCachedData(from: cacheRoot.appendingPathComponent("active", isDirectory: true))
        defaults.set(manifest.revision, forKey: Self.lastRevisionKey)
        needsCacheRepair = false
        NotificationCenter.default.post(name: HolidayService.dataDidChange, object: nil)
        onDataChanged?()
        return true
    }

    private func validate(_ manifest: HolidayDataManifest, previousRevision: Int) throws {
        guard manifest.schemaVersion == HolidayDataUpdateConfiguration.schemaVersion,
              manifest.revision >= HolidayDataUpdateConfiguration.minimumRevision,
              manifest.revision >= previousRevision,
              Date.from(string: manifest.generatedAt) != nil,
              !manifest.datasets.isEmpty, manifest.datasets.count <= 20 else { throw UpdateError.manifest }
        var years = Set<Int>()
        for item in manifest.datasets {
            guard (1900...2100).contains(item.year), years.insert(item.year).inserted,
                  item.path == "years/\(item.year).json",
                  !item.version.isEmpty,
                  item.sha256.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil
            else { throw UpdateError.manifest }
        }
    }

    private func install(files: [(String, Data)], manifest: Data, signature: Data) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
        let active = cacheRoot.appendingPathComponent("active", isDirectory: true)
        let staging = cacheRoot.appendingPathComponent("staging-\(UUID().uuidString)", isDirectory: true)
        let backup = cacheRoot.appendingPathComponent("backup-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        do {
            for (name, data) in files { try data.write(to: staging.appendingPathComponent(name), options: .atomic) }
            if fm.fileExists(atPath: active.path) { try fm.moveItem(at: active, to: backup) }
            do { try fm.moveItem(at: staging, to: active) }
            catch {
                if fm.fileExists(atPath: backup.path) { try? fm.moveItem(at: backup, to: active) }
                throw error
            }
            try manifest.write(to: cacheRoot.appendingPathComponent("manifest.json"), options: .atomic)
            try signature.write(to: cacheRoot.appendingPathComponent("manifest.sig"), options: .atomic)
            if fm.fileExists(atPath: backup.path) { try? fm.removeItem(at: backup) }
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
    }

    private func restoreVerifiedCache(publicKeyData: Data) -> Bool {
        do {
            let manifestData = try Data(contentsOf: cacheRoot.appendingPathComponent("manifest.json"))
            let signatureText = try String(
                contentsOf: cacheRoot.appendingPathComponent("manifest.sig"), encoding: .utf8
            )
            guard let signature = Data(base64Encoded: signatureText.trimmingCharacters(in: .whitespacesAndNewlines)),
                  let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKeyData),
                  key.isValidSignature(signature, for: manifestData) else { return false }
            let manifest = try JSONDecoder().decode(HolidayDataManifest.self, from: manifestData)
            try validate(manifest, previousRevision: 0)
            let savedRevision = defaults.integer(forKey: Self.lastRevisionKey)
            guard savedRevision == 0 || manifest.revision >= savedRevision else { return false }
            let active = cacheRoot.appendingPathComponent("active", isDirectory: true)
            let expectedNames = Set(manifest.datasets.map { "\($0.year).json" })
            let actualNames = Set(try FileManager.default.contentsOfDirectory(atPath: active.path)
                .filter { $0.hasSuffix(".json") })
            guard actualNames == expectedNames else { return false }
            for dataset in manifest.datasets {
                let data = try Data(contentsOf: active.appendingPathComponent("\(dataset.year).json"))
                let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                guard digest == dataset.sha256 else { return false }
                let decoded = try HolidayService.validateDownloadedData(data, filename: "\(dataset.year).json")
                guard decoded.version == dataset.version else { return false }
            }
            holidays.reloadCachedData(from: active)
            defaults.set(manifest.revision, forKey: Self.lastRevisionKey)
            return true
        } catch {
            return false
        }
    }
}
