import RelayTrack

// After consent, start once with the workspace's public application ID.
func initializeRelay(applicationID: String, coldURL: String?) async throws -> RelayConfiguration {
    let config = try RelayConfiguration.hosted(applicationID: applicationID)
    try await RelayTrack.shared.initialize(config, initialURL: coldURL)
    return config
}

func receiveLink(_ original: String) async throws {
    try await RelayTrack.shared.handleIncomingLink(original)
}

func foregroundChanged(_ active: Bool) async throws {
    try await RelayTrack.shared.setActive(active)
}

#if canImport(SwiftUI) && canImport(UIKit)
import SwiftUI

// Place this in onboarding after initialization. The app owns navigation and translations.
@MainActor
struct ReferralStep: View {
    let configuration: RelayConfiguration

    var body: some View {
        RelayReferralRecovery(configuration: configuration,
                              prompt: "Paste your referral link", submit: "Apply referral")
    }
}
#endif

#if canImport(RevenueCat)
import RevenueCat

// Keep a single instance for the configured RevenueCat session.
@MainActor
final class Checkout {
    private let referral = RelayRevenueCatPreparation(
        appUserID: { Purchases.shared.appUserID },
        setAttributes: { Purchases.shared.attribution.setAttributes($0) }
    )

    func begin(purchase: () async throws -> Void) async throws {
        // Finish login and any referral recovery first. Keep the same customer through checkout.
        _ = await referral.prepare()
        try Task.checkCancellation()
        try await purchase()
    }
}
#endif
