import Foundation

extension RelayConfiguration {
    /// Opt in to the Relay-hosted Universal Link and explicit paste handoff for this app.
    /// The signed app still needs its matching Associated Domains entitlement.
    public static func hosted(applicationID: String, allowedLinkURLs: [String] = [],
                              appVersion: String? = nil, timeout: TimeInterval = 10) throws -> Self {
        try Self(applicationID: applicationID,
                 iosLinkOrigin: "https://\(applicationID.lowercased()).go.therelaytrack.com",
                 allowedLinkURLs: allowedLinkURLs, appVersion: appVersion, timeout: timeout)
    }
}
