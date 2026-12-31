# Quickstart — Swift 1.1.4

## 1. Install and configure

In Xcode, choose **File → Add Package Dependencies** and paste
`https://github.com/relaytrack/relay-track-swift.git`. Select **Exact Version**
`1.1.4` and link **RelayTrack** to your iOS 15.1+ target. For a package manifest,
see the [Swift Package Manager instructions](README.md#install-with-swift-package-manager).

Copy your public application UUID from Developer setup. Save your Bundle ID, Apple
Team ID and numeric App Store ID in Relay Track. For Relay-hosted links add
`applinks:<lowercase-application-uuid>.go.therelaytrack.com` to the signed target’s
Associated Domains. Relay Track serves the association file.

Before the first installation report, configure the store’s RevenueCat App ID,
webhook and purchase attribution method. Keep webhook and host secrets on the server.

## 2. Start once

After any required consent, initialize in your existing startup task. Keep the
configuration for onboarding. Use the original incoming URL if one is available.

```swift
import RelayTrack

let config = try RelayConfiguration.hosted(applicationID: "YOUR_PUBLIC_APPLICATION_UUID")
try await RelayTrack.shared.initialize(config)
```

Pass `initialURL: coldURL?.absoluteString` to initialize for a cold launch. Buffer
any URL arriving during startup and forward it once initialization finishes.
Forward subsequent SwiftUI `.onOpenURL` or UIKit scene callbacks to
`try await RelayTrack.shared.handleIncomingLink(url.absoluteString)`. Forward active
and inactive transitions to `try await RelayTrack.shared.setActive(isActive)`.

For an installation-only app use `try RelayConfiguration(applicationID: id)`.
The explicit `iosLinkOrigin` initializer remains available for configured custom
domains. All paths preserve the same installation identity for the application.

## 3. Offer fresh-install recovery

Add this optional SwiftUI view to onboarding after startup, before the paywall.
Keep the normal continue action available whether the user pastes or skips.

```swift
RelayReferralRecovery(configuration: config) { accepted in
    // Accepted means the SDK recognized the evidence locally.
}
```

The view checks local eligibility. It uses the system paste control on iOS 16+
and a text field with explicit submission on iOS 15.1. Supply localized
`prompt` and `submit` labels in your app. UIKit apps can use the lower-level
[controls and callbacks](README.md#links-lifecycle-and-explicit-paste).

## 4. Connect purchases

For **From my app with RevenueCat**, configure your own RevenueCat SDK first.
Create one helper on the main actor for the session. No RevenueCat dependency is
added to Relay Track.

```swift
import RelayTrack
import RevenueCat

@MainActor
final class Checkout {
    private let referral = RelayRevenueCatPreparation(
        appUserID: { Purchases.shared.appUserID },
        setAttributes: { Purchases.shared.attribution.setAttributes($0) }
    )

    func begin(purchase: () async throws -> Void) async throws {
        // Finish login and any referral recovery first.
        _ = await referral.prepare()
        try Task.checkCancellation()
        try await purchase()
    }
}
```

Keep login and logout serialized with preparation and purchase. Recreate the helper
when replacing the RevenueCat session. The SDK checks the active customer again
before writing. Preparation waits up to three seconds and retries transient lookup
failures within that budget. A timeout cannot undo an assignment already made by
the server. The first customer assigned to a referral remains its owner.

`attached` means the local attribute setter ran. A webhook carrying the reference
is still required for credit. See [outcomes](API.md#revenuecat-preparation) and
the [consumer example](Examples/Quickstart.swift).

For **Verified by my backend**, send `try await RelayTrack.shared.installationID()`
to your authenticated server after sign-in. Verify the installation claim and bind
the customer there using the [developer guide](https://therelaytrack.com/developers).
Use the server-selected customer in RevenueCat. Skip the mobile helper in this mode.

## 5. Verify

Check `deliveryStatus()` for a reported installation and `attribution()` for a
referred installation. An organic install can remain unattributed. Test a signed
installed-app link and a fresh install with explicit paste. To verify purchase
credit, use a new referred sandbox customer and confirm the initial purchase and
commission in Relay Track. A test webhook checks delivery only.
