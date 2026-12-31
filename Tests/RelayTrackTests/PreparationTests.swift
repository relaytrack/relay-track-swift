import XCTest
@testable import RelayTrack

@MainActor
final class PreparationTests: XCTestCase {
    private var customer = "first"
    private var writes: [[String: String]] = []
    private var attempts = 0

    private func adapter(budget: UInt64 = 3_000_000_000,
                         lookup: @escaping (String) async throws -> String?) -> RelayRevenueCatPreparation {
        RelayRevenueCatPreparation(appUserID: { self.customer }, setAttributes: { self.writes.append($0) },
                                   budget: budget) { id in
            self.attempts += 1
            return try await lookup(id)
        }
    }

    func testConcurrentAndRepeatPreparationWritesOnce() async {
        let helper = adapter { _ in
            try await Task.sleep(nanoseconds: 20_000_000)
            return "opaque"
        }
        async let a = helper.prepare()
        async let b = helper.prepare()
        let results = await [a, b, helper.prepare()]
        XCTAssertEqual(results, [.attached, .attached, .attached])
        XCTAssertEqual(attempts, 1)
        XCTAssertEqual(writes, [["relay_referral": "opaque"]])
    }

    func testSwitchDuringLookupDoesNotWrite() async {
        let helper = adapter { _ in
            self.customer = "second"
            return "opaque"
        }
        let outcome = await helper.prepare()
        XCTAssertEqual(outcome, .customerChanged)
        XCTAssertTrue(writes.isEmpty)
    }

    func testLateLookupCannotWriteOrCompleteNewerCall() async {
        var delayed: CheckedContinuation<String?, Never>?
        let helper = adapter(budget: 100_000_000) { id in
            if id == "first" { return await withCheckedContinuation { delayed = $0 } }
            delayed?.resume(returning: "stale")
            await Task.yield()
            return "fresh"
        }
        let first = await helper.prepare()
        XCTAssertEqual(first, .timedOut)
        customer = "second"
        let second = await helper.prepare()
        XCTAssertEqual(second, .attached)
        XCTAssertEqual(writes, [["relay_referral": "fresh"]])
    }

    func testCancellationAndBusyCustomer() async {
        let started = expectation(description: "lookup started")
        let helper = adapter { _ in
            started.fulfill()
            try await Task.sleep(nanoseconds: 5_000_000_000)
            return "stale"
        }
        let task = Task { await helper.prepare() }
        await fulfillment(of: [started], timeout: 1)
        customer = "second"
        let second = await helper.prepare()
        XCTAssertEqual(second, .busy)
        task.cancel()
        let first = await task.value
        XCTAssertEqual(first, .cancelled)
        XCTAssertTrue(writes.isEmpty)
    }

    func testOrganicCanBecomeReferredAndTransientErrorsRetry() async {
        let helper = adapter { _ in
            switch self.attempts {
            case 1: return nil
            case 2: throw RelayError.network
            default: return "opaque"
            }
        }
        let first = await helper.prepare()
        let second = await helper.prepare()
        XCTAssertEqual(first, .noReference)
        XCTAssertEqual(second, .attached)
        XCTAssertEqual(attempts, 3)
        XCTAssertEqual(writes.count, 1)
    }

    func testInvalidCustomerAndBoundedNetworkRetries() async {
        let helper = adapter { _ in throw RelayError.network }
        customer = ""
        let invalid = await helper.prepare()
        XCTAssertEqual(invalid, .failed)
        XCTAssertEqual(attempts, 0)
        customer = "valid"
        let failure = await helper.prepare()
        XCTAssertEqual(failure, .failed)
        XCTAssertEqual(attempts, 3)
        XCTAssertTrue(writes.isEmpty)
    }

    func testConflictIsDeduplicatedAndOtherRejectionsAreFailures() async {
        let helper = adapter { id in
            if id == "first" { throw RelayError.referralAlreadyAssigned }
            throw RelayError.backendRejected
        }
        for _ in 0..<2 {
            let outcome = await helper.prepare()
            XCTAssertEqual(outcome, .referralAlreadyAssigned)
        }
        customer = "other"
        let other = await helper.prepare()
        XCTAssertEqual(other, .failed)
        XCTAssertEqual(attempts, 2)
        XCTAssertTrue(writes.isEmpty)
    }
}
