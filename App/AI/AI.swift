import AppKit
import CryptoKit

/// Claude: through their own key or Roger's (the Messages API: API.swift), or, while Roger is made, through Claude Code
/// (`claude -p`, with no tools but the web's when asked)
enum AI {
    enum Brain: Equatable { case code, key, roger, none }
    /// Their own key to Claude (kept in the Keychain), read once
    nonisolated(unsafe) private static var ownKey: String?? = nil
    static var key: String? {
        get { if case .some(let k) = ownKey { return k }; let k = Secrets.get("claude-key"); ownKey = .some(k); return k }
        set { Secrets.set("claude-key", newValue); ownKey = .some(newValue) }
    }
    /// Which Claude answers: their own key, else Roger's (their free credits); while Roger is made, Claude Code too
    static var brain: Brain {
        #if DEBUG
        switch forced ?? ProcessInfo.processInfo.environment["ROGER_BRAIN"] ?? UserDefaults.standard.string(forKey: "brain") {
        case "code"?: return ClaudeCode.path != nil ? .code : .none
        case "key"?: return key != nil ? .key : .none
        case "roger"?: return .roger
        case "none"?: return .none
        default: if ClaudeCode.path != nil { return .code }
        }
        #endif
        // Their key if they gave one; if not, Roger's (an account is made for this Mac by itself: nobody signs in)
        return key != nil ? .key : .roger
    }
    static var ready: Bool { brain != .none }
    #if DEBUG
    /// A check chooses which (the test driver's "brain")
    nonisolated(unsafe) static var forced: String?
    #endif
    /// The video being worked on: what's asked outside its conversation (placing, a picture) goes on its share too
    nonisolated(unsafe) static var here: URL?

