import AppKit
import CryptoKit
import Sparkle

// Exercise Sparkle's real network and signature checks, with a disposable host.
// No installation is permitted. The download scenario ends before extraction.
@main @MainActor
final class UpdateProbe: MirrorUserDriver {
    static let scenario = CommandLine.arguments[1]
    var offers = 0
    var errors = 0

    static func main() {
        setbuf(stdout, nil)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let base = URL(string: CommandLine.arguments[2])!
        precondition(base.host == "127.0.0.1")
        precondition(AppUpdateSources.production.backup.absoluteString == Bundle.main.infoDictionary?["SUFeedURL"] as? String)
        let driver = UpdateProbe(hostBundle: .main, delegate: nil)
        let sources = AppUpdateSources(primary: base.appendingPathComponent("updates/appcast.xml"),
                                       backup: base.appendingPathComponent("github/appcast.xml"),
                                       releases: AppUpdateSources.production.releases)
        let suite = UUID().uuidString
        let service = AppUpdateService(sources: sources, defaults: UserDefaults(suiteName: suite)!, driver: driver)
        service.start()
        precondition(service.updater.updateCheckInterval == 86400)
        precondition(!service.updater.automaticallyDownloadsUpdates)
        if scenario == "background" {
            service.updater.checkForUpdatesInBackground()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                precondition(!service.updater.sessionInProgress && driver.errors == 0)
                exit(0)
            }
        } else {
            service.checkNow()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { print("Check timed out"); exit(2) }
        withExtendedLifetime(service) { app.run() }
    }

    override func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {}
    override func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState,
                                  reply: @escaping (SPUUserUpdateChoice) -> Void) {
        offers += 1
        precondition(item.signingValidationStatus == .succeeded)
        precondition(updates?.versionTitle.contains("可更新至 " + item.displayVersionString) == true)
        if Self.scenario == "download" {
            if offers == 1 {
                reply(.install)
            } else {
                // Verify the backup bytes via loopback without invoking the installer.
                precondition(offers == 2 && updates?.isApprovedRetry(item) == true)
                let request = NSMutableURLRequest(url: item.fileURL!)
                updates!.updater(updates!.updater, willDownloadUpdate: item, with: request)
                precondition(request.url == item.fileURL && request.url?.host == "github.com")
                let package = UpdatePackage(item, sources: updates!.sources)!
                let mirror = updates!.sources.backup.deletingLastPathComponent()
                let local = mirror.appendingPathComponent(request.url!.lastPathComponent)
                let encoded = Bundle.main.infoDictionary!["SUPublicEDKey"] as! String
                let key = try! Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: encoded)!)
                Task {
                    do {
                        let (data, _) = try await URLSession.shared.data(from: local)
                        precondition(UInt64(data.count) == package.length)
                        precondition(key.isValidSignature(Data(base64Encoded: package.signature)!, for: data))
                        exit(0)
                    } catch { print(error); exit(1) }
                }
            }
        } else {
            precondition(["edge", "fallback", "tampered"].contains(Self.scenario))
            exit(0)
        }
    }

    override func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        precondition(Self.scenario == "current")
        precondition(updates?.versionTitle.contains("可更新至") == false)
        exit(0)
    }

    override func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        errors += 1
        print("Attempt failed", (error as NSError).code, error.localizedDescription)
        if updates?.canRetry(error) == true {
            super.showUpdaterError(error, acknowledgement: acknowledgement)
        } else {
            exit(Self.scenario == "offline" && errors == 2 ? 0 : 1)
        }
    }

    override func showDownloadInitiated(cancellation: @escaping () -> Void) {}
    override func showDownloadDidStartExtractingUpdate() { exit(3) }
}
