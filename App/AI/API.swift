import AppKit
import CryptoKit
import Foundation
import IOKit
import Security

// Claude through the Messages API, for whoever has no Claude Code (the app as it's given): with their own key to
// Claude, or with Roger's (the free try, through Roger's server: server/supabase/functions/account). A video's
// conversation is kept whole, as Claude Code kept it (talk-api.json beside talk.json): every turn is sent again,
// and the prompt cache makes what was said before cheap.

/// Small secrets on this Mac: their own key to Claude, their session with Roger. In a test's own home: a file there
enum Secrets {
    private static let service = Home.name
    private static var file: URL? { ProcessInfo.processInfo.environment["ROGER_HOME"].map { URL(fileURLWithPath: $0).appendingPathComponent("secrets.json") } }
    static func get(_ k: String) -> String? {
        if let f = file { return ((try? JSONSerialization.jsonObject(with: Data(contentsOf: f))) as? [String: String])?[k] }
        var out: AnyObject?
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: k, kSecReturnData as String: true]
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func set(_ k: String, _ v: String?) {
        if let f = file {
            var all = ((try? JSONSerialization.jsonObject(with: Data(contentsOf: f))) as? [String: String]) ?? [:]
            all[k] = v
            try? JSONSerialization.data(withJSONObject: all).write(to: f, options: .atomic)
            return
        }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: k]
        SecItemDelete(q as CFDictionary)
        guard let v else { return }
        var add = q; add[kSecValueData as String] = Data(v.utf8); add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}

/// Who they are with Roger, without signing in: this install's anonymous session (Supabase Auth), joined to the account
/// of the Mac it's on (server/accounts.sql). Roger deleted and installed again finds the same account through the Mac
enum Account {
    static let base = URL(string: "https://zpnqspsrypsgcmcjdskm.supabase.co")!
    /// The project's publishable key: public by design (what's allowed is decided on the server)
    private static let key = "sb_publishable_vOT1f0s-hbp5cdTZlPg8Sg_CdiFHd39"
    private static let net: URLSession = { let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 300; c.timeoutIntervalForResource = 600; return URLSession(configuration: c) }()
    struct Session: Codable { var access: String; var refresh: String; var until: Double; var email: String; var joined = false
        init(access: String, refresh: String, until: Double, email: String) { self.access = access; self.refresh = refresh; self.until = until; self.email = email }
        init(from d: Decoder) throws { let c = try d.container(keyedBy: CodingKeys.self); access = try c.decode(String.self, forKey: .access); refresh = try c.decode(String.self, forKey: .refresh); until = try c.decode(Double.self, forKey: .until); email = (try? c.decode(String.self, forKey: .email)) ?? ""; joined = (try? c.decode(Bool.self, forKey: .joined)) ?? false }
    }
    static var session: Session? {
        get { Secrets.get("session").flatMap { try? JSONDecoder().decode(Session.self, from: Data($0.utf8)) } }
        set { Secrets.set("session", newValue.flatMap { try? String(data: JSONEncoder().encode($0), encoding: .utf8) }) }
    }

