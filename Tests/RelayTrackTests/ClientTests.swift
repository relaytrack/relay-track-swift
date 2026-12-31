import XCTest
@testable import RelayTrack

private let appID = "00000000-0000-4000-8000-00000000000a"
private let origin = "https://00000000-0000-4000-8000-00000000000a.links.example.test"
private let token = "11111111-1111-4111-8111-111111111111"
private let at: [String: Any] = ["id": token, "method": "ios_clipboard", "attributed_at": "2026-10-13T00:00:00Z"]
private final class Memory: RelayStorage {
    var data: Data?
    var scopes: [String] = []
    var fail = false
    func load(scope: String) throws -> Data? { scopes.append(scope); return data }
    func save(scope: String, data: Data) throws {
        if fail { throw RelayError.storage }; scopes.append(scope); self.data = data
    }
}
private actor Fake: RelayTransport {
    var offline = false
    var mobile = false
    func enableMobile() { mobile = true }
    var requests: [URLRequest] = []
    var found: [String: Any]?
    var outcome = "resolved"
    var malformed = false
    var http = 200
    var referenceError: String?
    func rejectReference(_ code: String) { referenceError = code }
    func setOffline(_ value: Bool) { offline = value }
    func setOutcome(_ value: String) { outcome = value }
    func setMalformed() { malformed = true }
    func setHTTP(_ value: Int) { http = value }
    func count(_ suffix: String) -> Int { requests.filter { $0.url!.path.hasSuffix(suffix) }.count }
    func signals() throws -> [[String: String]] {
        try requests.filter { $0.url!.path.hasSuffix("/resolve") }.map {
            (try JSONSerialization.jsonObject(with: $0.httpBody!) as! [String: Any])["signal"] as! [String: String]
        }
    }
    func send(_ request: URLRequest) async throws -> HTTPResult {
        requests.append(request)
        if offline { throw RelayError.network }
        try await Task.sleep(nanoseconds: 100_000)
        var result: [String: Any]
        let path = request.url!.path
        if path.hasSuffix("/resolve") {
            if ["resolved", "already_resolved", "conflict"].contains(outcome) { found = at }
            result = ["outcome": outcome, "reason": "test", "attribution": found as Any? ?? NSNull()]
        } else if path.hasSuffix("/revenuecat-reference") {
            let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: String]
            XCTAssertEqual(body["customer_hash"], Parser.digest("anonymous"))
            if let referenceError {
                return HTTPResult(status: 409, data: try JSONSerialization.data(
                    withJSONObject: ["error": ["code": referenceError, "request_id": "test"]]))
            }
            result = ["reference": token]
        } else if path.hasSuffix("/installations") {
            let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
            result = ["install_id": body["install_id"]!, "platform": "ios", "first_seen_at": "2026-10-13T00:00:00Z"]
        } else if path.hasSuffix("/attribution") {
            result = ["install_id": path.split(separator: "/").dropLast().last!, "attribution": found as Any? ?? NSNull()]
        } else {
            result = ["mobile_attribution": mobile, "application_id": appID, "api_version": "v1", "supported_methods": ["direct_deep_link", "ios_universal_link"]]
        }
        return HTTPResult(status: http, data: malformed ? Data("invalid".utf8) : try JSONSerialization.data(withJSONObject: result))
    }
}
final class ClientTests: XCTestCase {
    private func config() throws -> RelayConfiguration {
        try RelayConfiguration(applicationID: appID, apiBaseURL: "https://api.example.test", iosLinkOrigin: origin)
    }
    func testDefaultEndpointPreservesExplicitProductionIdentity() async throws {
        let minimal = try RelayConfiguration(applicationID: appID)
        let explicit = try RelayConfiguration(applicationID: appID, apiBaseURL: "https://api.therelaytrack.com/")
        XCTAssertEqual(minimal, explicit)
        XCTAssertEqual(minimal.apiBaseURL, "https://api.therelaytrack.com")
        let memory = Memory(), fake = Fake()
        let first = RelayTrack(storage: memory, transport: fake, automaticRetry: false)
        try await first.initialize(explicit)
        let id = try await first.installationID()
        try await first.initialize(minimal)
        let next = RelayTrack(storage: memory, transport: fake, automaticRetry: false)
        try await next.initialize(minimal)
        let nextID = try await next.installationID()
        let reports = await fake.count("/installations")
        XCTAssertEqual(nextID, id)
        XCTAssertEqual(reports, 1)
        XCTAssertEqual(Set(memory.scopes).count, 1)
    }
    func testMobileReferenceUsesReferredInstallationAcrossRelaunch() async throws {
        let memory = Memory(), fake = Fake()
        await fake.enableMobile()
        let client = RelayTrack(storage: memory, transport: fake, automaticRetry: false)
        try await client.initialize(config())
        let organic = try await client.revenueCatReference(appUserID: "anonymous")
        XCTAssertNil(organic)
        _ = try await client.resolveReferralFromPaste(origin + "/referral#relay_click_id=" + token)
        let next = RelayTrack(storage: memory, transport: fake, automaticRetry: false)
        try await next.initialize(config())
        let reference = try await next.revenueCatReference(appUserID: "anonymous")
        XCTAssertEqual(reference, token)
    }
    func testInstallationOnlyDoesNotOfferPaste() async throws {
        let client = RelayTrack(storage: Memory(), transport: Fake(), automaticRetry: false)
        try await client.initialize(RelayConfiguration(applicationID: appID))
        let offered = try await client.shouldOfferReferralRecovery()
        XCTAssertFalse(offered)
    }