    /// A picture for it to look at: at most 1568 px on its longer side (what Claude reads)
    struct Shot { let data: Data
        init(jpeg: Data) { data = jpeg }
        init?(_ url: URL) {
            guard let i = NSImage(contentsOf: url), let cg = i.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            self.init(cg)
        }
        init?(_ cg: CGImage) {
            let k = min(1, 1568 / Double(max(cg.width, cg.height))), w = max(1, (Double(cg.width) * k).rounded()), h = max(1, (Double(cg.height) * k).rounded())
            guard let out = canvas(w, h, { c in c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: w, height: h)); c.drawUp(cg, CGRect(x: 0, y: 0, width: w, height: h)) }),
                  let d = NSBitmapImageRep(cgImage: out).representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else { return nil }
            data = d
        }
        var j: [String: Any] { ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": data.base64EncodedString()]] }
    }

    static func ask(_ prompt: String, stage: String = "other", system: String, effort: String = "low", images: [Shot] = [], web: Bool = false, seconds: Double = 60, talk: Talk? = nil) async throws -> String {
        let b = brain
        guard b != .none else { throw Fail("no AI: Claude Code isn’t installed") }
        // What happened since its last answer that it didn't see (it couldn't be done, it was undone)
        let told = talk?.notes ?? [], prompt = told.isEmpty ? prompt : "Since your last answer:\n" + told.map { "- " + $0 }.joined(separator: "\n") + "\n\n" + prompt
        if b == .code {
            let turn = talk.map { (id: $0.id, first: $0.turns == 0, spent: $0.spent) }
            let out = try await within(seconds) { try await ClaudeCode.ask(prompt, system: system, effort: effort, images: images, web: web, seconds: seconds, session: turn) }
            talk?.said(out.spent)
            return out.text
        }
        let way: ClaudeAPI.Way = b == .key ? .key(key ?? "") : .roger
        return try await within(seconds + 15) { try await ClaudeAPI.ask(prompt, stage: stage, system: system, effort: effort, images: images, web: web, seconds: seconds, talk: talk, way: way) }.text
    }
    /// One conversation with Claude for one video: everything about it is said in the same one, and it remembers
    final class Talk: @unchecked Sendable {
        let id: String; private(set) var turns: Int; private(set) var notes: [String]; let file: URL
        /// With Roger's Claude: the video it's paid from (its share, taken when it started)
        var video: String? { didSet { save() } }
        /// Through the API: the whole conversation, sent again each turn (talk-api.json)
        private(set) lazy var messages: [[String: Any]] = ((try? Data(contentsOf: said)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [[String: Any]]) ?? []
        private var said: URL { file.deletingLastPathComponent().appendingPathComponent("talk-api.json") }
        /// What the whole conversation has cost so far (Claude Code says it so)
        private(set) var spent: Double
        /// The video's conversation, kept with it (talk.json)
        init(_ dir: URL) {
            file = dir.appendingPathComponent("talk.json")
            let j = (try? String(contentsOf: file, encoding: .utf8)).flatMap { try? J.parse($0) }
            // Begun under other instructions (Roger was updated since): a new conversation, so the old ones' ways don't stay
            let same = j?["rules"]?.s == Talk.rules
            id = same ? j?["id"]?.s ?? UUID().uuidString.lowercased() : UUID().uuidString.lowercased(); turns = same ? j?["turns"]?.int ?? 0 : 0
            notes = (j?["notes"]?.a ?? []).compactMap(\.s); spent = j?["spent"]?.n ?? 0
            video = j?["video"]?.s
            if !same { messages = []; try? FileManager.default.removeItem(at: said) }
        }
        /// Which instructions the conversation began under
        static let rules = Insecure.MD5.hash(data: Data(prompt("assembler").utf8)).map { String(format: "%02x", $0) }.joined()
        /// Through the API: its turn, kept whole
        func keep(_ asked: [String: Any], _ answer: [String: Any], spent cost: Double) {
            messages += [asked, answer]
            try? JSONSerialization.data(withJSONObject: messages).write(to: said, options: .atomic)
            turns += 1; notes = []; spent += cost; save()
        }
        /// It answered: what it's told next starts from here
        func said(_ total: Double) { turns += 1; notes = []; spent = max(spent, total); save() }
        /// Something it should know with its next turn
        func note(_ t: String) { guard turns > 0 else { return }; notes = Array((notes + [t]).suffix(8)); save() }
        private func save() { try? J.obj(Obj([("id", .str(id)), ("turns", .num(Double(turns))), ("notes", .arr(notes.map { .str($0) })), ("spent", .num(spent)), ("rules", .str(Talk.rules))] + (video.map { [("video", .str($0))] } ?? []))).json.write(to: file, atomically: true, encoding: .utf8) }
    }
    /// The answer as data. One that can't be read is asked for once more
    static func json(_ prompt: String, stage: String = "other", system: String, effort: String = "low", images: [Shot] = [], web: Bool = false, seconds: Double = 60) async throws -> J {
        let first = try await ask(prompt, stage: stage, system: system, effort: effort, images: images, web: web, seconds: seconds)
        if let j = read(first) { return j }
        let again = try await ask(prompt + "\n\nYou answered this:\n<answer>\n\(first)\n</answer>\nThat wasn’t valid JSON. Answer again with only the JSON, no other text.", stage: stage, system: system, effort: effort, images: images, web: web, seconds: seconds)
        if let j = read(again) { return j }
        throw Fail("unreadable answer")
    }
    static func shape(_ s: String) -> String { "\n\nAnswer with only valid JSON, no other text. Its shape: \(s)" }
    /// The object in a text, with the slips models make before a closing bracket taken out
    static func read(_ text: String) -> J? {
        guard let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a < b else { return nil }
        let t = String(text[a...b])
        return (try? J.parse(t)) ?? (try? J.parse(t.sub(",\\s*([}\\]])", "$1")))
    }
    /// The 1st of next month, as it's said
    static var firstOfNext: String { let c = Calendar.current, d = c.date(byAdding: .month, value: 1, to: c.date(from: c.dateComponents([.year, .month], from: Date()))!)!; return d.formatted(.dateTime.month(.wide).day()) }
    /// Why Roger AI didn't answer, as the person reads it (nil: not that)
    static func freeWhy(_ t: String) -> String? {
        if t.contains("signed_out") { return "Roger’s server didn’t answer" }
        if t.contains("free_used") { return "Your free credits are used" }
        if t.contains("free_refill") { return "Roger AI is topping up: try again in a few minutes" }
        if t.contains("free_credits") { return "This month’s credits are used" }
        if t.contains("free_empty") { return "Get Starter or bring your own Claude key" }
        if t.contains("free_spent") { return "This video can’t take more changes: export it" }
        if t.contains("free_") { return "Roger AI didn’t answer" }
        return nil
    }
    /// No usage left right now: not a bug
    static func outOfUsage(_ t: String) -> Bool { t.has("(usage|rate|session|weekly|5-hour|daily)\\s*limit|limit (reached|hit)|hit your limit|out of (usage|credits)|credit balance is too low|quota", i: true) }
}
/// Nothing is waited for forever
func within<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { g in
        g.addTask { try await work() }
        g.addTask { try await Task.sleep(for: .seconds(seconds)); throw Fail("it took too long") }
        defer { g.cancelAll() }
        return try await g.next()!
    }
}

// MARK: the subscription

