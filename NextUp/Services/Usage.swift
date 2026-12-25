import Foundation

/// Anonymous counts of what gets used, sent to TelemetryDeck. UsageEvent lists everything it can send.
/// Off in Settings means nothing is counted, and what was waiting and the random ID are erased.
@MainActor
enum Usage {
    /// From the TelemetryDeck dashboard. Not a secret. Empty sends nothing.
    static let appID = "46B3F316-6302-4066-9B57-83230535408E"

    nonisolated static let enabledKey = "shareUsage"
    private static let userKey = "usageID"
    private static let queueKey = "usageQueue"
    private static let openedKey = "usageOpened"
    private static let endpoint = URL(string: "https://nom.telemetrydeck.com/v2/namespace/com.nextup/")!
    private static var sending: Task<Void, Never>?
    /// No cookies or cache, and plain headers: the usual ones would add the phone's languages and exact system build.
    private static let session: URLSession = {
        let plain = URLSessionConfiguration.ephemeral
        plain.httpCookieStorage = nil
        plain.httpAdditionalHeaders = ["User-Agent": "NextUp", "Accept-Language": "en"]
        return URLSession(configuration: plain)
    }()
    private static var defaults: UserDefaults { .standard }

    private static let allowed: Bool = {
        #if DEBUG
        // Development builds and the automated tests are not people using the app.
        return false
        #else
        return !appID.isEmpty && !ProcessInfo.processInfo.arguments.contains("-demoData")
        #endif
    }()

    static var isOn: Bool { defaults.bool(forKey: enabledKey) }

    /// The first screen says that counts are shared, so finishing it turns them on. An iPhone set up before that
    /// line existed was never told, and stays off until its owner turns the switch on.
    static func firstScreenDone() {
        if defaults.object(forKey: enabledKey) == nil { defaults.set(true, forKey: enabledKey) }
    }

    static func setOn(_ on: Bool) {
        defaults.set(on, forKey: enabledKey)
        guard !on else { return }
        sending?.cancel()
        for key in [userKey, queueKey, openedKey] { defaults.removeObject(forKey: key) }
    }

    /// Safe from anywhere: counting never delays or fails what you are doing.
    nonisolated static func count(_ event: UsageEvent) {
        Task { @MainActor in add(event) }
    }

    static func opened(now: Date = Date()) {
        guard allowed, isOn else { return }
        if let last = defaults.object(forKey: openedKey) as? Date, Calendar.current.isDate(last, inSameDayAs: now) {
            send()
        } else {
            defaults.set(now, forKey: openedKey)
            add(.opened)
        }
    }

    private static func add(_ event: UsageEvent) {
        guard allowed, isOn else { return }
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let signal = UsageSignal(event, appID: appID, user: user, date: Date(), app: "\(version) (\(build))",
                                 system: "iOS \(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)")
        // Kept for later without a signal, up to a point.
        queue = (queue + [signal]).suffix(100)
        send()
    }

    /// A random ID made on this iPhone, so ten workouts by one person are not counted as ten people.
    private static var user: String {
        if let id = defaults.string(forKey: userKey) { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: userKey)
        return id
    }

    private static var queue: [UsageSignal] {
        get { defaults.data(forKey: queueKey).flatMap { try? JSONDecoder().decode([UsageSignal].self, from: $0) } ?? [] }
        set {
            if newValue.isEmpty { defaults.removeObject(forKey: queueKey) }
            else if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: queueKey) }
        }
    }

    private static func send() {
        let batch = queue
        guard sending == nil, !batch.isEmpty, let body = try? JSONEncoder().encode(batch) else { return }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        sending = Task {
            let status = ((try? await session.data(for: request))?.1 as? HTTPURLResponse)?.statusCode ?? 0
            sending = nil
            let sent = (200..<300).contains(status)
            // Refused for good, so sending it again would only hold up later counts. Anything else is tried again
            // with the next count or launch.
            let refused = [400, 401, 403, 404, 413, 422, 501, 505].contains(status)
            guard sent || refused, isOn else { return }
            queue = queue.filter { !batch.contains($0) }
            if sent { send() }
        }
    }
}