    func testHostedLinkAndRecovery() async throws {
        let hosted = try RelayConfiguration.hosted(applicationID: appID.uppercased())
        let domain = "https://" + appID + ".go.therelaytrack.com"
        XCTAssertEqual(hosted.iosLinkOrigin, domain)
        XCTAssertThrowsError(try RelayConfiguration.hosted(applicationID: "invalid"))
        let fake = Fake()
        let client = RelayTrack(storage: Memory(), transport: fake, automaticRetry: false)
        try await client.initialize(hosted)
        let offered = try await client.shouldOfferReferralRecovery()
        XCTAssertTrue(offered)
        let wrong = try await client.handleIncomingLink(origin + "/r/creator?platform=ios")
        XCTAssertFalse(wrong)
        let accepted = try await client.handleIncomingLink(domain + "/r/creator?platform=ios")
        XCTAssertTrue(accepted)
        let afterLink = try await client.shouldOfferReferralRecovery()
        XCTAssertFalse(afterLink)
        let signals = try await fake.signals()
        XCTAssertEqual(signals.map { $0["link_code"] }, ["creator"])
    }

    func testRecoveryDoesNotPromptAgainForQueuedPaste() async throws {
        let fake = Fake()
        await fake.setOffline(true)
        let client = RelayTrack(storage: Memory(), transport: fake, automaticRetry: false)
        try await client.initialize(config())
        let accepted = try await client.resolveReferralFromPaste(origin + "/referral#relay_click_id=" + token)
        XCTAssertTrue(accepted)
        let offered = try await client.shouldOfferReferralRecovery()
        XCTAssertFalse(offered)
    }

    func testOnlySpecificCustomerConflictIsExpected() async throws {
        let fake = Fake()
        await fake.enableMobile()
        let client = RelayTrack(storage: Memory(), transport: fake, automaticRetry: false)
        try await client.initialize(config(), initialURL: origin + "/r/creator?platform=ios")
        for (code, expected) in [("referral_reference_already_assigned", RelayError.referralAlreadyAssigned),
                                 ("other_conflict", .backendRejected)] {
            await fake.rejectReference(code)
            do {
                _ = try await client.revenueCatReference(appUserID: "anonymous")
                XCTFail("Expected a conflict")
            } catch { XCTAssertEqual(error as? RelayError, expected) }
        }
    }

