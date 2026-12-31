import Foundation
import CryptoKit

enum Parser {
    static func matches(_ value: String, _ pattern: String) -> Bool {
        guard let range = value.range(of: pattern, options: .regularExpression) else { return false }
        return range == value.startIndex..<value.endIndex
    }
    static func uuid(_ value: String, v4: Bool = false) -> Bool {
        matches(value, v4
            ? "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-4[0-9a-fA-F]{3}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$"
            : "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$")
    }
    static func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    static func validLinkBase(_ raw: String) -> Bool {
        guard raw.utf8.count <= 2048, !raw.contains(where: { $0.isWhitespace }),
              !raw.contains("\\"), let c = URLComponents(string: raw), let scheme = c.scheme,
              !["http", "javascript", "data", "file", "ftp"].contains(scheme),
              c.host != nil, c.user == nil, c.password == nil, c.port == nil,
              c.query == nil, c.fragment == nil, c.string == raw,
              !c.path.split(separator: "/").contains(".."), !c.path.split(separator: "/").contains(".")
        else { return false }
        return raw == scheme + "://" + c.host! + c.percentEncodedPath
    }
    static func paste(_ raw: String, _ config: RelayConfiguration, _ source: RelayPasteSource) -> Signal? {
        guard let origin = config.iosLinkOrigin,
              let url = ReferralParser.tokenURL(raw, origin: origin, applicationID: config.applicationID,
                acceptanceApplicationID: config.acceptanceApplicationID, acceptanceOrigin: config.acceptanceOrigin)
        else { return nil }
        return Signal(method: source == .deferred ? "ios_clipboard" : "ios_manual_paste",
                      clickToken: String(url.suffix(36)))
    }
    static func link(_ raw: String, _ config: RelayConfiguration) -> Signal? {
        if let origin = config.iosLinkOrigin, raw.utf8.count <= 512 {
            if let token = ReferralParser.tokenURL(raw, origin: origin, applicationID: config.applicationID,
                acceptanceApplicationID: config.acceptanceApplicationID, acceptanceOrigin: config.acceptanceOrigin) {
                return Signal(method: "ios_universal_link", clickToken: String(token.suffix(36)))
            }
            let prefix = origin + "/r/"
            if raw.hasPrefix(prefix), raw.hasSuffix("?platform=ios") {
                let code = String(raw.dropFirst(prefix.count).dropLast("?platform=ios".count))
                if matches(code, "^[A-Za-z0-9_-]{1,128}$") {
                    return Signal(method: "ios_universal_link", linkCode: code,
                                  linkEventID: UUID().uuidString.lowercased())
                }
            }
        }
        guard raw.utf8.count <= 2048, !raw.contains(where: { $0.isWhitespace }), !raw.contains("\\"),
              let question = raw.firstIndex(of: "?"), config.allowedLinkURLs.contains(String(raw[..<question])),
              let c = URLComponents(string: raw), c.user == nil, c.password == nil, c.port == nil,
              c.fragment == nil, c.queryItems?.count == 1, let item = c.queryItems?.first,
              item.name == "relay_click_id", let token = item.value, uuid(token, v4: true)
        else { return nil }
        return Signal(method: "direct_deep_link", clickToken: token.lowercased())
    }
    static func date(_ value: String) -> Bool {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if format.date(from: value) != nil { return true }
        format.formatOptions = [.withInternetDateTime]
        return format.date(from: value) != nil
    }
    static func validAttribution(_ value: RelayAttribution) -> Bool {
        uuid(value.id) && matches(value.method, "^[a-z_]{1,40}$") && date(value.attributedAt)
    }
    static func attribution(_ raw: Any?) throws -> RelayAttribution? {
        if raw is NSNull { return nil }
        guard let value = raw as? [String: Any], let id = value["id"] as? String,
              let method = value["method"] as? String, let at = value["attributed_at"] as? String
        else { throw RelayError.invalidResponse }
        let result = RelayAttribution(id: id, method: method, attributedAt: at)
        guard validAttribution(result) else { throw RelayError.invalidResponse }
        return result
    }
}
