import Foundation

/// Where everything lives: ~/Library/Application Support/Roger (ROGER_HOME in a test)
enum Home {
    /// A copy of the app to see the first time (app.roger.mac.first) has its own: never theirs
    /// and Roger Dev, the one being made, its own too
    static let name = (Bundle.main.bundleIdentifier ?? "").hasSuffix(".first") ? "Roger first time" : (Bundle.main.bundleIdentifier ?? "").hasSuffix(".dev") ? "Roger Dev" : "Roger"
    static let root: URL = ProcessInfo.processInfo.environment["ROGER_HOME"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(name)
    static let takes = root.appendingPathComponent("takes"), images = root.appendingPathComponent("images"), found = root.appendingPathComponent("found")
    /// What was removed, until the next launch: then it goes to the Trash
    static let removed = root.appendingPathComponent("removed")
    static func emptyRemoved() { for u in (try? FileManager.default.contentsOfDirectory(at: removed, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.trashItem(at: u, resultingItemURL: nil) } }
    static func prepare() { for d in [takes, images, found] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) } }
    static func picture(_ id: String) -> URL { images.appendingPathComponent(id + ".png") }
    static func small(_ id: String) -> URL { images.appendingPathComponent(id + ".jpg") }
    static func clip(_ id: String) -> URL { images.appendingPathComponent(id + ".mp4") }
}
/// What's kept between launches
struct Kept: Codable {
    var look = Look(), lang = "auto", notes: [Note] = [], nextLook: LookPatch? = nil, used: [String] = [], tips = true
    var video = "", audio = "", standard = "{}", images: [Picture] = []
    /// The last take: showing it, or polishing it when the app closed; more: a part being added to it
    var take: String? = nil, showing = false, pending = false, failed = false, length = 0.0, more: String? = nil, moreLength = 0.0, stopped: Double? = nil
    /// nil: the ones it comes with
    var shortcuts: [Shortcut]? = nil
    /// They said yes to the welcome
    var welcomed: Bool? = nil
    /// Videos recorded here, and whether they've had one changed by asking (nil: from before it was counted: not new to it)
    var recorded: Int? = nil, changed: Bool? = nil
    /// The lessons they've been shown; the videos they've exported; whether they've been asked how they'd feel without Roger
    var lessonsShown: [String]? = nil, exported: Int? = nil, askedPMF: Bool? = nil
    /// What we told them and they closed; the version there was the last time
    var closed: [String]? = nil, version: String? = nil
    /// They said once where their videos go: until then the shape is only the one it comes with
    var netSaid: Bool? = nil
    /// Places it had to look up, and their shape
    var shapes: [String: String]? = nil
    /// What was given to everybody once, later
    var gifts: [String]? = nil
    static var isNew: Bool { !FM.fileExists(atPath: file.path) }
    private static let file = Home.root.appendingPathComponent("roger.json")
    static func load() -> Kept {
        guard let d = try? Data(contentsOf: file) else { return Kept() }
        let why: String
        do { return try JSONDecoder().decode(Kept.self, from: d) } catch { why = "\(error)" }
        // It can't be read: kept apart, never written over (and what in it, said)
        try? d.write(to: file.appendingPathExtension("unreadable")); note("roger.json couldn’t be read: \(why.prefix(400))")
        return Kept()
    }
    func save() { try? JSONEncoder().encode(self).write(to: Kept.file, options: .atomic) }
}
let FM = FileManager.default
func there(_ u: URL) -> Bool { ((try? FM.attributesOfItem(atPath: u.path)[.size]) as? Int ?? 0) > 0 }
/// Takes the place of what was there
func move(_ a: URL, _ b: URL) throws { if FM.fileExists(atPath: b.path) { _ = try FM.replaceItemAt(b, withItemAt: a) } else { try FM.moveItem(at: a, to: b) } }
func write(_ t: String, _ u: URL) throws { try Data(t.utf8).write(to: u, options: .atomic) }
private let encoder: JSONEncoder = { let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]; return e }()   // the same thing, always written the same
func encoded<T: Encodable>(_ v: T) -> Data { (try? encoder.encode(v)) ?? Data() }
func isFull(_ e: Error) -> Bool { let n = e as NSError; return e.localizedDescription.has("No space|disk is full", i: true) || n.code == NSFileWriteOutOfSpaceError }
/// What happened, for whoever looks into it: ~/Library/Application Support/Roger/log.txt
func note(_ t: String) {
    let u = Home.root.appendingPathComponent("log.txt"), d = Data("\(ISO8601DateFormatter().string(from: Date())) \(t)\n".utf8)
    if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(d); try? h.close() } else { try? d.write(to: u) }
}

/// What's been done with a video, beside it: how many times it was changed, and how
struct Done: Codable {
    var source = "unknown", continued = 0, voice = 0, menu = 0, undone = 0, exports = 0, said = false
    static func of(_ d: URL) -> Done { (try? Data(contentsOf: d.appendingPathComponent("done.json"))).flatMap { try? JSONDecoder().decode(Done.self, from: $0) } ?? Done() }
    static func add(_ d: URL, _ f: (inout Done) -> Void) { var x = of(d); f(&x); try? encoded(x).write(to: d.appendingPathComponent("done.json"), options: .atomic) }
}
/// A version there was: to go back to it
struct Past: Codable { var v: String; var cut: Bool; var shot: Bool; var grew = false; var plan: String? = nil; var look: Look; var done: String; var std: String? = nil; var ask: String? = nil
    /// Asked holding Space: what they said, its sound (a file of the take's), when each word sounds, and the word where it landed
    var said: String? = nil, voice: String? = nil, words: [MakingWord]? = nil, at: Int? = nil
}
/// A take: what was recorded, and all that was decided about it
/// What was said holding Space while recording (seconds of the take): the only thing said to Roger
func toldOf(_ dir: URL) -> [Span] { (try? JSONDecoder().decode([Span].self, from: Data(contentsOf: dir.appendingPathComponent("told.json")))) ?? [] }
struct Take {
    var id: String; var dir: URL; var edit: Edit; var plan: Plan?; var look: Look; var past: [Past] = []; var shown = 0
    func file(_ n: String) -> URL { dir.appendingPathComponent(n) }
    static func dir(_ id: String) -> URL { Home.takes.appendingPathComponent(id) }
    static func load(_ id: String) -> Take? {
        let d = dir(id)
        guard there(d.appendingPathComponent("polished.mp4")), let e = try? Engine.edit(d.appendingPathComponent("edit.json")) else { return nil }
        let text = { (n: String) in try? String(contentsOf: d.appendingPathComponent(n), encoding: .utf8) }, data = { (n: String) in try? Data(contentsOf: d.appendingPathComponent(n)) }
        return Take(id: id, dir: d, edit: numbered(e), plan: text("plan.json").flatMap { try? J.parse($0) }.map { Plan(j: $0) },
                    look: data("look.json").flatMap { try? JSONDecoder().decode(Look.self, from: $0) } ?? Look(), past: data("history.json").flatMap { try? JSONDecoder().decode([Past].self, from: $0) } ?? [])
    }
    /// All that belongs together is written together
    func save() throws {
        let p = file("plan.json")
        if let plan { try write(plan.j.json, p) } else { try? FM.removeItem(at: p) }
        try encoded(look).write(to: file("look.json"), options: .atomic)
        try encoded(past).write(to: file("history.json"), options: .atomic)
    }
}
