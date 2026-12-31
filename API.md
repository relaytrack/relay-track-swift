# Swift 1.1.4 public API reference

RelayTrack is a shared actor. initialize, installationID, deliveryStatus, retryPending,
setActive, attribution, cachedAttribution, handleIncomingLink and
resolveReferralFromPaste are async/throwing operations. Await them; retain early
cold links until initialize. Boolean link/paste results indicate local acceptance,
not a finalized attribution. RelayStatus has unattributed/attributed/pending; metadata
is optional except when attributed. Errors are safe RelayError enum values.

The main public declarations follow. See the source for default arguments.
Codable/Equatable/Sendable conformances and SwiftUI UIViewRepresentable requirements
are intentional. ReferralParser is a low-level validated parser needed by native
bridges; prefer RelayTrack in application code. UIKit callbacks carry validated
referral strings: never log them. Acceptance fields are compatibility/test hooks;
Release rejects overrides. They are not a supported production domain bypass.

## Models.swift
```swift
public enum RelayError: String, Error, Sendable {
public struct RelayConfiguration: Equatable, Sendable {
public let applicationID: String
public let iosLinkOrigin: String?
public let allowedLinkURLs: [String]
public let appVersion: String?
public let timeout: TimeInterval
public let acceptanceApplicationID: String?
public let acceptanceOrigin: String?
public init(applicationID: String, iosLinkOrigin: String? = nil,
public struct RelayAttribution: Codable, Equatable, Sendable {
public let id: String
public let method: String
public let attributedAt: String
public enum RelayStatus: String, Codable, Sendable { case unattributed, attributed, pending }
public struct RelayAttributionState: Equatable, Sendable {
public let status: RelayStatus
public let attribution: RelayAttribution?
public struct RelayDeliveryStatus: Equatable, Sendable {
public let installationReported: Bool
public let pendingEvidence: Int
public let blocked: Bool
public let retryExhausted: Bool
public let referralRecovery: String
public enum RelayPasteSource: String, Sendable { case deferred, manual }
public enum RelayDiagnostic: String, Sendable {
```

## ReferralParser.swift
```swift
public enum ReferralParser {
public static func tokenURL(_ raw: String, origin: String,
```

## RelayPasteButton.swift
```swift
public struct RelayPasteButton: UIViewRepresentable {
public let configuration: RelayConfiguration
public let onReferral: (String) -> Void
public let onUnavailable: (String) -> Void
public init(configuration: RelayConfiguration, onReferral: @escaping (String) -> Void,
public func makeUIView(context: Context) -> RelayReferralPasteView {
public func updateUIView(_ view: RelayReferralPasteView, context: Context) {
```

## RelayReferralPasteView.swift
```swift
public final class RelayReferralPasteView: UIView {
public var onReferral: ((String) -> Void)?
public var onUnavailable: ((String) -> Void)?
public var origin = ""
public var applicationID: String?
public var acceptanceApplicationID: String?
public var acceptanceOrigin: String?
public override init(frame: CGRect) {
public override func paste(itemProviders: [NSItemProvider]) {
```

## RelayTrack.swift
```swift
public actor RelayTrack {
public static let shared = RelayTrack()
public static let version = "1.1.4"
public func initialize(_ config: RelayConfiguration, initialURL: String? = nil,
public func revenueCatReference(appUserID: String) async throws -> String?
public func shouldOfferReferralRecovery() async throws -> Bool
public func installationID() async throws -> String {
public func deliveryStatus() async throws -> RelayDeliveryStatus {
@discardableResult public func handleIncomingLink(_ raw: String) async throws -> Bool {
@discardableResult public func resolveReferralFromPaste(_ raw: String,
public func retryPending() async throws {
public func setActive(_ value: Bool) async throws {
public func attribution() async throws -> RelayAttributionState {
public func cachedAttribution() async throws -> RelayAttributionState {
```

## Hosted links and recovery

- `try RelayConfiguration.hosted(applicationID:allowedLinkURLs:appVersion:timeout:)`
  derives the exact Relay-hosted HTTPS origin from the public application ID.
  All arguments after the ID are optional. The original initializer still supports
  installation-only setup and an explicit origin.
- `try await RelayTrack.shared.shouldOfferReferralRecovery()` checks local state.
  It requires an iOS origin, no existing attribution or pending evidence, no
  blocked installation report, and a recovery state of `paste_required`.
  It cannot determine server eligibility.
- `RelayReferralRecovery(configuration:prompt:submit:onResult:)` is a SwiftUI
  view for iOS 15.1+. The optional labels are `LocalizedStringKey` values from
  the host app. On iOS 16+ the system localizes the paste button. On earlier
  versions the view uses explicit text input and submission. The optional
  callback receives local acceptance as a Bool. The host decides whether to
  offer another attempt or continue.

## RevenueCat preparation

Create one `@MainActor RelayRevenueCatPreparation(appUserID:setAttributes:)`
per configured session. Pass synchronous closures reading the active ID and
setting a `[String: String]` dictionary on that customer. See the
[quickstart](QUICKSTART.md) for an integration with the host's Purchases SDK.

`await prepare()` returns a safe `RelayRevenueCatPreparation.Outcome`.
Concurrent calls for one ID share an attempt. A network failure can trigger
two retries inside the same three-second budget. Keep identity changes
serialized with the purchase. The SDK cannot lock the host's authentication.

| Outcome | Meaning |
| --- | --- |
| `attached` | The attribute was set locally for this customer during this session. Webhook processing is separate. |
| `noReference` | No eligible local attribution, device credential or server reference. A later recovery may change this. |
| `customerChanged` | The active customer changed before the write. |
| `referralAlreadyAssigned` | The service has already assigned the referral to a different customer. |
| `busy` | Another customer's preparation is running. |
| `timedOut` | Checkout can proceed. A late lookup cannot start an attribute write. |
| `cancelled` | The caller cancelled its wait. |
| `failed` | Invalid customer, SDK failure or exhausted transient retries. |

The low-level `revenueCatReference(appUserID:)` returns an opaque reference or
nil. Only a 409 response from this endpoint with the exact error code
`referral_reference_already_assigned` throws `RelayError.referralAlreadyAssigned`.
Other 409 responses remain `backendRejected`. Never log customer IDs or references.
