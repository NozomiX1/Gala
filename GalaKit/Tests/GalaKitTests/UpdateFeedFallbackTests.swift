import Testing
import Foundation
@testable import GalaKit

@Test func updateFeedFallbackPrefersMirrorThenGitHubOnDNSOrTimeoutErrors() {
    var fallback = UpdateFeedFallback()
    #expect(fallback.currentFeedURL == UpdateFeedFallback.mirrorFeedURL)

    // DNS failure (like 114 DNS returning NoSuchRecord) skips retry and jumps straight to GitHub.
    #expect(fallback.decideOnError(sparkleErrorCode: 2001, underlyingURLError: .cannotFindHost) == .fallbackToNextFeed)
    #expect(fallback.currentFeedURL == UpdateFeedFallback.githubFeedURL)

    // If GitHub also fails, surface the error to the user.
    #expect(fallback.decideOnError(sparkleErrorCode: 2001, underlyingURLError: .timedOut) == .showError)

    // Reset returns to the mirror for the next check.
    fallback.reset()
    #expect(fallback.currentFeedURL == UpdateFeedFallback.mirrorFeedURL)
    #expect(fallback.decideOnError(sparkleErrorCode: 2001, underlyingURLError: .timedOut) == .fallbackToNextFeed)
    #expect(fallback.currentFeedURL == UpdateFeedFallback.githubFeedURL)
}

@Test func updateFeedFallbackRetriesMirrorOnceOnTransientTLSResetBeforeGitHub() {
    var fallback = UpdateFeedFallback()

    #expect(fallback.decideOnError(sparkleErrorCode: 2001, underlyingURLError: .secureConnectionFailed) == .retryCurrentFeed)
    #expect(fallback.currentFeedURL == UpdateFeedFallback.mirrorFeedURL)

    // Second transient failure on mirror falls back to GitHub.
    #expect(fallback.decideOnError(sparkleErrorCode: 2001, underlyingURLError: .networkConnectionLost) == .fallbackToNextFeed)
    #expect(fallback.currentFeedURL == UpdateFeedFallback.githubFeedURL)

    // No infinite loop on GitHub.
    #expect(fallback.decideOnError(sparkleErrorCode: 2001, underlyingURLError: .secureConnectionFailed) == .showError)
}

@Test func updateFeedFallbackFallsBackOnMirrorParseAndSignatureErrors() {
    for code in [1000, 1002, 3000, 3001, 3002] {
        var fallback = UpdateFeedFallback()
        #expect(fallback.decideOnError(sparkleErrorCode: code, underlyingURLError: nil) == .fallbackToNextFeed)
        #expect(fallback.currentFeedURL == UpdateFeedFallback.githubFeedURL)
    }
}

@Test func updateFeedFallbackNeverRetriesUpToDateOrUserCancellation() {
    for code in [1001, 1003, 1005, 4000, 4007, 4008] {
        var fallback = UpdateFeedFallback()
        #expect(fallback.decideOnError(sparkleErrorCode: code, underlyingURLError: nil) == .showError)
        #expect(fallback.currentFeedURL == UpdateFeedFallback.mirrorFeedURL)
    }

    var cancelledURL = UpdateFeedFallback()
    #expect(cancelledURL.decideOnError(sparkleErrorCode: 2001, underlyingURLError: .cancelled) == .showError)

    var userCancelled = UpdateFeedFallback()
    userCancelled.markUserCancelled()
    #expect(userCancelled.decideOnError(sparkleErrorCode: 2001, underlyingURLError: .cannotFindHost) == .showError)
}

@Test func underlyingURLErrorCodeWalksNestedSparkleErrorChains() {
    // Matches the exact 3-level nesting Sparkle logged during the 2.3.1 DNS failure.
    let urlError = NSError(domain: NSURLErrorDomain, code: URLError.cannotFindHost.rawValue)
    let innerSparkle = NSError(domain: "SUSparkleErrorDomain", code: 2001, userInfo: [NSUnderlyingErrorKey: urlError])
    let outerSparkle = NSError(domain: "SUSparkleErrorDomain", code: 2001, userInfo: [NSUnderlyingErrorKey: innerSparkle])

    #expect(UpdateFeedFallback.underlyingURLErrorCode(from: outerSparkle) == .cannotFindHost)
    #expect(UpdateFeedFallback.underlyingURLErrorCode(from: NSError(domain: "Other", code: 1)) == nil)
}
