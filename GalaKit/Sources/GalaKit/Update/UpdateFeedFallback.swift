import Foundation

/// Pure feed-selection and retry/fallback state machine for app updates.
/// Mirrors `WineManager`'s policy: prefer the China R2 mirror, retry once on fast transient
/// connection/TLS drops, and fall back to GitHub Releases on DNS/timeout/HTTP/integrity failures.
public struct UpdateFeedFallback: Sendable {
    public static let mirrorFeedURL = "https://gala.feng7.cn/releases/latest/appcast.xml"
    public static let githubFeedURL = "https://github.com/NozomiX1/Gala/releases/latest/download/appcast.xml"

    /// Sparkle `SUError` codes that represent feed, download, or archive integrity failures
    /// where switching from the mirror to GitHub Releases can recover the update.
    public static let recoverableSparkleErrorCodes: Set<Int> = [
        1000, // SUAppcastParseError
        1002, // SUAppcastError
        2001, // SUDownloadError
        3000, // SUUnarchivingError
        3001, // SUSignatureError
        3002, // SUValidationError
    ]

    public enum RecoveryAction: Equatable, Sendable {
        case showError
        case retryCurrentFeed
        case fallbackToNextFeed
    }

    public let feeds: [String]
    public private(set) var currentFeedIndex: Int = 0
    private var retriedCurrentFeed = false
    private var userCancelled = false

    public init(feeds: [String] = [Self.mirrorFeedURL, Self.githubFeedURL]) {
        precondition(!feeds.isEmpty, "UpdateFeedFallback requires at least one feed URL")
        self.feeds = feeds
    }

    public var currentFeedURL: String {
        feeds[currentFeedIndex]
    }

    public var isUsingPrimaryFeed: Bool {
        currentFeedIndex == 0
    }

    public mutating func markUserCancelled() {
        userCancelled = true
    }

    public mutating func reset() {
        currentFeedIndex = 0
        retriedCurrentFeed = false
        userCancelled = false
    }

    /// Walks `NSUnderlyingErrorKey` chains (as produced by Sparkle's `SUSparkleErrorDomain` wrappers)
    /// to find the root `NSURLErrorDomain` error code, if any.
    public static func underlyingURLErrorCode(from error: Error) -> URLError.Code? {
        var current: NSError? = error as NSError
        var depth = 0
        while let nsError = current, depth < 16 {
            if nsError.domain == NSURLErrorDomain {
                return URLError.Code(rawValue: nsError.code)
            }
            current = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
        return nil
    }

    public static func isTransientConnectionError(_ code: URLError.Code?) -> Bool {
        guard let code else { return false }
        switch code {
        case .networkConnectionLost, .secureConnectionFailed, .cannotConnectToHost, .cannotLoadFromNetwork:
            return true
        default:
            return false
        }
    }

    public mutating func decideOnError(
        sparkleErrorCode: Int?,
        underlyingURLError: URLError.Code?
    ) -> RecoveryAction {
        guard !userCancelled, underlyingURLError != .cancelled else {
            return .showError
        }

        let isRecoverable: Bool
        if let sparkleErrorCode {
            isRecoverable = Self.recoverableSparkleErrorCodes.contains(sparkleErrorCode)
        } else {
            isRecoverable = underlyingURLError != nil
        }
        guard isRecoverable else {
            return .showError
        }

        // On a transient TLS/socket drop from the mirror, try the mirror once more before giving up on it
        // (for users without GitHub access). DNS failures and timeouts fall straight back to GitHub.
        if currentFeedIndex == 0,
           !retriedCurrentFeed,
           Self.isTransientConnectionError(underlyingURLError) {
            retriedCurrentFeed = true
            return .retryCurrentFeed
        }

        if currentFeedIndex + 1 < feeds.count {
            currentFeedIndex += 1
            retriedCurrentFeed = false
            return .fallbackToNextFeed
        }

        return .showError
    }
}
