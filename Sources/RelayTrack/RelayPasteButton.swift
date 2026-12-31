#if canImport(SwiftUI) && canImport(UIKit)
import SwiftUI

/// iOS 16+ user-operated paste. For iOS 15, use a host TextField's explicit Paste action.
@available(iOS 16.0, *)
public struct RelayPasteButton: UIViewRepresentable {
    /// The configuration that the SDK was initialized with.
    public let configuration: RelayConfiguration
    /// Receives a valid referral link. Pass it to
    /// ``RelayTrack/resolveReferralFromPaste(_:source:)`` and do not log it.
    public let onReferral: (String) -> Void
    /// Receives a code for the reason that the paste was not used, such as `invalid_referral`.
    public let onUnavailable: (String) -> Void
    /// Creates the button. Show it after the SDK is initialized, about 180 by 48 points in size.
    public init(configuration: RelayConfiguration, onReferral: @escaping (String) -> Void,
                onUnavailable: @escaping (String) -> Void = { _ in }) {
        self.configuration = configuration; self.onReferral = onReferral; self.onUnavailable = onUnavailable
    }
    /// Creates the UIKit view. SwiftUI calls this.
    public func makeUIView(context: Context) -> RelayReferralPasteView {
        let view = RelayReferralPasteView(frame: .zero)
        updateUIView(view, context: context)
        return view
    }
    /// Updates the UIKit view. SwiftUI calls this.
    public func updateUIView(_ view: RelayReferralPasteView, context: Context) {
        view.origin = configuration.iosLinkOrigin ?? ""
        view.applicationID = configuration.applicationID
        view.acceptanceApplicationID = configuration.acceptanceApplicationID
        view.acceptanceOrigin = configuration.acceptanceOrigin
        view.onReferral = onReferral; view.onUnavailable = onUnavailable
    }
}
#endif
