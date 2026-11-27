import Foundation
import GalaKit
import Sparkle

/// Owns Gala's Sparkle updater and transparently retries / falls back from the Cloudflare R2 mirror
/// (`gala.feng7.cn`) to GitHub Releases when feed or download errors occur.
@MainActor
final class AppUpdater {
    let updater: SPUUpdater

    private let coordinator: UpdaterFallbackCoordinator
    private let userDriver: FallbackUserDriver

    init() {
        let coordinator = UpdaterFallbackCoordinator()
        let standardDriver = SPUStandardUserDriver(hostBundle: .main, delegate: nil)
        let userDriver = FallbackUserDriver(standard: standardDriver, coordinator: coordinator)
        let updater = SPUUpdater(
            hostBundle: .main,
            applicationBundle: .main,
            userDriver: userDriver,
            delegate: coordinator
        )

        self.coordinator = coordinator
        self.userDriver = userDriver
        self.updater = updater

        do {
            try updater.start()
        } catch {
            NSLog("Gala: failed to start Sparkle updater: %@", error.localizedDescription)
        }
    }
}

@MainActor
private final class UpdaterFallbackCoordinator: NSObject, SPUUpdaterDelegate {
    private var fallback = UpdateFeedFallback()
    private var pendingRecoveryAction: UpdateFeedFallback.RecoveryAction?
    private var handledErrorInUserDriver = false

    func markUserCancelled() {
        fallback.markUserCancelled()
    }

    /// Called by `FallbackUserDriver` before Sparkle presents an error alert.
    /// Returns `true` when the error should be suppressed because a retry or fallback check will run next.
    func shouldSuppressErrorForRecovery(_ error: Error) -> Bool {
        handledErrorInUserDriver = true
        let action = decideRecovery(for: error)
        if action != .showError {
            pendingRecoveryAction = action
            return true
        }
        return false
    }

    func feedURLString(for updater: SPUUpdater) -> String? {
        fallback.currentFeedURL
    }

    func updater(
        _ updater: SPUUpdater,
        didFinishUpdateCycleFor updateCheck: SPUUpdateCheck,
        error: (any Error)?
    ) {
        let action: UpdateFeedFallback.RecoveryAction
        if let pending = pendingRecoveryAction {
            pendingRecoveryAction = nil
            handledErrorInUserDriver = false
            action = pending
        } else if handledErrorInUserDriver {
            handledErrorInUserDriver = false
            action = .showError
        } else if let error {
            // Background checks skip `showUpdaterError`, so decide fallback here.
            action = decideRecovery(for: error)
        } else {
            action = .showError
        }

        switch action {
        case .retryCurrentFeed, .fallbackToNextFeed:
            switch updateCheck {
            case .updates:
                updater.checkForUpdates()
            case .updatesInBackground:
                updater.checkForUpdatesInBackground()
            case .updateInformation:
                updater.checkForUpdateInformation()
            @unknown default:
                fallback.reset()
            }
        case .showError:
            fallback.reset()
        }
    }

    private func decideRecovery(for error: Error) -> UpdateFeedFallback.RecoveryAction {
        let nsError = error as NSError
        let sparkleCode = nsError.domain == SUSparkleErrorDomain ? nsError.code : nil
        let urlCode = UpdateFeedFallback.underlyingURLErrorCode(from: error)
        return fallback.decideOnError(sparkleErrorCode: sparkleCode, underlyingURLError: urlCode)
    }
}

/// Forwards every UI call to `SPUStandardUserDriver`, suppressing error alerts only when
/// `UpdaterFallbackCoordinator` is about to retry the mirror or fall back to GitHub Releases.
@MainActor
private final class FallbackUserDriver: NSObject, SPUUserDriver {
    private let standard: SPUStandardUserDriver
    private let coordinator: UpdaterFallbackCoordinator

    init(standard: SPUStandardUserDriver, coordinator: UpdaterFallbackCoordinator) {
        self.standard = standard
        self.coordinator = coordinator
        super.init()
    }

    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        standard.show(request, reply: reply)
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        standard.showUserInitiatedUpdateCheck { [weak self] in
            self?.coordinator.markUserCancelled()
            cancellation()
        }
    }

    func showUpdateFound(
        with appcastItem: SUAppcastItem,
        state: SPUUserUpdateState,
        reply: @escaping (SPUUserUpdateChoice) -> Void
    ) {
        standard.showUpdateFound(with: appcastItem, state: state, reply: reply)
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {
        standard.showUpdateReleaseNotes(with: downloadData)
    }

    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {
        standard.showUpdateReleaseNotesFailedToDownloadWithError(error)
    }

    func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        standard.showUpdateNotFoundWithError(error, acknowledgement: acknowledgement)
    }

    func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        if coordinator.shouldSuppressErrorForRecovery(error) {
            acknowledgement()
            return
        }
        standard.showUpdaterError(error, acknowledgement: acknowledgement)
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        standard.showDownloadInitiated { [weak self] in
            self?.coordinator.markUserCancelled()
            cancellation()
        }
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        standard.showDownloadDidReceiveExpectedContentLength(expectedContentLength)
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        standard.showDownloadDidReceiveData(ofLength: length)
    }

    func showDownloadDidStartExtractingUpdate() {
        standard.showDownloadDidStartExtractingUpdate()
    }

    func showExtractionReceivedProgress(_ progress: Double) {
        standard.showExtractionReceivedProgress(progress)
    }

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        standard.showReady(toInstallAndRelaunch: reply)
    }

    func showInstallingUpdate(
        withApplicationTerminated applicationTerminated: Bool,
        retryTerminatingApplication: @escaping () -> Void
    ) {
        standard.showInstallingUpdate(
            withApplicationTerminated: applicationTerminated,
            retryTerminatingApplication: retryTerminatingApplication
        )
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        standard.showUpdateInstalledAndRelaunched(relaunched, acknowledgement: acknowledgement)
    }

    func dismissUpdateInstallation() {
        standard.dismissUpdateInstallation()
    }

    func showUpdateInFocus() {
        standard.showUpdateInFocus()
    }
}
