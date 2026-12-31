import XCTest
@testable import RelayTrack
final class ReferralParserTests: XCTestCase {
  let origin = "https://00000000-0000-4000-8000-00000000000a.links.example.test"
  let token = "abcdef01-2345-4111-abcd-0123456789ab"
  var valid: String { origin + "/referral#relay_click_id=" + token }
  func testExactToken() { XCTAssertEqual(ReferralParser.tokenURL(valid, origin: origin), valid) }
  func testNormalizesToken() {
    let uppercase = token.uppercased()
    XCTAssertNotEqual(uppercase, token)
    let raw = origin + "/referral#relay_click_id=" + uppercase
    XCTAssertEqual(ReferralParser.tokenURL(raw, origin: origin), valid)
  }
  func testRejectsOtherApp() { XCTAssertNil(ReferralParser.tokenURL(valid, origin: "https://00000000-0000-4000-8000-00000000000b.links.example.test")) }
  func testRejectsHostileText() {
    for raw in ["hello", "", valid + "&x=1", valid + "\n", " " + valid, valid + "#fragment", valid.replacingOccurrences(of: "https:", with: "http:"), valid.replacingOccurrences(of: "/referral", with: "/other/../referral"), valid.replacingOccurrences(of: "#", with: "?")] { XCTAssertNil(ReferralParser.tokenURL(raw, origin: origin)) }
  }
  func testRejectsOversized() { XCTAssertNil(ReferralParser.tokenURL(valid + String(repeating: "x", count: 10000), origin: origin)) }
  func testRejectsNonV4() { XCTAssertNil(ReferralParser.tokenURL(valid.replacingOccurrences(of: "-4111-", with: "-1111-"), origin: origin)) }
  func testRejectsUnsafeOrigin() {
    for host in ["http://localhost", "https://user@host.test", origin + ":443", origin + "/", "https://example.test"] { XCTAssertNil(ReferralParser.tokenURL(valid, origin: host)) }
  }
  func testDuplicateParsingIsStable() { XCTAssertEqual(ReferralParser.tokenURL(valid, origin: origin), ReferralParser.tokenURL(valid, origin: origin)) }
}

extension ReferralParserTests {
  func testAcceptanceOverrideIsExactAndDevelopmentOnly() {
    let id = "00000000-0000-4000-8000-00000000000a"
    let allowed = "https://controlled-test.example.test"
    let raw = allowed + "/referral#relay_click_id=" + token
    let result = ReferralParser.tokenURL(raw, origin: allowed,
      applicationID: id, acceptanceApplicationID: id, acceptanceOrigin: allowed)
    #if DEBUG
    XCTAssertEqual(result, raw)
    #else
    XCTAssertNil(result)
    #endif
    XCTAssertNil(ReferralParser.tokenURL(raw, origin: allowed))
    XCTAssertNil(ReferralParser.tokenURL(raw, origin: allowed,
      applicationID: UUID().uuidString, acceptanceApplicationID: id, acceptanceOrigin: allowed))
    for changed in [allowed + "/", allowed + "?x=1", "http://controlled-test.example.test", "https://sub.controlled-test.example.test", "https://changed.example.test"] {
      XCTAssertNil(ReferralParser.tokenURL(raw, origin: changed,
        applicationID: id, acceptanceApplicationID: id, acceptanceOrigin: allowed))
    }
  }
}
