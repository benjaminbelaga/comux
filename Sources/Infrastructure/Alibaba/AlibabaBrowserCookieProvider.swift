import Foundation
import Domain

/// Compatibility placeholder for upstream's optional automatic cookie import.
public struct AlibabaBrowserCookieProvider: AlibabaCookieProviding {
    public init() {}

    public func extractBrowserCookies() -> String? {
        AppLog.probes.debug("Alibaba: Automatic browser-cookie import is disabled in this build")
        return nil
    }
}
