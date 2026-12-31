#if canImport(SwiftUI) && canImport(UIKit)
import SwiftUI

/// Lets a new user paste a referral link. It shows nothing when a referral can no longer help.
/// Place in onboarding after initialization. The host controls presentation, copy and dismissal.
@MainActor
public struct RelayReferralRecovery: View {
    private let configuration: RelayConfiguration
    private let prompt: LocalizedStringKey
    private let submit: LocalizedStringKey
    private let onResult: (Bool) -> Void
    @SwiftUI.State private var offered = false
    @SwiftUI.State private var sending = false
    @SwiftUI.State private var text = ""

    /// Creates the view.
    ///
    /// - Parameters:
    ///   - configuration: The configuration that the SDK was initialized with.
    ///   - prompt: The label of the text field, and what VoiceOver reads for the paste button.
    ///   - submit: The label of the button below the text field on iOS 15.
    ///   - onResult: Receives whether the SDK accepted the pasted text as a referral of this app.
    public init(configuration: RelayConfiguration,
                prompt: LocalizedStringKey = "Paste your referral link",
                submit: LocalizedStringKey = "Apply referral",
                onResult: @escaping (Bool) -> Void = { _ in }) {
        self.configuration = configuration
        self.prompt = prompt
        self.submit = submit
        self.onResult = onResult
    }

    /// The paste button on iOS 16 and later, or a text field before that.
    public var body: some View {
        VStack {
            if offered { control }
        }
        .disabled(sending)
        .onDisappear { text = "" }
        .task(id: configuration.iosLinkOrigin) {
            guard configuration.iosLinkOrigin != nil else { offered = false; return }
            offered = (try? await RelayTrack.shared.shouldOfferReferralRecovery()) == true
        }
    }

    @ViewBuilder private var control: some View {
        if #available(iOS 16.0, *) {
            RelayPasteButton(configuration: configuration, onReferral: { accept($0, source: .deferred) },
                             onUnavailable: { _ in onResult(false) })
                .frame(width: 180, height: 48)
                .accessibilityLabel(Text(prompt))
        } else {
            TextField(prompt, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button(submit) { accept(text, source: .manual) }
                .disabled(text.isEmpty)
        }
    }

    private func accept(_ raw: String, source: RelayPasteSource) {
        guard !sending else { return }
        text = ""
        sending = true
        Task {
            let accepted = (try? await RelayTrack.shared.resolveReferralFromPaste(raw, source: source)) == true
            sending = false
            if accepted { offered = false }
            onResult(accepted)
        }
    }
}
#endif