    static func call(_ path: String, _ body: [String: Any]? = nil, token: String? = nil, seconds: Double = 30) async throws -> (Int, Any?) {
        var r = URLRequest(url: URL(string: base.absoluteString + "/" + path)!); r.timeoutInterval = seconds
        r.setValue(key, forHTTPHeaderField: "apikey")
        if let token { r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body { r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (d, res) = try await net.data(for: r)
        return ((res as? HTTPURLResponse)?.statusCode ?? 0, try? JSONSerialization.jsonObject(with: d))
    }
    private static func signed(_ j: Any?, _ email: String) throws {
        guard let o = j as? [String: Any], let a = o["access_token"] as? String, let r = o["refresh_token"] as? String else { throw Fail("Roger’s server didn’t answer") }
        session = Session(access: a, refresh: r, until: Date().timeIntervalSince1970 + ((o["expires_in"] as? Double) ?? 3600), email: email)
    }
    /// The Mac, as the server knows it: a hash of its own id (it doesn't change when Roger or macOS is installed again),
    /// never the id itself. A check may pretend another Mac (ROGER_MAC)
    static var mac: String {
        #if DEBUG
        if let m = ProcessInfo.processInfo.environment["ROGER_MAC"] { return SHA256.hash(data: Data(("roger-mac-v1:" + m).utf8)).map { String(format: "%02x", $0) }.joined() }
        #endif
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        defer { IOObjectRelease(service) }
        let id = (IORegistryEntryCreateCFProperty(service, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String) ?? (ProcessInfo.processInfo.hostName)
        return SHA256.hash(data: Data(("roger-mac-v1:" + id).utf8)).map { String(format: "%02x", $0) }.joined()
    }
    /// A session and its account, made when there's none (once: two asking at once wait for the same one)
    nonisolated(unsafe) private static var making: Task<String, Error>?
    static func ensure() async throws -> String {
        if let s = session, s.joined { return try await token() }
        if let m = making { return try await m.value }
        let t = Task<String, Error> {
            defer { making = nil }
            if session == nil {
                let (s, j) = try await call("auth/v1/signup", [String: Any]())
                if s != 200 { throw Fail("Roger’s server didn’t answer") }
                try signed(j, "")
            }
            let (s, j) = try await call("functions/v1/account/device", ["mac": mac, "install": Measure.install], token: try await token())
            if s == 401 { session = nil; throw Fail("signed_out") }
            if s != 200 { throw Fail("Roger’s server didn’t answer") }
            session?.joined = true
            last = J(j)
            return try await token()
        }
        making = t
        return try await t.value
    }
    /// What the server said last about the account
    nonisolated(unsafe) static var last: J?
    /// Their session, renewed when it's about to end
    static func token() async throws -> String {
        guard var s = session else { return try await ensure() }
        if s.until > Date().timeIntervalSince1970 + 60 { return s.access }
        let (code, j) = try await call("auth/v1/token?grant_type=refresh_token", ["refresh_token": s.refresh])
        guard code == 200, let o = j as? [String: Any], let a = o["access_token"] as? String, let r = o["refresh_token"] as? String else {
            // The session is gone (it can't be renewed): a new one, that finds the account again through the Mac
            if code == 400 || code == 401 { session = nil; return try await ensure() }
            throw Fail("Roger’s server didn’t answer")
        }
        s.access = a; s.refresh = r; s.until = Date().timeIntervalSince1970 + ((o["expires_in"] as? Double) ?? 3600); session = s
        return a
    }
    /// Another Mac's license key (bought with Lemon Squeezy): this Mac joins the account that bought it.
    /// Throws why not ("license_key", "license_limit", "license_expired")
    static func link(_ key: String) async throws -> J {
        let (s, j) = try await call("functions/v1/account/link", ["key": key, "mac": mac], token: try await ensure())
        let o = J(j)
        if s == 200, o["ok"]?.flag == true { last = o; return o }
        throw Fail("license_" + (o["why"]?.s ?? "key"))
    }
    /// Where Starter is bought: the server makes the checkout for this account (Stripe's, or Lemon Squeezy's while it
    /// says so), so the purchase lands on it
    static let checkout = "https://roger-studio.lemonsqueezy.com/checkout/buy/9dfcb299-dd9e-4492-8012-8d089042dd9a"
    static func buy() async {
        if let (s, j) = try? await call("functions/v1/account/checkout", [:], token: try await ensure()), s == 200, let u = J(j)["url"]?.s.flatMap(URL.init(string:)) {
            NSWorkspace.shared.open(u); return
        }
        guard let acc = (try? await status())?["account"]?.s else { return }
        var c = URLComponents(string: checkout)!
        c.queryItems = [URLQueryItem(name: "checkout[custom][account]", value: acc)]
        if let u = c.url { NSWorkspace.shared.open(u) }
    }
    /// Where they manage their subscription (cancel, card, invoices): Lemon Squeezy's portal, opened for them
    static func manage() async throws {
        let (s, j) = try await call("functions/v1/account/manage", token: try await ensure())
        guard s == 200, let u = J(j)["url"]?.s.flatMap(URL.init(string:)) else { throw Fail("Roger’s server didn’t answer") }
        NSWorkspace.shared.open(u)
    }
    /// Their free credits, the month's, whether they wait
    static func status() async throws -> J {
        let (s, j) = try await call("functions/v1/account/status", token: try await ensure())
        if s == 401 || s == 409 { session = nil; _ = try await ensure(); return last ?? J(j) }
        last = J(j)
        return J(j)
    }
    /// A video starts with Roger's Claude: it takes its share, or why not ("free_used", "free_empty", "free_long")
    static func start(take: String, seconds: Double) async throws -> String {
        let (s, j) = try await call("functions/v1/account/start", ["take": take, "seconds": seconds], token: try await ensure())
        if s == 401 || s == 409 { session = nil; throw Fail("signed_out") }
        let o = j as? [String: Any]
        if let v = o?["video"] as? String { return v }
        throw Fail("free_" + ((o?["why"] as? String) ?? "server"))
    }
}

enum ClaudeAPI {
    static let model = "claude-sonnet-5-5"
    /// USD per million tokens, Claude Sonnet 5.5 (platform.claude.com/docs/en/about-claude/pricing, 30 Nov 2026); a search, 1 cent
    static func usd(_ u: [String: Any]) -> Double {
        func n(_ k: String) -> Double { (u[k] as? Double) ?? Double((u[k] as? Int) ?? 0) }
        let c = u["cache_creation"] as? [String: Any], w1h = Double((c?["ephemeral_1h_input_tokens"] as? Int) ?? 0), w = n("cache_creation_input_tokens")
        let searches = Double(((u["server_tool_use"] as? [String: Any])?["web_search_requests"] as? Int) ?? 0)
        return (n("input_tokens") * 2 + max(0, w - w1h) * 2.5 + w1h * 4 + n("cache_read_input_tokens") * 0.1 + n("output_tokens") * 10) / 1e6 + searches * 0.01
    }
    enum Way { case key(String), roger }

    static func ask(_ prompt: String, stage: String = "other", system: String, effort: String, images: [AI.Shot], web: Bool, seconds: Double, talk: AI.Talk?, way: Way) async throws -> (text: String, usd: Double) {
        let user: [String: Any] = ["role": "user", "content": images.map(\.j) + [["type": "text", "text": prompt]]]
        var messages = (talk?.messages ?? []) + [user]
        // Roger's Claude: for this video, which took its share when it started
        var video: String?
        if case .roger = way { video = try await videoOf(talk ?? AI.here.map(AI.Talk.init)) }
        var spent = 0.0, said: [[String: Any]] = []
        // A search may pause the turn: it goes on where it stopped
        for _ in 0..<5 {
            var body: [String: Any] = ["model": model, "max_tokens": 32_000, "system": system, "messages": messages,
                                       "output_config": ["effort": effort], "cache_control": ["type": "ephemeral"]]
            if web { body["tools"] = [["type": "web_search_20260209", "name": "web_search"], ["type": "web_fetch_20260209", "name": "web_fetch"]] }
            let a = try await send(body, way: way, video: video, stage: stage, seconds: seconds)
            let usage = (a["usage"] as? [String: Any]) ?? [:], cost = usd(usage)
            spent += cost
            Meter.add(tokensIn: ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"].reduce(0) { $0 + ((usage[$1] as? Int) ?? 0) }, out: (usage["output_tokens"] as? Int) ?? 0, usd: cost)
            let content = (a["content"] as? [[String: Any]]) ?? []
            said += content
            if (a["stop_reason"] as? String) == "pause_turn" { messages.append(["role": "assistant", "content": content]); continue }
            break
        }
        let text = said.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined()
        if text.isEmpty { throw Fail("The AI didn’t answer") }
        // What's kept of its turn: what it said (what it searched isn't needed to go on)
        talk?.keep(user, ["role": "assistant", "content": [["type": "text", "text": text]]], spent: spent)
        return (text, spent)
    }
    private static func videoOf(_ talk: AI.Talk?) async throws -> String? {
        guard let talk else { return nil }
        if let v = talk.video { return v }
        let dir = talk.file.deletingLastPathComponent(), edit = (try? Data(contentsOf: dir.appendingPathComponent("edit.json"))).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        let seconds = (edit?["duration"] as? Double) ?? 0
        let v = try await Account.start(take: Measure.id(dir.lastPathComponent), seconds: max(1, seconds))
        talk.video = v
        return v
    }
    private static func send(_ body: [String: Any], way: Way, video: String?, stage: String, seconds: Double) async throws -> [String: Any] {
        let status: Int, j: Any?
        switch way {
        case .key(let k):
            var r = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!); r.httpMethod = "POST"; r.timeoutInterval = seconds
            r.setValue(k, forHTTPHeaderField: "x-api-key"); r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version"); r.setValue("application/json", forHTTPHeaderField: "content-type")
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (d, res) = try await URLSession.shared.data(for: r)
            status = (res as? HTTPURLResponse)?.statusCode ?? 0; j = try? JSONSerialization.jsonObject(with: d)
        case .roger:
            (status, j) = try await Account.call("functions/v1/account/claude", ["video": video ?? "", "stage": stage, "request": body], token: try await Account.ensure(), seconds: seconds)
        }
        let o = (j as? [String: Any]) ?? [:]
        if status == 200 { return o }
        let error = o["error"], why = (error as? [String: Any])?["message"] as? String ?? (error as? String) ?? "error \(status)"
        switch (way, status) {
        case (.roger, 401), (.roger, 409): Account.session = nil; throw Fail("signed_out")
        case (.roger, 402): throw Fail("free_" + why)
        case (.key, 401): throw Fail("Your Claude key isn’t valid")
        default: throw Fail("The AI: \(why)")
        }
    }
}
