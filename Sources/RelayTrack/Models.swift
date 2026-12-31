import Foundation

/// Safe SDK failures. No server bodies, referral values or system exception text.
public enum RelayError: String, Error, Sendable {
    /// A setting or an argument is not valid.
    case invalidConfiguration = "invalid_configuration"
    /// The SDK already runs with a different configuration.
    case configurationMismatch = "configuration_mismatch"
    /// ``RelayTrack/initialize(_:initialURL:onDiagnostic:)`` has not run yet.
    case notInitialized = "not_initialized"
    /// The SDK could not save its data. Later calls fail too until the app restarts.
    case storage = "storage_failure"
    /// The saved data is not readable. The SDK does not replace it with a new identity.
    case corruptState = "invalid_persisted_state"
    /// A temporary failure, such as a missing connection, a timeout or a busy server.
    case network = "network_unavailable"
    /// Relay Track refused the request. The same request fails again.
    case backendRejected = "backend_rejected"
    /// The referral already belongs to another RevenueCat customer.
    case referralAlreadyAssigned = "referral_already_assigned"
    /// The answer of the server did not have the expected form.
    case invalidResponse = "invalid_response"
    /// The application in Relay Track does not support this setup.
    case incompatibleApplication = "incompatible_application"
}

/// Public IDs identify an application; they never authorize identity binding or billing.
public struct RelayConfiguration: Equatable, Sendable {
    /// The app's public application ID from Relay Track, a UUID in lowercase.
    public let applicationID: String
    let apiBaseURL: String
    /// The origin of the app's referral links, such as `https://<application-id>.go.therelaytrack.com`.
    /// Universal Links and referral recovery by paste need it.
    public let iosLinkOrigin: String?
    /// The base URLs of the app's own referral links, at most 20.
    /// The SDK accepts `<base URL>?relay_click_id=<click ID>` for an exact entry.
    public let allowedLinkURLs: [String]
    /// The app version that is reported with the installation.
    public let appVersion: String?
    /// The time limit for one request in seconds, from 0.1 to 30.
    public let timeout: TimeInterval
    /// A hook for tests in debug builds. Release builds reject it.
    public let acceptanceApplicationID: String?
    /// A hook for tests in debug builds. Release builds reject it.
    public let acceptanceOrigin: String?

    /// Creates a configuration without links or with your own link origin.
    /// For links that Relay Track hosts, use ``hosted(applicationID:allowedLinkURLs:appVersion:timeout:)``.
    ///
    /// - Parameters:
    ///   - applicationID: The app's public application ID from Relay Track.
    ///   - iosLinkOrigin: The HTTPS origin of the referral links. It starts with the application ID.
    ///   - allowedLinkURLs: The base URLs of the app's own referral links.
    ///   - appVersion: Up to 40 letters, digits and the characters `.`, `+`, `_` and `-`.
    ///   - timeout: The time limit for one request in seconds, from 0.1 to 30.
    ///   - allowInsecureLocalhost: Has no effect here. The SDK always uses HTTPS.
    ///   - acceptanceApplicationID: A hook for tests in debug builds.
    ///   - acceptanceOrigin: A hook for tests in debug builds.
    /// - Throws: ``RelayError/invalidConfiguration`` if a value is not valid.
    public init(applicationID: String, iosLinkOrigin: String? = nil,
                allowedLinkURLs: [String] = [], appVersion: String? = nil,
                timeout: TimeInterval = 10, allowInsecureLocalhost: Bool = false,
                acceptanceApplicationID: String? = nil, acceptanceOrigin: String? = nil) throws {
        try self.init(applicationID: applicationID, apiBaseURL: "https://api.therelaytrack.com",
            iosLinkOrigin: iosLinkOrigin, allowedLinkURLs: allowedLinkURLs, appVersion: appVersion,
            timeout: timeout, allowInsecureLocalhost: allowInsecureLocalhost,
            acceptanceApplicationID: acceptanceApplicationID, acceptanceOrigin: acceptanceOrigin)
    }

