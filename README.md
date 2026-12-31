# Relay Track for Swift

Track app installations and affiliate referrals in native iOS apps. The SDK
supports Universal Links, optional referral recovery during onboarding and
optional subscription attribution with your existing RevenueCat client.

**Requirements** · iOS 15.1 or later and Swift 5.9 or later. The SDK has no
external package dependencies.

## Install with Swift Package Manager

In Xcode, choose **File → Add Package Dependencies** and enter this URL.

```text
https://github.com/relaytrack/relay-track-swift.git
```

Select **Exact Version** `1.1.4`, then add the **RelayTrack** product to your
app target. Swift Package Manager includes the privacy manifest.

For a `Package.swift` integration, add the dependency to your package and the
product to your app target.

```swift
.package(url: "https://github.com/relaytrack/relay-track-swift.git", exact: "1.1.4")
```

```swift
.product(name: "RelayTrack", package: "relay-track-swift")
```

## Start the SDK

Copy the public application UUID from **Developer setup** in Relay Track.
Follow the [quickstart](QUICKSTART.md) for the signed app configuration,
link handling and purchase setup. In your app’s async startup code, run the
following after any required consent.

```swift
import RelayTrack
let config = try RelayConfiguration.hosted(applicationID: "YOUR_PUBLIC_APPLICATION_UUID")
try await RelayTrack.shared.initialize(config)
let installation = try await RelayTrack.shared.installationID()
let attribution = try await RelayTrack.shared.cachedAttribution()
```

Initialize before other methods. `initialURL` is an optional original string.
An unavailable network leaves delivery pending; it does not replace identity.
`cachedAttribution()` does not request the server. Status is `unattributed`,
`attributed` or `pending`; metadata contains attribution ID/method/date only.
Errors are `RelayError` codes, never server bodies. Optional `onDiagnostic` receives
an enum only; the SDK emits no logs and exposes no raw referral diagnostics.

## Links, lifecycle and explicit paste

Register your Bundle ID, Apple Team ID and App Store ID with Relay Track. For hosted links,
Relay Track serves the association file. Add
`applinks:<lowercase-application-uuid>.go.therelaytrack.com` to the signed target.
For a configured custom origin, supply `iosLinkOrigin` explicitly and verify its association file. The SDK does not
provision DNS, TLS or Apple ownership. Exact configured origin only; no wildcard,
customer-selected affiliate or development tunnel override in Release builds.

SwiftUI: forward `.onOpenURL` to `handleIncomingLink(url.absoluteString)`. If a
cold URL arrives before initialization, retain it briefly and pass `initialURL`
to initialize. Forward scene phase to `setActive(phase == .active)`. UIKit: pass
`connectionOptions.userActivities` / `urlContexts` on scene connection, then
forward `scene(_:continue:)` and `scene(_:openURLContexts:)`. For an app without
scenes use equivalent UIApplicationDelegate methods. See
`Examples/Quickstart.swift` for a focused integration example.

Use `RelayReferralRecovery(configuration: config)` for a SwiftUI onboarding
control with a manual fallback. For your own user interface, use the lower-level
controls below.

```swift
// iOS 16+, after initialization; render with a usable size, e.g. 180 × 48.
RelayPasteButton(configuration: config, onReferral: { value in
    Task {
        try await RelayTrack.shared.resolveReferralFromPaste(value, source: .deferred)
    }
})
```

UIKit can embed `RelayReferralPasteView`, setting `origin`, `applicationID`,
`onReferral` and `onUnavailable`. Both use the native
`UIPasteControl` implementation. Callback strings contain only locally validated
referrals. Do not log them. No silent clipboard access exists.

For iOS 15 or later manual recovery, offer a TextField's **system Paste action**
and pass the explicitly submitted text to `resolveReferralFromPaste(_, source:
.manual)`. Arbitrary text is rejected locally and never sent. `.deferred` maps to
`ios_clipboard`; `.manual` maps to `ios_manual_paste`. Universal Links map to
`ios_universal_link`; exact optional `allowedLinkURLs` enable referral links on your own addresses.
First finalized backend decision wins; local priority never changes history.

## Persistence and limits

Crypto UUID before network; application/API-scoped atomic Application Support
file excluded from backup. It persists across relaunch; deleting app data/reinstall
normally starts a new identity. No Keychain, IDFA, IDFV, fingerprinting, ATT or
clipboard scanning. File protection is until first user authentication. Corrupt or
unwritable storage fails closed rather than inventing another identity.

Eight pending entries, 32 recent duplicate hashes, 30-day local evidence retention,
eight automatic attempts per delivery with 1–60-second backoff. Evidence and retry
attempts persist before HTTP. Foreground retry only; explicitly retry on reconnect.
The server may expire evidence sooner. HTTP has a bounded timeout, 16 KiB response
limit, no cookies/cache and no followed redirects. The service endpoint uses HTTPS. No admin credentials.

**Use one engine per installation.** Native storage does not migrate React Native
AsyncStorage identity. Do not initialize both engines in the same app. Configure and verify the signed app's OS link associations before distribution.

## Quickstart, verification and release support

Follow initialization above with your **public** application UUID. The SDK connects
to `https://api.therelaytrack.com` automatically.
Configure OS link ownership and lifecycle forwarding, then inspect delivery status:
installationReported should become true and pending evidence should drain when
connected. An organic installation can remain unattributed; test a fresh eligible
referral before expecting attribution. Configuration examples are placeholders.

See [privacy](PRIVACY.md), [troubleshooting](TROUBLESHOOTING.md),
[version/support policy](SUPPORT.md), [release notes](CHANGELOG.md),
[API reference](API.md) and [dependency notices](THIRD_PARTY_NOTICES.md).

## Proprietary SDK license

This SDK is proprietary/source-available under the
[Relay Track SDK License Agreement](LICENSE), copyright NELCO INDUSTRIES LLC.
It is not open source. The agreement permits authorized integration, internal
copies/builds/backups, inspection/debugging/security review and distribution of
applications embedding the SDK. Standalone resale/redistribution and use to build
competing attribution, commission, referral or payout platforms are restricted.
Third-party components retain their own licenses; preserve their notices.

SDK implementation is inspectable; access modifiers do not conceal it. The SDK
collects/delivers installation and referral evidence. Authoritative attribution,
fraud controls, commissions, payout eligibility/execution, billing and financial
state remain server-side. Do not embed provider/admin credentials or private keys.

Service use remains subject to the [Terms](https://therelaytrack.com/terms) and
[Privacy Policy](https://therelaytrack.com/privacy); installing the SDK grants no
hosted-service subscription. The agreement is effective November 16, 2026. Read the canonical
[agreement](https://therelaytrack.com/sdk-license) and
[developer guide](https://therelaytrack.com/developers). Contact
support@therelaytrack.com for integration support or private security reports.

## Subscription attribution

For apps without a backend, use `RelayRevenueCatPreparation` with the host’s
RevenueCat client before checkout. For server-verified identity, bind the
installation on your server. See the [quickstart](QUICKSTART.md) and
[consumer example](Examples/Quickstart.swift). The SDK never initiates a purchase.
