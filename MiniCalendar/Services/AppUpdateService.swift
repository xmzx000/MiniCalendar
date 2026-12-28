import AppKit
import Sparkle

/// The signed enclosure always identifies the canonical GitHub asset.
/// Both mirrors serve the exact same bytes, including the feed signature.
struct AppUpdateSources {
    let primary: URL
    let backup: URL
    let releases: URL

    static var production: Self {
        let edge = DistributionHost.root.appendingPathComponent("updates", isDirectory: true)
        let releases = URL(string: "https://github.com/xmzx000/MiniCalendar/releases/")!
        return Self(primary: edge.appendingPathComponent("appcast.xml"),
                    backup: releases.appendingPathComponent("latest/download/appcast.xml"),
                    releases: releases.appendingPathComponent("download", isDirectory: true))
    }

    func archive(version: String, onEdge: Bool) -> URL? {
        guard version.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil else { return nil }
        let base = onEdge ? primary.deletingLastPathComponent() : releases
        return base.appendingPathComponent("v" + version)
            .appendingPathComponent("MiniCalendar-\(version)-Universal.zip")
    }
}

// Consent is scoped to one exact, signed enclosure across a network retry.
struct UpdatePackage: Equatable {
    let build: String
    let version: String
    let signature: String
    let length: UInt64

    init?(_ item: SUAppcastItem, sources: AppUpdateSources) {
        guard item.signingValidationStatus == .succeeded,
              let url = item.fileURL,
              url == sources.archive(version: item.displayVersionString, onEdge: false),
              let enclosure = item.propertiesDictionary["enclosure"] as? [String: Any],
              let signature = enclosure["sparkle:edSignature"] as? String,
              Data(base64Encoded: signature)?.count == 64, item.contentLength > 0 else { return nil }
        build = item.versionString
        version = item.displayVersionString
        self.signature = signature
        length = item.contentLength
    }
}

@MainActor
class MirrorUserDriver: SPUStandardUserDriver {
    weak var updates: AppUpdateService?

    override func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        if updates?.canRetry(error) == true {
            // Let Sparkle close its current progress UI before starting the backup cycle.
            acknowledgement()
        } else {
            super.showUpdaterError(error, acknowledgement: acknowledgement)
        }
    }

    override func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState,
                                  reply: @escaping (SPUUserUpdateChoice) -> Void) {
        if state.stage == .notDownloaded, updates?.isApprovedRetry(item) == true {
            super.dismissUpdateInstallation()
            reply(.install)
        } else {
            super.showUpdateFound(with: item, state: state, reply: reply)
        }
    }
}

@MainActor
final class AppUpdateService: NSObject, SPUUpdaterDelegate {
    let sources: AppUpdateSources
    private let defaults: UserDefaults
    private let driver: MirrorUserDriver
    private(set) lazy var updater = SPUUpdater(hostBundle: .main, applicationBundle: .main,
                                              userDriver: driver, delegate: self)
    private var usingBackup = false
    private var downloading = false
    private var approved: UpdatePackage?
    private var startupError: Error?
    private static let versionKey = "updates.available"
    private var available: String? {
        guard let saved = defaults.dictionary(forKey: Self.versionKey) as? [String: String],
              let build = saved["build"].flatMap(Int.init),
              let current = Bundle.main.infoDictionary?["CFBundleVersion"] as? String,
              let installed = Int(current), build > installed else { return nil }
        return saved["version"]
    }

    var versionTitle: String {
        let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        return "当前版本 \(current)" + (available.map { "  ·  可更新至 \($0)" } ?? "")
    }

    init(sources: AppUpdateSources = .production, defaults: UserDefaults = .standard,
         driver: MirrorUserDriver? = nil) {
        self.sources = sources
        self.defaults = defaults
        self.driver = driver ?? MirrorUserDriver(hostBundle: .main, delegate: nil)
        super.init()
        self.driver.updates = self
    }

    func start() {
        do { try updater.start() } catch { startupError = error }
    }

    func checkNow() {
        if let startupError {
            NSAlert(error: startupError).runModal()
        } else if updater.canCheckForUpdates {
            updater.checkForUpdates()
        }
    }

    func feedURLString(for updater: SPUUpdater) -> String? {
        (usingBackup ? sources.backup : sources.primary).absoluteString
    }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem,
                 updateCheck: SPUUpdateCheck) throws {
        guard UpdatePackage(item, sources: sources) != nil else {
            throw NSError(domain: SUSparkleErrorDomain, code: Int(SUError.appcastParseError.rawValue),
                          userInfo: [NSLocalizedDescriptionKey: "更新清单或安装包信息未通过验证。"])
        }
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        guard let package = UpdatePackage(item, sources: sources) else { return }
        defaults.set(["version": package.version, "build": package.build], forKey: Self.versionKey)
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        defaults.removeObject(forKey: Self.versionKey)
    }

    func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice,
                 forUpdate item: SUAppcastItem, state: SPUUserUpdateState) {
        if choice == .skip { defaults.removeObject(forKey: Self.versionKey) }
        approved = choice == .install ? UpdatePackage(item, sources: sources) : nil
    }

    func isApprovedRetry(_ item: SUAppcastItem) -> Bool {
        guard usingBackup, let approved else { return false }
        return approved == UpdatePackage(item, sources: sources)
    }

    func updater(_ updater: SPUUpdater, willDownloadUpdate item: SUAppcastItem,
                 with request: NSMutableURLRequest) {
        downloading = true
        if !usingBackup, let package = UpdatePackage(item, sources: sources) {
            request.url = sources.archive(version: package.version, onEdge: true)
            request.timeoutInterval = 15
        }
    }

    func userDidCancelDownload(_ updater: SPUUpdater) { approved = nil }

    func canRetry(_ error: Error) -> Bool {
        let failure = error as NSError
        guard !usingBackup, failure.domain == SUSparkleErrorDomain,
              let code = SUError(rawValue: Int32(clamping: failure.code)) else { return false }
        if let cause = failure.userInfo[NSUnderlyingErrorKey] as? URLError, cause.code == .cancelled { return false }
        if downloading {
            return approved != nil && (code == .downloadError || code == .signatureError)
        }
        return code == .downloadError || code == .appcastParseError || code == .appcastError
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor check: SPUUpdateCheck, error: Error?) {
        let retry = error.map(canRetry) ?? false
        let retryDownload = downloading && approved != nil
        downloading = false
        guard retry else {
            usingBackup = false
            approved = nil
            return
        }
        usingBackup = true
        if retryDownload || check == .updates {
            updater.checkForUpdates()
        } else if check == .updateInformation {
            updater.checkForUpdateInformation()
        } else {
            updater.checkForUpdatesInBackground()
        }
    }
}