    // Internal test/acceptance construction; absent from the public Swift interface.
    init(applicationID: String, apiBaseURL: String, iosLinkOrigin: String? = nil,
                allowedLinkURLs: [String] = [], appVersion: String? = nil,
                timeout: TimeInterval = 10, allowInsecureLocalhost: Bool = false,
                acceptanceApplicationID: String? = nil, acceptanceOrigin: String? = nil) throws {
        guard Parser.uuid(applicationID), let url = URLComponents(string: apiBaseURL),
              let host = url.host, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil, ["", "/"].contains(url.path),
              apiBaseURL == url.string, !apiBaseURL.contains("\\"),
              !apiBaseURL.contains(where: { $0.isWhitespace }),
              (url.scheme == "https" || (allowInsecureLocalhost && url.scheme == "http" &&
                ["localhost", "127.0.0.1", "[::1]"].contains(host))),
              timeout.isFinite, (0.1...30).contains(timeout), allowedLinkURLs.count <= 20,
              allowedLinkURLs.allSatisfy(Parser.validLinkBase),
              appVersion == nil || Parser.matches(appVersion!, "^[A-Za-z0-9.+_-]{1,40}$")
        else { throw RelayError.invalidConfiguration }
        let id = applicationID.lowercased()
        let acceptance = acceptanceApplicationID != nil || acceptanceOrigin != nil
        if acceptance {
            #if DEBUG
            guard acceptanceApplicationID == id, let acceptanceOrigin,
                  iosLinkOrigin == acceptanceOrigin else { throw RelayError.invalidConfiguration }
            #else
            throw RelayError.invalidConfiguration
            #endif
        }
        if let origin = iosLinkOrigin {
            guard origin.utf8.count <= 245,
                  (acceptance || origin.hasPrefix("https://" + id + ".")),
                  let value = URLComponents(string: origin), let name = value.host,
                  origin == "https://" + name,
                  Parser.matches(name, "^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,63}$")
            else { throw RelayError.invalidConfiguration }
        }
        self.applicationID = id
        self.apiBaseURL = apiBaseURL.hasSuffix("/") ? String(apiBaseURL.dropLast()) : apiBaseURL
        self.iosLinkOrigin = iosLinkOrigin
        self.allowedLinkURLs = allowedLinkURLs
        self.appVersion = appVersion
        self.timeout = timeout
        self.acceptanceApplicationID = acceptanceApplicationID
        self.acceptanceOrigin = acceptanceOrigin
    }
}

/// The referral that an installation is attributed to.
public struct RelayAttribution: Codable, Equatable, Sendable {
    /// The ID of the attribution, a UUID.
    public let id: String
    /// How Relay Track recognized the referral, such as `ios_universal_link`.
    public let method: String
    /// When Relay Track attributed the installation, as an ISO 8601 date and time.
    public let attributedAt: String
}

