import XCTest
@testable import RelayTrack
final class ContractTests: XCTestCase {
    func testAcceptanceOverrideIsExplicitExactAndDebugOnly() throws {
        let app = "123e4567-e89b-42d3-a456-426614174000"
        let origin = "https://controlled.example.test"
        XCTAssertThrowsError(try RelayConfiguration(applicationID: app, apiBaseURL: origin,
            iosLinkOrigin: origin))
        XCTAssertThrowsError(try RelayConfiguration(applicationID: app, apiBaseURL: origin,
            iosLinkOrigin: origin, acceptanceApplicationID: app))
        XCTAssertThrowsError(try RelayConfiguration(applicationID: app, apiBaseURL: origin,
            iosLinkOrigin: origin, acceptanceApplicationID: app, acceptanceOrigin: "https://other.example.test"))
        #if DEBUG
        let config = try RelayConfiguration(applicationID: app, apiBaseURL: origin,
            iosLinkOrigin: origin, acceptanceApplicationID: app, acceptanceOrigin: origin)
        let token = "123e4567-e89b-42d3-a456-426614174001"
        XCTAssertNotNil(Parser.paste(origin + "/referral#relay_click_id=" + token, config, .deferred))
        XCTAssertNil(Parser.paste("https://other.example.test/referral#relay_click_id=" + token, config, .deferred))
        #else
        XCTAssertThrowsError(try RelayConfiguration(applicationID: app, apiBaseURL: origin,
            iosLinkOrigin: origin, acceptanceApplicationID: app, acceptanceOrigin: origin))
        #endif
    }
    func testSharedDirectLinkContract() throws {
        let url = Bundle.module.url(forResource: "direct-links", withExtension: "json", subdirectory: "Fixtures")!
        let fixture = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let config = try RelayConfiguration(applicationID: "123e4567-e89b-42d3-a456-426614174000",
            apiBaseURL: "https://api.example.test", allowedLinkURLs: fixture["allowed"] as! [String])
        for item in fixture["cases"] as! [[String: Any]] {
            XCTAssertEqual(Parser.link(item["url"] as! String, config) != nil, item["accepted"] as! Bool, item["name"] as! String)
        }
    }
}
