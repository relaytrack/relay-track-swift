import Foundation

/// Strict local check of a pasted referral link. Unrelated text never leaves the device.
/// Apps normally use ``RelayTrack/resolveReferralFromPaste(_:source:)`` instead.
public enum ReferralParser {
  /// Returns the referral link if the text is exactly one for this origin, otherwise nil.
  ///
  /// - Parameters:
  ///   - raw: The pasted text.
  ///   - origin: The HTTPS origin of the app's referral links.
  ///   - applicationID: The app's public application ID. Only the test hooks use it.
  ///   - acceptanceApplicationID: A hook for tests in debug builds.
  ///   - acceptanceOrigin: A hook for tests in debug builds.
  public static func tokenURL(_ raw: String, origin: String,
    applicationID: String? = nil, acceptanceApplicationID: String? = nil,
    acceptanceOrigin: String? = nil) -> String? {
    guard raw.utf8.count <= 512, origin.utf8.count <= 245,
      let url = URLComponents(string: origin), url.scheme == "https",
      let host = url.host, url.port == nil, url.user == nil, url.password == nil,
      origin == "https://" + host,
      host.range(of: "^[a-z0-9.-]+$", options: .regularExpression) != nil,
      host.split(separator: ".").count >= 2
    else { return nil }
    if acceptanceApplicationID != nil || acceptanceOrigin != nil {
      #if DEBUG
      guard let applicationID, UUID(uuidString: applicationID) != nil,
        applicationID == acceptanceApplicationID, origin == acceptanceOrigin
      else { return nil }
      #else
      return nil
      #endif
    } else {
      guard let appID = host.split(separator: ".").first,
        UUID(uuidString: String(appID)) != nil else { return nil }
    }
    let prefix = origin + "/referral#relay_click_id="
    guard raw.hasPrefix(prefix) else { return nil }
    let token = String(raw.dropFirst(prefix.count))
    guard token.utf8.count == 36,
      token.range(of: "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-4[0-9a-fA-F]{3}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$", options: .regularExpression) != nil
    else { return nil }
    return prefix + token.lowercased()
  }
}