    func testIdentityOrganicAndRelaunch() async throws {
        let memory = Memory(), fake = Fake()
        let first = RelayTrack(storage: memory, transport: fake, automaticRetry: false)
        try await first.initialize(config())
        let id = try await first.installationID()
        XCTAssertTrue(Parser.uuid(id, v4: true))
        let state = try await first.cachedAttribution(); XCTAssertEqual(state.status, .unattributed)
        let second = RelayTrack(storage: memory, transport: fake, automaticRetry: false)
        try await second.initialize(config())
        let next = try await second.installationID(); XCTAssertEqual(next, id)
        let reports = await fake.count("/installations"); XCTAssertEqual(reports, 1)
    }
    func testOfflinePasteRelaunchRetryAndDuplicate() async throws {
        let memory = Memory(), fake = Fake(); await fake.setOffline(true)
        let first = RelayTrack(storage: memory, transport: fake, automaticRetry: false)
        try await first.initialize(config())
        let id = try await first.installationID()
        let accepted = try await first.resolveReferralFromPaste(origin + "/referral#relay_click_id=" + token, source: .deferred)
        XCTAssertTrue(accepted)
        let pending = try await first.deliveryStatus(); XCTAssertEqual(pending.pendingEvidence, 1)
        let second = RelayTrack(storage: memory, transport: fake, automaticRetry: false)
        try await second.initialize(config())
        let same = try await second.installationID(); XCTAssertEqual(id, same)
        await fake.setOffline(false); try await second.retryPending()
        let done = try await second.deliveryStatus(); XCTAssertEqual(done.pendingEvidence, 0); XCTAssertTrue(done.installationReported)
        _ = try await second.resolveReferralFromPaste(origin + "/referral#relay_click_id=" + token, source: .deferred)
        let calls = await fake.count("/resolve"); XCTAssertEqual(calls, 1)
        let state = try await second.attribution(); XCTAssertEqual(state.status, .attributed)
    }
    func testConcurrentInitializationAndUniversalLinks() async throws {
        let fake = Fake(), memory = Memory()
        let client = RelayTrack(storage: memory, transport: fake, automaticRetry: false)
        let config = try config()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<20 { group.addTask { try await client.initialize(config, initialURL: origin + "/r/code?platform=ios") } }
            try await group.waitForAll()
        }
        let reports = await fake.count("/installations"), decisions = await fake.count("/resolve")
        XCTAssertEqual(reports, 1); XCTAssertEqual(decisions, 1)
        let signals = try await fake.signals()
        XCTAssertEqual(signals.first?["method"], "ios_universal_link")
        XCTAssertTrue(Parser.uuid(signals.first!["link_event_id"]!, v4: true))
    }
    func testPersistBeforeNetworkAndFailClosed() async throws {
        let memory = Memory(), fake = Fake(); memory.fail = true
        let client = RelayTrack(storage: memory, transport: fake, automaticRetry: false)
        do { try await client.initialize(config()); XCTFail() } catch { XCTAssertEqual(error as? RelayError, .storage) }
        let count = await fake.count(""); XCTAssertEqual(count, 0)
        memory.fail = false; memory.data = Data("bad".utf8)
        let corrupt = RelayTrack(storage: memory, transport: fake, automaticRetry: false)
        do { try await corrupt.initialize(config()); XCTFail() } catch { XCTAssertEqual(error as? RelayError, .corruptState) }
    }
    func testTerminalConflictExpiryAndMalformed() async throws {
        for outcome in ["conflict", "expired", "ineligible"] {
            let fake = Fake(); await fake.setOutcome(outcome)
            let client = RelayTrack(storage: Memory(), transport: fake, automaticRetry: false)
            try await client.initialize(config())
            _ = try await client.resolveReferralFromPaste(origin + "/referral#relay_click_id=" + token)
            try await client.retryPending()
            let count = await fake.count("/resolve"); XCTAssertEqual(count, 1)
            let pending = try await client.deliveryStatus(); XCTAssertEqual(pending.pendingEvidence, 0)
        }
        let fake = Fake(); await fake.setMalformed()
        let client = RelayTrack(storage: Memory(), transport: fake, automaticRetry: false)
        try await client.initialize(config())
        let status = try await client.deliveryStatus(); XCTAssertTrue(status.blocked)
    }
    func testConfigurationAndUnsupportedContent() async throws {
        for url in ["http://example.test", "https://user:pass@example.test", "https://example.test/path", "https://example.test?x=1"] {
            XCTAssertThrowsError(try RelayConfiguration(applicationID: appID, apiBaseURL: url))
        }
        XCTAssertThrowsError(try RelayConfiguration(applicationID: appID, apiBaseURL: "https://api.example.test", iosLinkOrigin: "https://other.example.test"))
        let fake = Fake(), client = RelayTrack(storage: Memory(), transport: Fake(), automaticRetry: false)
        try await client.initialize(config())
        let config2 = try RelayConfiguration(applicationID: appID, apiBaseURL: "https://other.example.test")
        do { try await client.initialize(config2); XCTFail() } catch { XCTAssertEqual(error as? RelayError, .configurationMismatch) }
        for raw in ["private pasted text", origin + "/r/../code?platform=ios", origin + "/r/code?platform=ios&extra=1"] {
            let paste = try await client.resolveReferralFromPaste(raw), link = try await client.handleIncomingLink(raw)
            XCTAssertFalse(paste); XCTAssertFalse(link)
        }
        let unused = await fake.count(""); XCTAssertEqual(unused, 0)
    }
    func testPriorityBoundedQueueAndExhaustion() async throws {
        var clock: TimeInterval = 100
        let fake = Fake(); await fake.setOffline(true)
        let memory = Memory(), client = RelayTrack(storage: Memory(), transport: fake, now: { clock }, automaticRetry: false)
        try await client.initialize(config())
        for _ in 0..<8 {
            clock += 100
            _ = try await client.resolveReferralFromPaste(origin + "/referral#relay_click_id=" + UUID().uuidString.lowercased())
        }
        let status = try await client.deliveryStatus(); XCTAssertTrue(status.retryExhausted); XCTAssertEqual(status.pendingEvidence, 8)
        let full = try await client.handleIncomingLink(origin + "/r/code?platform=ios"); XCTAssertFalse(full)
        let ordered = RelayTrack(storage: memory, transport: fake, automaticRetry: false)
        try await ordered.initialize(config())
        _ = try await ordered.resolveReferralFromPaste(origin + "/referral#relay_click_id=" + token)
        _ = try await ordered.handleIncomingLink(origin + "/r/code?platform=ios")
        let disk = try JSONDecoder().decode(State.self, from: memory.data!)
        XCTAssertEqual(disk.pending.first?.signal.method, "ios_universal_link")
    }
}