enum ClaudeCode {
    private static let home = FileManager.default.homeDirectoryForCurrentUser.path
    private static var fromShell: String?
    static var path: String? {
        #if DEBUG
        if ProcessInfo.processInfo.environment["ROGER_CLAUDE"] == "no" { return nil }
        if let t = ProcessInfo.processInfo.environment["ROGER_CLAUDE"], t.hasPrefix("/") { return t }   // a check: a Mac without it
        #endif
        let usual = ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.npm-global/bin/claude", "\(home)/.bun/bin/claude", "\(home)/.volta/bin/claude"]
        return usual.first(where: FileManager.default.isExecutableFile) ?? fromShell
    }
    /// Installed somewhere of their own: their shell knows (asked once, at launch)
    static func look() async {
        // The shell they really use, then the Mac's
        var shells = ["/bin/zsh"]
        if let s = getpwuid(getuid())?.pointee.pw_shell { let t = String(cString: s); if t != "/bin/zsh", FileManager.default.isExecutableFile(atPath: t) { shells.insert(t, at: 0) } }
        for s in shells where path == nil {
            guard let r = try? await Run.go(s, ["-l", "-i", "-c", "command -v claude"], seconds: 8, code: false) else { continue }
            fromShell = r.components(separatedBy: "\n").map(\.trimmed).last { $0.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: $0) }
        }
    }
    enum Status: Equatable { case missing, signedOut, on(String) }
    /// Whether it's here, signed in, and with what plan
    static func status() async -> Status {
        await look()
        #if DEBUG
        if ProcessInfo.processInfo.environment["ROGER_CLAUDE"] == "out" { return .signedOut }
        #endif
        guard let claude = path else { return .missing }
        guard let out = try? await Run.go(claude, ["auth", "status", "--json"], seconds: 12, env: env(claude), code: false), let a = out.firstIndex(of: "{"), let j = try? J.parse(String(out[a...])), let on = j["loggedIn"] else { return .on("") }   // an older one doesn't say
        return on.flag ? .on((j["subscriptionType"]?.s ?? "").capitalFirst) : .signedOut
    }
    private static func env(_ claude: String) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        for k in env.keys where k.hasPrefix("CLAUDE") || k.hasPrefix("ANTHROPIC") { env[k] = nil }   // their account, whatever opened this app
        env["PATH"] = [URL(fileURLWithPath: claude).deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")
        return env
    }
    static func ask(_ prompt: String, system: String, effort: String, images: [AI.Shot], web: Bool, seconds: Double, session: (id: String, first: Bool, spent: Double)? = nil) async throws -> (text: String, spent: Double) {
        guard let claude = path else { throw Fail("Claude Code isn’t installed") }
        // Text only: no tools (but searching the web, when asked), none of their settings, nothing kept
        var args = ["-p", "--tools", web ? "WebSearch,WebFetch" : "", "--output-format", images.isEmpty ? "json" : "stream-json", "--setting-sources", "", "--model", "sonnet", "--effort", effort]
        // A video's conversation is kept, to go on with it; anything else isn't
        if let session { args += session.first ? ["--session-id", session.id] : ["--resume", session.id] } else { args.append("--no-session-persistence") }
        if web { args += ["--allowedTools", "WebSearch,WebFetch"] }
        args.append("--system-prompt=" + system)
        var input = Data(prompt.utf8)
        if !images.isEmpty {
            args += ["--input-format", "stream-json", "--verbose"]
            let message: [String: Any] = ["type": "user", "message": ["role": "user", "content": images.map(\.j) + [["type": "text", "text": prompt]]]]
            input = try JSONSerialization.data(withJSONObject: message) + Data("\n".utf8)
        }
        // An older one may not know how hard to think, or not to keep it: without that. Anything else: it has to be updated
        var out = ""
        for _ in 0..<3 {
            do { out = try await Run.go(claude, args, input: input, seconds: seconds + 10, env: env(claude), code: false, wrong: true) }
            catch let f as Fail where f.m.has("unknown option", i: true) {
                if f.m.contains("--effort"), let i = args.firstIndex(of: "--effort") { args.removeSubrange(i...(i + 1)); continue }
                if f.m.contains("--no-session-persistence"), let i = args.firstIndex(of: "--no-session-persistence") { args.remove(at: i); continue }
                throw Fail("Claude Code is too old")
            }
            break
        }
        let line = out.components(separatedBy: "\n").last { $0.contains("\"type\":\"result\"") } ?? out
        guard let j = try? J.parse(line) else { throw Fail("The AI didn’t answer") }
        let spent = Meter.add(j, spent: session?.spent ?? 0)
        let text = j["result"]?.text ?? ""
        if j["is_error"]?.flag == true { throw Fail("The AI: \(text.isEmpty ? "error" : text)") }
        return (text, spent)
    }
}
