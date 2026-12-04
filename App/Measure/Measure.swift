import AppKit
import CryptoKit
import MetricKit

/// What Roger tells of how it goes: only what's in Resources/events.json, checked here and again by the server.
/// Closed lists, numbers and codes; never what's said, seen or named. Kept on the Mac and sent in batches. Off: nothing is kept nor sent.
enum Measure {
    static let server = URL(string: "https://zpnqspsrypsgcmcjdskm.supabase.co/functions/v1/roger/")!
    private static let dir = Home.root.appendingPathComponent("measure"), lock = NSLock()
    nonisolated(unsafe) private static var queue: [[String: Any]] = [], sending = false, started = false, told: [String: Int] = [:]
    private static var queueFile: URL { dir.appendingPathComponent("queue.json") }
    private static var offFile: URL { dir.appendingPathComponent("off") }
    /// What has been sent, to be read by whoever wants to
    static var sentFile: URL { dir.appendingPathComponent("sent.txt") }

    // MARK: who, and whether it counts

    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    static let macos: String = { let v = ProcessInfo.processInfo.operatingSystemVersion; return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)" }()
    /// release: only what release.sh makes
    static let channel: String = (Bundle.main.bundleIdentifier ?? "").hasSuffix(".first") ? "first" : Bundle.main.object(forInfoDictionaryKey: "RogerChannel") as? String == "release" ? "release" : "dev"
    /// The ones who make it: a file in their home says so
    static let ours = FileManager.default.fileExists(atPath: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".roger-internal").path)
    static let test: Bool = { let e = ProcessInfo.processInfo.environment; return e["ROGER_HOME"] != nil || e["ROGER_SCRIPT"] != nil }()
    /// By chance, next to their data: not the Mac's
    static let install: String = {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = dir.appendingPathComponent("id")
        if let t = try? String(contentsOf: f, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), UUID(uuidString: t) != nil { return t.lowercased() }
        let new = UUID().uuidString.lowercased(); try? Data(new.utf8).write(to: f, options: .atomic)
        return new
    }()
    static var on: Bool {
        get { !FileManager.default.fileExists(atPath: offFile.path) }
        set {
            guard newValue != on else { return }
            if newValue { try? FileManager.default.removeItem(at: offFile) } else { try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); try? Data().write(to: offFile); locked { queue = [] }; save() }
            if newValue { track("sharing", ["on": true]) }
        }
    }
    /// A take, so its steps go together: never its name nor its date
    static func id(_ take: String) -> String { hash("take:\(install):\(take)", 16) }
    /// This Mac's videos told so far, and the next one's number (1 for the first): kept beside the id
    static func nextJourney() -> Int {
        let f = dir.appendingPathComponent("journeys"), n = ((try? String(contentsOf: f, encoding: .utf8)).flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0) + 1
        try? String(n).write(to: f, atomically: true, encoding: .utf8); return n
    }
    static func fresh() -> String { String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(16)) }
    static func hash(_ t: String, _ n: Int) -> String { String(SHA256.hash(data: Data(t.utf8)).map { String(format: "%02x", $0) }.joined().prefix(n)) }
    /// Which instructions it had: to know whether a change of them mended it
    static let promptId: String = hash(prompt("assembler"), 8)

    // MARK: the plan

    private struct Field { let type: String, list: Set<String>?, pattern: NSRegularExpression?, min: Int, max: Int, required: Bool }
    private static let plan: (common: [String: Field], events: [String: [String: Field]]) = {
        guard let u = Bundle.main.url(forResource: "events", withExtension: "json"), let d = try? Data(contentsOf: u), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return ([:], [:]) }
        let lists = j["enums"] as? [String: [String]] ?? [:]
        func fields(_ o: Any?) -> [String: Field] {
            ((o as? [String: [String: Any]]) ?? [:]).mapValues { f in
                let l = (f["enum"] as? [String]) ?? (f["enum"] as? String).flatMap { lists[$0] }
                return Field(type: f["type"] as? String ?? "", list: l.map(Set.init), pattern: (f["pattern"] as? String).flatMap { try? NSRegularExpression(pattern: $0) }, min: f["min"] as? Int ?? 0, max: f["max"] as? Int ?? 0, required: f["required"] as? Bool ?? false)
            }
        }
        return (fields(j["common"]), (j["events"] as? [String: Any] ?? [:]).mapValues(fields))
    }()
    static let kinds: Set<String> = plan.events["ask_finished"]?["kind"]?.list ?? []
    /// What it can't do yet, as Claude may name it
    static let places: [String] = (plan.events["place_wanted"]?["net"]?.list ?? []).sorted()
    static func wanted(_ net: String, _ when: String, _ take: String?) { track("place_wanted", ["net": places.contains(net) ? net : "other", "can": FORMATS[["instagram_feed": "instagram", "instagram_stories": "stories"][net] ?? net] != nil, "when": when].merging(take.map { ["take_id": id($0)] } ?? [:]) { $1 }) }
    static let lacks: [String] = (plan.events["missing"]?["what"]?.list ?? []).sorted()
    private static func fits(_ spec: [String: Field], _ o: [String: Any], but: Set<String> = []) -> String? {
        for k in o.keys where spec[k] == nil && !but.contains(k) { return "unknown \(k)" }
        for (k, f) in spec {
            guard let v = o[k] else { if f.required { return "no \(k)" }; continue }
            switch f.type {
            case "bool": if !(v is Bool) { return k }
            case "int": guard let i = v as? Int, i >= f.min, i <= f.max else { return k }
            default:
                guard let s = v as? String else { return k }
                if let l = f.list { if !l.contains(s) { return k } } else if let p = f.pattern { if p.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) == nil { return k } } else { return k }
            }
        }
        return nil
    }

    // MARK: telling it

    /// Which Claude Roger is used with: free (Roger's free credits), starter, key (their own), code (Debug), none. Each event carries it
    nonisolated(unsafe) static var way = "none"
    static func track(_ name: String, _ props: [String: Any] = [:]) {
        guard on else { return }
        let now = Date(), iso = ISO8601DateFormatter(), day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX"); day.dateFormat = "yyyy-MM-dd"
        let row: [String: Any] = ["event_id": UUID().uuidString.lowercased(), "name": name, "ts": iso.string(from: now), "local_day": day.string(from: now), "install_id": install, "app_version": version, "os_version": macos,
                                  "channel": channel, "internal": ours, "is_test": test, "engine": way, "props": props]
        let wrong = plan.events[name].map { fits($0, props) ?? fits(plan.common, row, but: ["name", "props"]) } ?? "no such event"
        #if DEBUG
        line(row, to: dir.appendingPathComponent("live.txt"), wrong.map { "NOT IN THE PLAN: \($0) " } ?? "")
        #endif
        if wrong != nil { return }
        let n = locked { () -> Int in queue.append(row); if queue.count > 2000 { queue.removeFirst(queue.count - 2000) }; return queue.count }
        save()
        if n >= 20 { send() }
    }
    static func locked<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }
    private static func save() { locked { try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); if let d = try? JSONSerialization.data(withJSONObject: queue) { try? d.write(to: queueFile, options: .atomic) } } }
    private static func line(_ o: [String: Any], to u: URL, _ before: String = "") {
        guard let d = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]) else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let t = Data(before.utf8) + d + Data("\n".utf8)
        if let h = try? FileHandle(forWritingTo: u) { if h.seekToEndOfFile() > 2_000_000 { try? h.truncate(atOffset: 0) }; h.write(t); try? h.close() } else { try? t.write(to: u) }
    }
    /// Tests, and builds of their own, stay here unless they're asked to
    static var mute: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.environment["ROGER_SEND"] == nil
        #else
        return test && ProcessInfo.processInfo.environment["ROGER_SEND"] == nil
        #endif
    }
    static func post(_ path: String, _ body: [String: Any], done: @escaping @Sendable (Int, [String: Any]) -> Void) {
        // What someone writes to the team goes even from test builds (marked internal); what's counted doesn't
        guard !mute || path == "feedback", let d = try? JSONSerialization.data(withJSONObject: body) else { done(0, [:]); return }
        var r = URLRequest(url: server.appendingPathComponent(path), timeoutInterval: 30)
        r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.httpBody = d
        net.dataTask(with: r) { d, r, _ in done((r as? HTTPURLResponse)?.statusCode ?? 0, d.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]) }.resume()
    }
    private static let net: URLSession = { let c = URLSessionConfiguration.ephemeral; c.httpShouldSetCookies = false; c.httpCookieStorage = nil; return URLSession(configuration: c) }()
    static func send() {
        guard !mute else { return }
        let batch = locked { () -> [[String: Any]] in if sending || queue.isEmpty { return [] }; sending = true; return Array(queue.prefix(200)) }
        if batch.isEmpty { return }
        post("ingest", ["events": batch]) { code, _ in
            // Taken, or never will be: out. Anything else is tried again later
            let out = code == 200 || code == 400 || code == 413, ids = Set(batch.compactMap { $0["event_id"] as? String })
            if out { locked { queue.removeAll { ids.contains($0["event_id"] as? String ?? "") } }; save() }
            if code == 200 { for b in batch { line(b, to: sentFile) } }
            let more = locked { () -> Bool in sending = false; return out && queue.count > 0 }
            if more { send() }
        }
    }

    // MARK: what goes wrong

    /// The reason, of a closed list: never the words of the error, which may carry theirs
    static func why(_ e: Error) -> String {
        if e is CancellationError { return "cancelled" }
        if isFull(e) { return "disk_full" }
        let t = e.localizedDescription
        for (w, p) in [("too_long", "too long: an hour"), ("removed_almost_all", "removed almost everything"), ("outside_take", "outside the take"), ("repeated_span", "repeated span"), ("unclear_piece", "unclear|which piece|no such"), ("nothing_left", "nothing would be left|nothing left"),
                       ("unreadable_answer", "unreadable|JSON|no spans"), ("old_claude", "too old"), ("no_claude", "isn’t installed|no AI"), ("signed_out", "signed_out|log ?in|sign(ed)? in|authenticat|oauth|credential"), ("free_try", "free_"), ("stalled", "stopped moving on"), ("timeout", "took too long|timed out"),
                       ("no_answer", "didn’t answer"), ("offline", "offline|network|internet|connection"), ("killed", "^engine$"), ("off_screen", "off screen"), ("not_found", "not found|no such file")] where t.has(p, i: true) { return w }
        return AI.outOfUsage(t) ? "out_of_usage" : "other"
    }
    static func problem(_ place: String, _ e: Error, recovered: Bool = true, kind: String = "failed") {
        let w = why(e), n = e as NSError
        problem(place, w, recovered: recovered, kind: kind, code: e is Fail ? nil : "\(n.domain).\(n.code)")
    }
    static func problem(_ place: String, _ why: String, recovered: Bool = true, kind: String = "failed", code: String? = nil, more: [String: Any] = [:]) {
        if why == "cancelled" { return }
        var p: [String: Any] = ["place": place, "why": why, "kind": kind, "recovered": recovered]
        if let c = code?.sub("[^A-Za-z0-9._-]", "").upTo(60), !c.isEmpty { p["code"] = c }
        let sign = hash("\(place)|\(why)|\(kind)|\(p["code"] ?? "")", 16)
        p["signature"] = sign; p["prompt"] = promptId
        // The same one many times is the same one: five a day are enough to see it
        let day = Int(Date().timeIntervalSince1970 / 86400), n = locked { () -> Int in told["\(day)\(sign)", default: 0] += 1; return told["\(day)\(sign)"]! }
        if n <= 5 { track("problem", p.merging(more) { $1 }) }
    }

    // MARK: what it can't do

    /// Told to Claude after its instructions: what to say of what's asked and isn't possible
    static var lacksText: String { "\n\nWHAT THIS APP CAN'T DO. Only if they ask for something this app can’t do, add one more field to your JSON object: \"missing\":[{\"what\":\"\",\"part\":false}], with what one of these: \(lacks.joined(separator: ", ")); part true if the rest of what they asked for is done. One for each thing asked. It isn’t missing if you don’t understand it, can’t find it, it can be done, or it’s your own idea. If nothing is missing, leave the field out. Everything else is answered as always.\n\nWHERE THEY'LL POST IT. Only if they tell you which network or site this video (or their videos) is for, also add \"network\":\"\", with one of these: \(places.joined(separator: ", ")). Telling the audience isn’t telling you." }
    /// Tells them; gives back whether there's one that isn't in the list
    @discardableResult
    static func missing(_ a: J, _ when: String, _ take: String? = nil) -> (any: Bool, other: Bool) {
        let all = (a["missing"]?.a ?? []).compactMap { x -> (String, Bool)? in let w = x["what"]?.s ?? ""; return w.isEmpty ? nil : (lacks.contains(w) ? w : "other", x["part"]?.flag ?? false) }
        if let r = a["network"]?.s, !r.isEmpty { wanted(r, when, take) }
        for (w, part) in all.prefix(6) { track("missing", ["what": w, "part": part, "when": when]) }
        return (!all.isEmpty, all.contains { $0.0 == "other" })
    }

    // MARK: coming and going

    /// The website names each download Roger-<id>.dmg (web/visit.js), a random id that says nothing of who: at the first
    /// launch the disk image it came in is usually still open, and its file's name says which visit it was. Opened from
    /// elsewhere (copied, the disk image closed already): nil, and where it came from stays unknown
    static func downloadId() -> String? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil"); p.arguments = ["info", "-plist"]; p.standardOutput = out; p.standardError = Pipe()
        guard (try? p.run()) != nil else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        guard let o = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any], let images = o["images"] as? [[String: Any]] else { return nil }
        // "Roger-k7f3q9a2bc.dmg", or "Roger-k7f3q9a2bc (1).dmg" when the browser had one already
        let re = try! NSRegularExpression(pattern: "(?:^|/)Roger-([a-z0-9]{6,16})(?: \\(\\d+\\))?\\.dmg$")
        for i in images {
            guard let path = i["image-path"] as? String, let m = re.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)), let g = Range(m.range(at: 1), in: path) else { continue }
            return String(path[g])
        }
        return nil
    }

    private static var running: URL { dir.appendingPathComponent("running.txt") }
    /// What was going on, in case it never gets to say goodbye
    static func phase(_ t: String) { try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); try? Data("\(version)\n\(t)".utf8).write(to: running) }
    static func start(new: Bool, was: String?) {
        guard !started else { return }
        started = true
        if let d = try? Data(contentsOf: queueFile), let q = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] { locked { queue = q + queue } }
        // A new install says which download brought it (rogerflow.com names each one Roger-<id>.dmg): asked off the main
        // thread, the disk images' list takes a moment
        if new { DispatchQueue.global().async { let id = downloadId(); DispatchQueue.main.async { track("app_installed", id.map { ["download_id": $0] } ?? [:]) } } }
        else if let was, was != version { track("app_updated", ["from": was]) }
        // It closed without closing: a crash, a forced quit, the Mac going off
        if let t = try? String(contentsOf: running, encoding: .utf8).components(separatedBy: "\n"), t.count > 1 { problem("app", "other", recovered: false, kind: t[1].hasPrefix("hang ") ? "hang" : "unclean_exit", code: t[1].sub("^hang ", "")) }
        phase("open")
        MXMetricManager.shared.add(Crashes.shared)
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in send() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { send() }
        watch()
    }
    static func bye() { try? FileManager.default.removeItem(at: running) }
    /// The app not answering for four seconds: one, told when it comes back (or the next time, if it never did)
    private static func watch() {
        nonisolated(unsafe) var alive = ProcessInfo.processInfo.systemUptime, since: Double?, phase0 = "", front = false
        Thread.detachNewThread {
            while true {
                DispatchQueue.main.async { MainActor.assumeIsolated { let f = NSApp.isActive || test; locked { alive = ProcessInfo.processInfo.systemUptime; front = f } } }
                Thread.sleep(forTimeInterval: 1)
                let now = ProcessInfo.processInfo.systemUptime, last = locked { alive }
                // Behind other apps macOS puts it to sleep: that isn't being stuck
                if now - last > 4, since == nil, locked({ front }) { since = last; phase0 = (try? String(contentsOf: running, encoding: .utf8).components(separatedBy: "\n").last) ?? ""; phase("hang \(phase0)") }
                if now - last < 2, let s = since { since = nil; phase(phase0); problem("app", "timeout", kind: "hang", code: phase0, more: ["seconds": min(86400, Int(now - s))]) }
            }
        }
    }
}
/// Crashes, as macOS tells of them the next day: where in the app, never what was in it
private final class Crashes: NSObject, MXMetricManagerSubscriber {
    static let shared = Crashes()
    func didReceive(_ all: [MXDiagnosticPayload]) {
        for c in all.flatMap({ $0.crashDiagnostics ?? [] }) {
            let code = "\(c.exceptionType?.intValue ?? 0).\(c.signal?.intValue ?? 0)", v = c.applicationVersion
            var stack: [String] = []
            func walk(_ f: [String: Any]) { if stack.count < 24 { stack.append("\((f["binaryName"] as? String ?? "x").sub("[^A-Za-z0-9._-]", ""))+\(f["offsetIntoBinaryTextSegment"] as? Int ?? 0)"); for s in f["subFrames"] as? [[String: Any]] ?? [] { walk(s) } } }
            if let j = try? JSONSerialization.jsonObject(with: c.callStackTree.jsonRepresentation()) as? [String: Any], let s = (j["callStacks"] as? [[String: Any]])?.first(where: { $0["threadAttributed"] as? Bool == true }) { for f in s["callStackRootFrames"] as? [[String: Any]] ?? [] { walk(f) } }
            Measure.problem("app", "other", recovered: false, kind: "crash", code: "\(code)-\(v)-\(Measure.hash(stack.prefix(4).joined(), 8))", more: stack.isEmpty ? [:] : ["stack": stack.joined(separator: ";").upTo(1500)])
        }
    }
}
/// What Claude has spent so far: what's between two looks is what a thing took
enum Meter {
    nonisolated(unsafe) private static var t = (i: 0, o: 0, d: 0.0)
    /// In a conversation that goes on (--resume), Claude Code says what all of it has cost so far: only what's new counts. spent: what it had cost before
    @discardableResult
    static func add(_ j: J, spent: Double = 0) -> Double {
        let u = j["usage"], total = j["total_cost_usd"]?.n ?? 0
        Measure.locked { t.i += ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"].reduce(0) { $0 + (u?[$1]?.int ?? 0) }; t.o += u?["output_tokens"]?.int ?? 0; t.d += max(0, total - spent) }
        return total
    }
    /// Through the API: what a call counted and cost
    static func add(tokensIn i: Int, out o: Int, usd: Double) { Measure.locked { t.i += i; t.o += o; t.d += usd } }
    static var now: (i: Int, o: Int, d: Double) { Measure.locked { t } }
    static func since(_ a: (i: Int, o: Int, d: Double)) -> [String: Any] { let b = now; return ["tokens_in": max(0, b.i - a.i), "tokens_out": max(0, b.o - a.o), "microdollars": max(0, Int(((b.d - a.d) * 1_000_000).rounded()))] }
}
func span(_ a: Date, _ b: Date = Date()) -> Int { max(0, min(86400, Int(b.timeIntervalSince(a).rounded()))) }
func lengthOf(_ s: Double) -> String { s < 10 ? "0-10s" : s < 30 ? "10-30s" : s < 60 ? "30-60s" : s < 180 ? "1-3m" : s < 600 ? "3-10m" : "10m+" }
