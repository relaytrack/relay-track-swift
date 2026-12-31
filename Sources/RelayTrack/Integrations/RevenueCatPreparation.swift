import Foundation

/// Attaches the referral to the RevenueCat customer before a purchase.
///
/// Optional pre-checkout integration. Keep one instance beside the configured Purchases client.
/// Serialize RevenueCat login/logout with preparation and the purchase in the host app.
@MainActor
public final class RelayRevenueCatPreparation {
    /// The result of ``RelayRevenueCatPreparation/prepare()``. Every one allows checkout to continue.
    public enum Outcome: String, Sendable {
        /// RevenueCat's local attribute setter ran. Webhook delivery is independent.
        case attached
        /// The installation has no referral to attach. Check again after the user recovers one.
        case noReference = "no_reference"
        /// The RevenueCat customer changed, so nothing was attached.
        case customerChanged = "customer_changed"
        /// The referral belongs to another customer and stays there.
        case referralAlreadyAssigned = "referral_already_assigned"
        /// A preparation for another customer is still running.
        case busy
        /// The three seconds are over. No new attachment starts.
        case timedOut = "timed_out"
        /// The calling task was cancelled.
        case cancelled
        /// The customer ID is not valid, or Relay Track refused the request or could not be reached.
        case failed
    }

    private let appUserID: () -> String
    private let setAttributes: ([String: String]) -> Void
    private let lookup: (String) async throws -> String?
    private let budget: UInt64
    private var pendingCustomer: String?
    private var waiters: [UUID: CheckedContinuation<Outcome, Never>] = [:]
    private var work: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var completed: (customerHash: String, outcome: Outcome)?

    /// Creates the helper with two functions of the app's RevenueCat client.
    ///
    /// - Parameters:
    ///   - appUserID: Returns the ID of the current customer, `Purchases.shared.appUserID`.
    ///   - setAttributes: Passes the attributes to `Purchases.shared.attribution.setAttributes`.
    public convenience init(appUserID: @escaping () -> String,
                            setAttributes: @escaping ([String: String]) -> Void) {
        self.init(appUserID: appUserID, setAttributes: setAttributes, budget: 3_000_000_000) {
            try await RelayTrack.shared.revenueCatReference(appUserID: $0)
        }
    }

    init(appUserID: @escaping () -> String, setAttributes: @escaping ([String: String]) -> Void,
         budget: UInt64, lookup: @escaping (String) async throws -> String?) {
        self.appUserID = appUserID
        self.setAttributes = setAttributes
        self.lookup = lookup
        self.budget = budget
    }

    /// Call after login and referral recovery. Every outcome allows checkout to continue.
    /// Concurrent calls for the same customer share one deadline and one attribute write.
    public func prepare() async -> Outcome {
        guard !Task.isCancelled else { return .cancelled }
        let customer = appUserID()
        guard (1...255).contains(customer.utf16.count) else { return .failed }
        if let pendingCustomer, !pendingCustomer.utf8.elementsEqual(customer.utf8) { return .busy }
        if let completed, completed.customerHash == Parser.digest(customer) { return completed.outcome }
        completed = nil
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                waiters[id] = continuation
                if pendingCustomer == nil { start(customer) }
            }
        } onCancel: {
            Task { @MainActor in
                guard let waiter = self.waiters.removeValue(forKey: id) else { return }
                waiter.resume(returning: .cancelled)
                if self.waiters.isEmpty { self.finish(.cancelled) }
            }
        }
    }

    private func start(_ customer: String) {
        pendingCustomer = customer
        let deadline = DispatchTime.now() + .nanoseconds(Int(budget))
        // A pending URL request or a suspended SDK actor must not keep checkout waiting.
        timer = Task {
            do { try await Task.sleep(nanoseconds: budget) } catch { return }
            finish(.timedOut)
        }
        work = Task {
            for delay: UInt64 in [0, 250_000_000, 500_000_000] {
                if delay > 0 {
                    do { try await Task.sleep(nanoseconds: delay) } catch { return }
                }
                guard isCurrent(customer, deadline) else { return }
                do {
                    let reference = try await lookup(customer)
                    // No suspension between the identity check and the synchronous setter.
                    guard isCurrent(customer, deadline) else { return }
                    guard let reference else { return finish(.noReference) }
                    setAttributes(["relay_referral": reference])
                    return finish(.attached)
                } catch {
                    guard isCurrent(customer, deadline) else { return }
                    switch error {
                    case RelayError.network: continue
                    case RelayError.referralAlreadyAssigned: return finish(.referralAlreadyAssigned)
                    default: return finish(.failed)
                    }
                }
            }
            finish(.failed)
        }
    }

    private func isCurrent(_ customer: String, _ deadline: DispatchTime) -> Bool {
        // A late response from a cancelled task must never complete a newer attempt.
        guard !Task.isCancelled else { return false }
        guard DispatchTime.now() < deadline else { finish(.timedOut); return false }
        guard appUserID().utf8.elementsEqual(customer.utf8) else { finish(.customerChanged); return false }
        return true
    }

    private func finish(_ outcome: Outcome) {
        if let pendingCustomer, outcome == .attached || outcome == .referralAlreadyAssigned {
            completed = (Parser.digest(pendingCustomer), outcome)
        }
        work?.cancel()
        timer?.cancel()
        work = nil
        timer = nil
        pendingCustomer = nil
        for waiter in waiters.values { waiter.resume(returning: outcome) }
        waiters.removeAll()
    }
}
