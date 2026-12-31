import Foundation

/// One process-wide client. All operations, including suspended network calls, are serialized.
/// Host apps forward cold/warm links and lifecycle changes explicitly; no pasteboard polling.
///
/// Call ``initialize(_:initialURL:onDiagnostic:)`` once at startup, before any other method.
/// Until then, every method throws ``RelayError/notInitialized``.
public actor RelayTrack {
    /// The client for the whole app.
    public static let shared = RelayTrack()
    /// The version of this SDK.
    public static let version = "1.1.4"
    private var configuration: RelayConfiguration?
    private var state: State?
    private var scope = ""
    private let storage: RelayStorage
    private let transport: RelayTransport
    private let now: () -> TimeInterval
    private let automaticRetry: Bool
    private var diagnostic: (@Sendable (RelayDiagnostic) -> Void)?
    private var active = true
    private var fault: RelayError?
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var timer: Task<Void, Never>?

    // Dependency injection remains internal; consumers use shared, never competing storage writers.
    init(storage: RelayStorage = FileStorage(), transport: RelayTransport = HTTPTransport(),
         now: @escaping () -> TimeInterval = { Date().timeIntervalSince1970 }, automaticRetry: Bool = true) {
        self.storage = storage; self.transport = transport; self.now = now
        self.automaticRetry = automaticRetry
    }
    private func acquire() async {
        if busy { await withCheckedContinuation { waiters.append($0) } }
        else { busy = true }
    }
    private func release() {
        schedule()
        if waiters.isEmpty { busy = false } else { waiters.removeFirst().resume() }
    }
    private func requireState() throws {
        if let fault { throw fault }
        guard state != nil, configuration != nil else { throw RelayError.notInitialized }
    }
    private func save() throws {
        do { try storage.save(scope: scope, data: JSONEncoder().encode(state!)) }
        catch { fault = .storage; throw RelayError.storage }
    }

    /// Starts the SDK and reports the installation.
    ///
    /// Persists identity before any HTTP call. Offline startup succeeds with pending delivery.
    /// A second call with the same configuration is safe. A different one throws
    /// ``RelayError/configurationMismatch``.
    ///
    /// - Parameters:
    ///   - config: The public settings of the app.
    ///   - initialURL: The original link that opened the app, if there is one.
    ///   - onDiagnostic: Receives progress for debugging. Only the first call sets it.
    public func initialize(_ config: RelayConfiguration, initialURL: String? = nil,
                           onDiagnostic: (@Sendable (RelayDiagnostic) -> Void)? = nil) async throws {
        await acquire(); defer { release() }
        if let fault { throw fault }
        if let configuration, configuration != config { throw RelayError.configurationMismatch }
        if state == nil {
            configuration = config
            diagnostic = onDiagnostic
            scope = Parser.digest(config.apiBaseURL + "/" + config.applicationID)
            do {
                if let data = try storage.load(scope: scope) {
                    guard data.count <= 32768 else { throw RelayError.corruptState }
                    state = try JSONDecoder().decode(State.self, from: data)
                    guard state!.valid else { throw RelayError.corruptState }
                } else { state = State() }
            } catch {
                fault = error as? RelayError ?? .corruptState
                throw fault!
            }
            try save()
        }
        if let initialURL, let signal = Parser.link(initialURL, config) { _ = try add(signal) }
        try await flush()
        if state!.reported && active {
            do { try await read() } catch { if fault != nil { throw fault! } }
        }
        diagnostic?(.initialized)
    }

    /// Returns the value for the RevenueCat customer attribute `relay_referral`, or nil if the
    /// installation has no referral to attach.
    ///
    /// The first customer that you pass keeps the referral. Another one throws
    /// ``RelayError/referralAlreadyAssigned``. Prefer ``RelayRevenueCatPreparation``, which also
    /// checks for a change of customer and limits the wait.
    public func revenueCatReference(appUserID: String) async throws -> String? {
        await acquire(); defer { release() }; try requireState()
        // A checkout may have timed out while waiting behind another actor operation.
        guard !Task.isCancelled else { throw RelayError.network }
        guard (1...255).contains(appUserID.utf16.count) else { throw RelayError.invalidConfiguration }
        guard state!.attribution != nil, let key = state!.revenueCatDeviceKey else { return nil }
        let result = try await request(base + "/revenuecat-reference",
            body: ["install_id": state!.installID, "device_key": key, "customer_hash": Parser.digest(appUserID)])
        if result["reference"] is NSNull { return nil }
        guard let value = result["reference"] as? String, Parser.uuid(value, v4: true) else { throw RelayError.invalidResponse }
        return value
    }
    /// Returns the random ID of this installation, a UUID. It stays the same when the app restarts.
    /// A new installation normally gets a new one.
    public func installationID() async throws -> String {
        await acquire(); defer { release() }; try requireState()
        return state!.installID
    }
    /// Returns what is delivered to Relay Track and what is still waiting.
    public func deliveryStatus() async throws -> RelayDeliveryStatus {
        await acquire(); defer { release() }; try requireState()
        let s = state!
        return RelayDeliveryStatus(installationReported: s.reported, pendingEvidence: s.pending.count,
            blocked: s.report.blocked, retryExhausted: (!s.reported && s.report.attempts >= 8) ||
                s.pending.contains { $0.retry.attempts >= 8 }, referralRecovery: s.recovery)
    }
    /// Returns whether a pasted referral can still help this installation.
    /// Local onboarding hint only. The service decides whether a referral earns credit.
    public func shouldOfferReferralRecovery() async throws -> Bool {
        await acquire(); defer { release() }; try requireState()
        let s = state!
        return configuration?.iosLinkOrigin != nil && s.recovery == "paste_required"
            && s.pending.isEmpty && s.attribution == nil && !s.report.blocked
    }
    /// Gives the SDK a link that opened the app.
    ///
    /// Supply the original URL string so parser validation precedes any URL normalization.
    /// Returns true if it is a referral link of this app that the SDK saved or already knew.
    /// This does not mean that the installation is attributed.
    @discardableResult public func handleIncomingLink(_ raw: String) async throws -> Bool {
        await acquire(); defer { release() }; try requireState()
        guard let signal = Parser.link(raw, configuration!) else { return false }
        let accepted = try add(signal)
        if accepted { try await flush() }
        return accepted
    }
    /// Gives the SDK a referral link that the user pasted.
    ///
    /// Call only after an explicit user paste gesture. Unrelated content is discarded locally.
    /// Returns true if it is a referral link of this app that the SDK saved or already knew.
    @discardableResult public func resolveReferralFromPaste(_ raw: String,
                                                           source: RelayPasteSource = .manual) async throws -> Bool {
        await acquire(); defer { release() }; try requireState()
        guard let signal = Parser.paste(raw, configuration!, source) else { return false }
        let accepted = try add(signal)
        if accepted { try await flush() }
        return accepted
    }
    /// Starts new delivery attempts, for example when the connection is back.
    public func retryPending() async throws {
        await acquire(); defer { release() }; try requireState()
        if !state!.report.blocked { state!.report = Retry() }
        for i in state!.pending.indices { state!.pending[i].retry = Retry() }
        try save(); try await flush()
    }
    /// Tells the SDK whether the app is in the foreground. It delivers only while the app is active.
    /// Call from scene/activity lifecycle. No background scheduler or terminated-app promise.
    public func setActive(_ value: Bool) async throws {
        await acquire(); defer { release() }; try requireState()
        active = value
        if value { try await flush() }
    }
    /// Delivers waiting evidence, asks Relay Track and returns the referral status.
    public func attribution() async throws -> RelayAttributionState {
        await acquire(); defer { release() }; try requireState()
        try await flush()
        if state!.reported && active { try await read() }
        return snapshot()
    }
    /// Returns the last known referral status without a request. It can be out of date.
    public func cachedAttribution() async throws -> RelayAttributionState {
        await acquire(); defer { release() }; try requireState()
        return snapshot()
    }
    private func snapshot() -> RelayAttributionState {
        RelayAttributionState(status: state!.attribution != nil ? .attributed :
            (!state!.reported || !state!.pending.isEmpty ? .pending : .unattributed),
            attribution: state!.attribution)
    }
    private func add(_ signal: Signal) throws -> Bool {
        if state!.handled.contains(signal.key) || state!.pending.contains(where: { $0.signal.key == signal.key }) {
            diagnostic?(.duplicate); return true
        }
        guard state!.pending.count < 8 else { diagnostic?(.queueFull); return false }
        let index = state!.pending.firstIndex { $0.signal.priority > signal.priority } ?? state!.pending.count
        state!.pending.insert(Pending(signal: signal, receivedAt: now()), at: index)
        if signal.isPaste { state!.recovery = "queued" }
        try save(); diagnostic?(.queued); return true
    }
    private func request(_ path: String, body: [String: Any]? = nil,
                         conflict: Bool = false) async throws -> [String: Any] {
        let c = configuration!
        var request = URLRequest(url: URL(string: c.apiBaseURL + path)!, timeoutInterval: c.timeout)
        request.httpMethod = body == nil ? "GET" : "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(Self.version, forHTTPHeaderField: "X-Relay-SDK-Version")
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let result: HTTPResult
        do { result = try await transport.send(request) }
        catch let error as RelayError { throw error }
        catch { throw RelayError.network }
        if result.status == 409, path == base + "/revenuecat-reference",
           result.data.count <= 16384,
           let body = try? JSONSerialization.jsonObject(with: result.data) as? [String: Any],
           let error = body["error"] as? [String: Any],
           error["code"] as? String == "referral_reference_already_assigned" {
            throw RelayError.referralAlreadyAssigned
        }
        if !(200...299).contains(result.status) && !(conflict && result.status == 409) {
            throw [408, 429].contains(result.status) || result.status >= 500
                ? RelayError.network : RelayError.backendRejected
        }
        guard result.data.count <= 16384,
              let value = try? JSONSerialization.jsonObject(with: result.data) as? [String: Any]
        else { throw RelayError.invalidResponse }
        return value
    }
    private var base: String { "/v1/applications/" + configuration!.applicationID }
    private func consume() throws {
        let item = state!.pending.removeFirst()
        state!.handled = Array((state!.handled + [item.signal.key]).suffix(32))
        if item.signal.isPaste { state!.recovery = "consumed" }
        try save()
    }
    private func flush() async throws {
        guard active, fault == nil else { return }
        if !state!.reported {
            guard state!.report.due(now()) else { return }
            state!.report.begin(now()); try save()
            do {
                let app = try await request(base)
                guard app["application_id"] as? String == configuration!.applicationID,
                      app["api_version"] as? String == "v1",
                      let methods = app["supported_methods"] as? [String], methods.contains("direct_deep_link"),
                      configuration!.iosLinkOrigin == nil || methods.contains("ios_universal_link")
                else { throw RelayError.incompatibleApplication }
                var body: [String: Any] = ["install_id": state!.installID, "platform": "ios", "sdk_version": Self.version]
                if app["mobile_attribution"] as? Bool == true && state!.revenueCatDeviceKey == nil {
                    state!.revenueCatDeviceKey = UUID().uuidString.lowercased()
                    try save()
                }
                body["referral_device_hash"] = state!.revenueCatDeviceKey.map(Parser.digest)
                body["app_version"] = configuration!.appVersion
                let report = try await request(base + "/installations", body: body)
                guard report["install_id"] as? String == state!.installID,
                      report["platform"] as? String == "ios",
                      let date = report["first_seen_at"] as? String, Parser.date(date)
                else { throw RelayError.invalidResponse }
                state!.reported = true; state!.report = Retry(); try save()
            } catch {
                if let fault { throw fault }
                state!.report.blocked = error as? RelayError != .network
                try save(); diagnostic?(.deliveryPending); return
            }
        }
        while !state!.pending.isEmpty && active {
            if now() - state!.pending[0].receivedAt > 30 * 86400 { try consume(); continue }
            guard state!.pending[0].retry.due(now()) else { return }
            state!.pending[0].retry.begin(now()); try save()
            do {
                let result = try await request(base + "/installations/" + state!.installID + "/attribution/resolve",
                                               body: ["signal": state!.pending[0].signal.body], conflict: true)
                guard let outcome = result["outcome"] as? String,
                      let reason = result["reason"] as? String,
                      Parser.matches(outcome, "^[a-z_]{1,80}$"), Parser.matches(reason, "^[a-z_]{1,80}$")
                else { throw RelayError.invalidResponse }
                let attribution = try Parser.attribution(result["attribution"])
                if ["resolved", "already_resolved", "conflict"].contains(outcome) && attribution == nil {
                    throw RelayError.invalidResponse
                }
                if let attribution { state!.attribution = attribution }
                try consume(); diagnostic?(.delivered)
            } catch {
                if let fault { throw fault }
                if error as? RelayError == .network { diagnostic?(.deliveryPending); return }
                try consume(); diagnostic?(.backendRejected)
            }
        }
    }
    private func read() async throws {
        let value = try await request(base + "/installations/" + state!.installID + "/attribution")
        guard value["install_id"] as? String == state!.installID else { throw RelayError.invalidResponse }
        state!.attribution = try Parser.attribution(value["attribution"])
        try save()
    }
    private func schedule() {
        timer?.cancel(); timer = nil
        guard automaticRetry, active, fault == nil, let state else { return }
        let retry = !state.reported ? state.report : state.pending.first?.retry
        guard let retry, !retry.blocked, retry.attempts < 8 else { return }
        let delay = max(0.1, min(60, retry.nextAt - now()))
        timer = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) } catch { return }
            await self?.tick()
        }
    }
    private func tick() async {
        await acquire(); defer { release() }
        do { try requireState(); try await flush() } catch { /* Safe status remains observable. */ }
    }
}
