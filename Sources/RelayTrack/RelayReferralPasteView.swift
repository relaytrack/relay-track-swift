#if canImport(UIKit)
import UIKit

/// The system paste button for UIKit. It is empty before iOS 16.
/// No general pasteboard reads, polling, retained clipboard or clipboard mutation.
public final class RelayReferralPasteView: UIView {
  /// Receives a valid referral link. Do not log it.
  public var onReferral: ((String) -> Void)?
  /// Receives a code for the reason that the paste was not used, such as `invalid_referral`.
  public var onUnavailable: ((String) -> Void)?
  /// The HTTPS origin of the app's referral links. Other links are refused.
  public var origin = ""
  /// The app's public application ID.
  public var applicationID: String?
  /// A hook for tests in debug builds. Release builds reject it.
  public var acceptanceApplicationID: String?
  /// A hook for tests in debug builds. Release builds reject it.
  public var acceptanceOrigin: String?
  private var generation = UUID()
  private var progress: Progress?

  /// Creates the view. Set ``origin`` and ``onReferral`` before the user can paste.
  public override init(frame: CGRect) {
    super.init(frame: frame)
    if #available(iOS 16.0, *) {
      pasteConfiguration = UIPasteConfiguration(forAccepting: NSString.self)
      let configuration = UIPasteControl.Configuration()
      configuration.displayMode = .iconAndLabel
      configuration.baseForegroundColor = .white
      configuration.baseBackgroundColor = .systemBlue
      let button = UIPasteControl(configuration: configuration)
      button.target = self
      button.accessibilityLabel = "Paste Referral"
      button.translatesAutoresizingMaskIntoConstraints = false
      addSubview(button)
      NSLayoutConstraint.activate([
        button.leadingAnchor.constraint(equalTo: leadingAnchor),
        button.trailingAnchor.constraint(equalTo: trailingAnchor),
        button.topAnchor.constraint(equalTo: topAnchor),
        button.bottomAnchor.constraint(equalTo: bottomAnchor)
      ])
    }
  }
  /// Checks what the user pasted. The system calls this.
  public override func paste(itemProviders: [NSItemProvider]) {
    progress?.cancel()
    generation = UUID()
    let attempt = generation
    let allowedOrigin = origin
    let expectedID = applicationID
    let overrideID = acceptanceApplicationID
    let overrideOrigin = acceptanceOrigin
    guard itemProviders.count == 1, let provider = itemProviders.first
    else { onUnavailable?("item_count"); return }
    guard provider.canLoadObject(ofClass: NSString.self)
    else { onUnavailable?("text_type"); return }
    progress = provider.loadObject(ofClass: NSString.self) { [weak self] value, error in
      // Discard arbitrary content here; only an exact allowed token URL reaches the app.
      let text = value as? String
      let referral = text.flatMap {
        ReferralParser.tokenURL($0, origin: allowedOrigin, applicationID: expectedID, acceptanceApplicationID: overrideID, acceptanceOrigin: overrideOrigin)
      }
      let stage = error != nil ? "load_failed" : text == nil ? "loaded_type" : "invalid_referral"
      DispatchQueue.main.async { [weak self] in
        guard let self, self.generation == attempt, self.origin == allowedOrigin else { return }
        self.generation = UUID()
        self.progress = nil
        if let referral { self.onReferral?(referral) }
        else { self.onUnavailable?(stage) }
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
      guard let self, self.generation == attempt else { return }
      self.generation = UUID()
      self.progress?.cancel()
      self.progress = nil
      self.onUnavailable?("load_timeout")
    }
  }
  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("Use init(frame:)") }
  deinit { progress?.cancel() }
}

#endif