/// Whether an installation came from a referral.
public enum RelayStatus: String, Codable, Sendable {
    /// Relay Track has the installation and found no referral. This is normal without a referral link.
    case unattributed
    /// Relay Track attributed the installation to a referral.
    case attributed
    /// The installation or its referral evidence is not delivered yet.
    case pending
}
/// The referral status of an installation.
public struct RelayAttributionState: Equatable, Sendable {
    /// Whether the installation came from a referral.
    public let status: RelayStatus
    /// The referral, or nil unless ``status`` is ``RelayStatus/attributed``.
    public let attribution: RelayAttribution?
}
/// What the SDK has delivered to Relay Track and what is still waiting.
public struct RelayDeliveryStatus: Equatable, Sendable {
    /// Whether Relay Track has received the installation.
    public let installationReported: Bool
    /// How many pieces of referral evidence are waiting for delivery, from 0 to 8.
    public let pendingEvidence: Int
    /// Whether the installation report failed for a reason that a retry cannot solve,
    /// such as a wrong application ID.
    public let blocked: Bool
    /// Whether a delivery has used all eight attempts. ``RelayTrack/retryPending()`` starts again.
    public let retryExhausted: Bool
    /// The state of referral recovery by paste: `paste_required`, `queued` or `consumed`.
    public let referralRecovery: String
}
/// How the user pasted a referral link.
public enum RelayPasteSource: String, Sendable {
    /// With the system paste button, after a new installation.
    case deferred
    /// With the paste action of a text field that the user then submitted.
    case manual
}
/// Progress of the SDK for debugging.
public enum RelayDiagnostic: String, Sendable {
    /// Initialization has finished.
    case initialized
    /// The SDK saved new referral evidence for delivery.
    case queued
    /// The SDK already knew the referral evidence and ignored it.
    case duplicate
    /// Eight pieces of evidence are waiting, so the SDK did not save a new one.
    case queueFull
    /// A delivery failed. ``RelayDeliveryStatus`` shows whether the SDK tries again.
    case deliveryPending
    /// Relay Track refused a piece of evidence. The SDK does not send it again.
    case backendRejected
    /// Relay Track processed a piece of evidence. This does not always lead to an attribution.
    case delivered
}

struct Signal: Codable, Equatable {
    let method: String
    var clickToken: String? = nil
    var linkCode: String? = nil
    var linkEventID: String? = nil
    var body: [String: String] {
        var result = ["method": method]
        result["click_token"] = clickToken
        result["link_code"] = linkCode
        result["link_event_id"] = linkEventID
        return result
    }
    var key: String { Parser.digest(method + ":" + (linkCode ?? clickToken ?? "")) }
    var priority: Int { method == "ios_manual_paste" ? 2 : method == "ios_clipboard" ? 1 : 0 }
    var isPaste: Bool { method == "ios_clipboard" || method == "ios_manual_paste" }
    var valid: Bool {
        if method == "ios_universal_link", let code = linkCode {
            return clickToken == nil && Parser.matches(code, "^[A-Za-z0-9_-]{1,128}$") &&
                linkEventID.map { Parser.uuid($0, v4: true) } == true
        }
        return ["direct_deep_link", "ios_universal_link", "ios_clipboard", "ios_manual_paste"].contains(method) &&
            linkCode == nil && linkEventID == nil && clickToken.map { Parser.uuid($0, v4: true) } == true
    }
}

struct Retry: Codable {
    var attempts = 0
    var nextAt: TimeInterval = 0
    var blocked = false
    var valid: Bool { (0...8).contains(attempts) && nextAt.isFinite }
    func due(_ now: TimeInterval) -> Bool { !blocked && attempts < 8 && nextAt <= now }
    mutating func begin(_ now: TimeInterval) {
        attempts += 1
        nextAt = now + min(60, pow(2, Double(attempts - 1)))
    }
}
struct Pending: Codable {
    let signal: Signal
    let receivedAt: TimeInterval
    var retry = Retry()
}
struct State: Codable {
    var version = 1
    var installID = UUID().uuidString.lowercased()
    var revenueCatDeviceKey: String? = nil
    var reported = false
    var report = Retry()
    var pending: [Pending] = []
    var handled: [String] = []
    var attribution: RelayAttribution? = nil
    var recovery = "paste_required"
    var valid: Bool {
        version == 1 && (revenueCatDeviceKey.map { Parser.uuid($0, v4: true) } ?? true) && Parser.uuid(installID, v4: true) && report.valid && pending.count <= 8 &&
        pending.allSatisfy { $0.signal.valid && $0.retry.valid && $0.receivedAt.isFinite } &&
        Set(pending.map { $0.signal.key }).count == pending.count && handled.count <= 32 &&
        handled.allSatisfy { Parser.matches($0, "^[0-9a-f]{64}$") } &&
        ["paste_required", "queued", "consumed"].contains(recovery) &&
        (attribution == nil || Parser.validAttribution(attribution!))
    }
}
