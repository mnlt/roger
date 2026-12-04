import AppKit
import AVFoundation
import NaturalLanguage
import SwiftUI

/// All the app does, and where it is: the camera, recording, working on a take, or its result.
@MainActor @Observable final class Studio {
    static let shared = Studio()
    var importing = false
    /// Why Claude couldn't edit it
    @ObservationIgnored var why = ""
    /// The name the last one kept got
    @ObservationIgnored var kept0 = ""
    /// A place it doesn't know: its shape, looked up once
    @ObservationIgnored var noShape = ""
    /// What comes after a change, once it's done
    @ObservationIgnored var then: (() -> Void)?
    @ObservationIgnored var appAsks: (keep: String?, shortcuts: J?, reuse: String?)?
    enum State { case camera, recording, working, result }
    struct Told { var icon: String; var text: String; var act: String? = nil; var then: (() -> Void)? = nil }
    struct Message { var title: String; var text: String; var act: String; var then: () -> Void; var other: String? = nil; var otherwise: (() -> Void)? = nil }
    /// A part being recorded: between pauses, each stretch is a file of its own
    final class Session { let id: String, dir: URL, onto: Take?; var told: [Span] = [], from: Double?, warned = false; var parts = 0, done = 0.0, paused = false, opening = false, ending = false, begun: Date?; var closing: Task<Void, Never>?, failed: Error?
        init(_ id: String, _ dir: URL, _ onto: Take?) { self.id = id; self.dir = dir; self.onto = onto }
        var elapsed: Double { done + (begun.map { -$0.timeIntervalSinceNow } ?? 0) } }
    final class Holding { var open = false, text = "", off = false, ended = false, playing = false, since = Date(), held = 0.0, clock = CMClockGetTime(CMClockGetHostTimeClock()).seconds, film: URL?; let from: State, take: String?; var here: Int?; let ear = Listener(); init(_ s: State, _ t: String?) { from = s; take = t } }
    /// quiet: from the menu, done behind: nothing on screen waits for it
    /// Steps back kept as whole videos (the others are made again when undone)
    static let keptWhole = 3
    final class Busy { var text: String; var quiet = false; var pct = 0.0; var task: Task<Void, Never>?; init(_ t: String) { text = t } }

    var state = State.camera { didSet { if state != oldValue { Measure.phase("\(state)"); if state != .result { still(nil) }; hintAt = 0; hintFrom = Date() } } }
    var kept = Kept.load() { didSet { saveLater() } }
    var take: Take? { didSet { AI.here = take?.dir } }
    var scene: Scene?
    var working = ""
    var told: Told?
    var message: Message?
    var session: Session?
    var holding: Holding?
    var busy: Busy?
    /// Something the menu has to wait for
    var occupied: Bool { exporting || holding != nil || (busy.map { !$0.quiet } ?? false) }
    var asked = Obj()   // of the captions, from the menu, not done yet
    @ObservationIgnored var output: AVPlayerItemVideoOutput?
    /// The frame there was, under the video while another one comes: never black
    @ObservationIgnored var still: (CGImage?) -> Void = { _ in }
    var original = false
    var exporting = false
    var exported = 0.0
    var adding = false
    var cameraReady = false
    var cameraError = false
    var level = 0.0
    var tick = 0
    var awaited: [String] = []
    var looking = Set<String>()
    var playing = false
    var flash = 0
    var videoNames: [String] = []
    var audioNames: [String] = []
    var hintAt = 0
    var job: Task<Void, Never>?
    var menuOpen = false { didSet { if menuOpen { trayOpen = false; told = nil; devicesChanged() } else { picking = nil } } }
    /// The card with their images, as the others
    var trayOpen = false { didSet { if trayOpen != oldValue { untell(); if trayOpen { menuOpen = false; libraryOpen = false; shortcutsOpen = false; usageOpen = false; player.pause(); playing = false } else { resume() } } } }
    /// The card with their videos, over the one there is
    var libraryOpen = false { didSet { if libraryOpen != oldValue { saveName(); untell(); libraryPast = []; if libraryOpen { menuOpen = false; trayOpen = false; shortcutsOpen = false; usageOpen = false; player.pause(); playing = false; readLibrary() } else { resume() } } } }
    var library: [Entry]?
    /// The title being written, and what it says so far
    var renaming: String?
    var draft = ""
    @ObservationIgnored var libraryPast: [() -> Void] = []
    var cardOpen: Bool { shortcutsOpen || libraryOpen || usageOpen || languageOpen || askOpen || pmfOpen || trayOpen || makingOpen || writing != nil || Notices.shared.reading != nil }
    /// The making of this video: its card, and how it's going
    var makingOpen = false { didSet { if makingOpen != oldValue { untell(); if makingOpen { menuOpen = false; trayOpen = false; shortcutsOpen = false; libraryOpen = false; usageOpen = false; player.pause(); playing = false } else { resume() } } } }
    var making: Making = .none
    @ObservationIgnored var makingTask: Task<Void, Never>?
    /// The making of, measured: which videos offered it (once each), how far it was watched each time it was opened, who shared it
    @ObservationIgnored var makingSeen = Set<String>()
    /// The video whose journey is counted, as it's counted; and the one being polished
    @ObservationIgnored var journeyNow: (id: String, j: Journey)?
    @ObservationIgnored var journeyTicks = 0
    @ObservationIgnored var polishing: String?
    @ObservationIgnored var makingWatchedAt = Set<Int>()
    @ObservationIgnored var makingSharer: MakingSharer?
    /// What they're writing to us
    struct Writing { var kind = "feedback", ask: String? = nil, text = "", email = "", sending = false, failed = false }
    var writing: Writing?
    func feedback(_ kind: String = "feedback", _ text: String = "", ask: String? = nil) { untell(); menuOpen = false; writing = Writing(kind: kind, ask: ask, text: text); hush() }
    func endWriting() { writing = nil; unhush() }
    func sendWriting() {
        guard var w = writing, !w.sending, !w.text.trimmed.isEmpty else { return }
        w.sending = true; w.failed = false; writing = w
        var b: [String: Any] = ["kind": w.kind, "text": w.text.trimmed.upTo(5000), "app_version": Measure.version, "os_version": Measure.macos, "internal": Measure.ours || Measure.channel != "release", "context": w.ask.map { ["ask_id": $0] } ?? (w.kind == "missing" ? ["what": "other"] : [:])]
        if !w.email.trimmed.isEmpty { b["email"] = w.email.trimmed }
        if Measure.on { b["install_id"] = Measure.install }
        let kind = w.kind
        Measure.post("feedback", b) { code, _ in DispatchQueue.main.async { MainActor.assumeIsolated {
            if code == 200 { Measure.track("told_us", ["kind": kind]); self.endWriting(); self.tell("checkmark", "Sent · Thank you") } else { self.writing?.sending = false; self.writing?.failed = true }
        } } }
    }
    /// A card over the video: it waits, and goes on if it was going
    func hush() { menuOpen = false; trayOpen = false; player.pause(); playing = false }
    func unhush() { resume() }

    // MARK: how it goes, to be counted

    struct Asking { let id = Measure.fresh(), from = Date(), spent = Meter.now; let when: String, take: String?; var kind = "other", by = "claude", said = "", voice: String? = nil, words: [MakingWord] = []; init(when w: String, take t: String?) { when = w; take = t } }
    @ObservationIgnored var asking: Asking?
    @ObservationIgnored var lack = (any: false, other: false)
    @ObservationIgnored var heard: [(kind: String, result: String)] = []
    @ObservationIgnored var retries = 0
    @ObservationIgnored var seenTo: [String: Int] = [:]
    @ObservationIgnored var day = ""
    func asked(_ result: String, _ why: String = "none") {
        guard let a = asking else { return }
        if result == "done", state == .result, kept.changed == false { kept.changed = true }
        // What's been said about this video, and what came of it: the next one is understood with it
        // What came of it, when it isn't what it answered: it knows with the next thing asked of this video
        if let id = a.take ?? take?.id, !a.said.isEmpty, result != "done" {
            let came = told.map { $0.text } ?? ""
            AI.Talk(Take.dir(id)).note("«\(a.said.upTo(200))»: \(result == "partly" ? "it was done in part" : "it wasn't done")\(came.isEmpty ? "" : " (\(came.upTo(120)))")")
        }
        asking = nil
        journeyAsked(a.take, a.when)
        var p: [String: Any] = ["ask_id": a.id, "when": a.when, "kind": Studio.kindOf(a.kind), "by": a.by, "result": result, "why": why, "seconds": span(a.from)]
        if let t = a.take { p["take_id"] = Measure.id(t) }
        Measure.track("ask_finished", p.merging(Meter.since(a.spent)) { $1 })
    }
    static func kindOf(_ k: String) -> String { let k = ["close": "zoom", "return": "zoom", "other": "other", "gap": "silences", "move": "move", "hush": "silences", "unhush": "silences"][k] ?? k; return Measure.kinds.contains(k) ? k : "other" }
    /// Each thing asked while recording, and what came of it
    func orders(_ asks: [(from: Int, to: Int, kind: String)], _ p: Plan) -> [(kind: String, result: String)] {
        asks.map { o in
            let f = o.from, t = o.to, k = o.kind, d = p.doubts.first { $0.from <= t && $0.to >= f }
            return (Studio.kindOf(k), d.map { d in d.from > f || d.to < t ? "partly" : d.why.has("can.?t do|don.?t know how|not possible", i: true) ? "cannot" : "unsure" } ?? (!p.missed.isEmpty && ["image", "layout", "place"].contains(k) ? "not_found" : "done"))
        }
    }
    /// What the video is like: what it was made of, never what it says
    @ObservationIgnored var factsAt = ""
    /// Changed since it was last told, and left
    func leaving() { if state == .result, let t = take { let d = Done.of(t.dir); if d.voice + d.menu + d.undone > 0, factsAt != "\(t.id) \(d.voice + d.menu + d.undone)" { facts("left") } } }
    func facts(_ at: String) {
        guard let t = take, let s = scene else { return }
        let e = t.edit, p = t.plan ?? Plan(), d = Done.of(t.dir), m = p.layout
        let shown = Set(s.keys.flatMap { $0.pics.map(\.id) }), web = shown.filter { id in images.first { $0.id == id }?.from != nil }.count
        func differs<T: Equatable>(_ v: [T]) -> Int { zip(v, v.dropFirst()).filter { $0 != $1 }.count }
        let pieces = Set(m.base.keys + m.changes.map(\.piece)), lists = listTimes(e, p), caps = stateAt(p, [], 0, []).caps, place = caps.s("place")
        let since = ((Double(t.id.dropFirst()) ?? 0) / 1000), mins = since > 0 ? (Date().timeIntervalSince1970 - since) / 60 : 0
        var o: [String: Any] = ["take_id": Measure.id(t.id), "at": at]
        o["s_raw"] = max(0, min(86400, Int(e.duration.rounded()))); o["s_final"] = max(0, min(86400, Int(e.out.rounded())))
        o["net"] = FORMATS[t.look.net] == nil ? "linkedin" : t.look.net
        o["net_by"] = d.said ? "said" : kept.netSaid == true ? "kept" : "default"
        o["source"] = ["camera", "import"].contains(d.source) ? d.source : "unknown"; o["continued"] = d.continued
        o["language"] = ["es", "en"].contains(e.language) ? e.language : "other"; o["words"] = e.words.count
        o["cuts"] = max(0, e.segments.count - 1); o["moved"] = zip(p.order, p.order.dropFirst()).filter { $0 > $1 }.count; o["asks"] = p.asides
        o["images"] = shown.count; o["images_web"] = web; o["images_own"] = shown.count - web
        o["image_moments"] = m.changes.filter { shown.contains($0.piece) && $0.props["seen"] != .bool(false) }.count
        o["texts"] = pieces.filter { $0.hasPrefix("text:") }.count; o["lists"] = lists.count; o["list_points"] = lists.reduce(0) { $0 + $1.items.count }
        o["zooms"] = zoomMoments(e.words).filter(\.zoom).count; o["camera_places"] = differs(s.keys.map { $0.cam.map { ($0 / 4).rounded() } }); o["screens"] = differs(s.keys.map(\.back))
        o["captions"] = !t.look.off; o["caption_place"] = place == "top" ? "top" : ["high", "center", "low"].contains(place) ? "center" : "bottom"; o["caption_color_changed"] = t.look.text != Look().text || t.look.back != Look().back
        o["edits"] = d.voice + d.menu; o["edits_voice"] = d.voice; o["edits_menu"] = d.menu; o["undone"] = d.undone; o["exports"] = d.exports
        o["minutes_since"] = max(0, min(10_000_000, Int(mins)))
        // The looks it was given: which filter, how many transitions, how the zooms go, how the captions are set, what's said twice
        let spec = s.spec, none = GradeLook.plain.rawValue
        let looks: [String] = (spec.grades ?? []).map(\.look).filter { !$0.isEmpty && $0 != none }
        o["filter"] = looks.first ?? none; o["filter_moments"] = looks.count; o["transitions"] = spec.fades?.count ?? 0
        // The zooms' style: the one most of them have
        let styles: [String] = s.closes.map { $0.n.style ?? ZoomStyle.normal.rawValue }
        var times: [String: Int] = [:]; for x in styles { times[x, default: 0] += 1 }
        o["zoom_style"] = styles.max { times[$0]! < times[$1]! } ?? ZoomStyle.normal.rawValue
        o["zoom_styles"] = Set(styles).count
        o["caption_letter_changed"] = !["", Catalog.letters.first?.name ?? ""].contains(caps.s("font")); o["caption_edge"] = !["", "none"].contains(caps.s("outline"))
        o["copies"] = p.copies.count
        factsAt = "\(t.id) \(d.voice + d.menu + d.undone)"
        Measure.track("video", o)
    }
    func logged(_ t: String) { if t.hasPrefix("montage:") { Measure.problem("montage", Fail(t), kind: "refused") }; note(t) }
    func watching() {
        if state == .result, playing, !original, let id = take?.id, long > 0 {
            let p = Int(now / long * 100)
            for m in [25, 50, 90] where p >= m && (seenTo[id] ?? 0) < m { seenTo[id] = m; Measure.track("watched", ["take_id": Measure.id(id), "percent": m]) }
        }
        if claude != nil { today() }
    }
    /// Once a day, how things are
    func today() {
        let d = Calendar.current.startOfDay(for: Date()).description
        if d == day { return }
        day = d
        let plan: String = { if case .on(let p)? = claude { let l = p.lowercased(); return l.isEmpty ? "none" : ["pro", "max", "team", "enterprise", "free"].contains(l) ? l : "other" }; return "none" }()
        var size = 0; sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0); var c = [CChar](repeating: 0, count: max(1, size)); sysctlbyname("machdep.cpu.brand_string", &c, &size, nil, 0)
        Measure.track("day", ["claude": claude == .missing ? "missing" : claude == .signedOut ? "signed_out" : claude == nil ? "unknown" : "on", "plan": plan, "lang": ["es", "en"].contains(kept.lang) ? kept.lang : "auto", "takes": ((try? FM.contentsOfDirectory(atPath: Home.takes.path)) ?? []).filter { $0.hasPrefix("t") }.count, "images": images.count, "shortcuts": shortcuts.count, "tips": kept.tips, "memory_gb": Int(ProcessInfo.processInfo.physicalMemory >> 30), "chip": String(cString: c).sub("[^A-Za-z0-9 ]", "").upTo(40)])
    }
    /// The card that says which Claude it uses
    /// Which language they speak, chosen in its card; asked: the take that wasn't understood, made again when they choose
    var languageOpen = false { didSet { if languageOpen != oldValue { untell(); if languageOpen { menuOpen = false; trayOpen = false; shortcutsOpen = false; libraryOpen = false; usageOpen = false; player.pause(); playing = false } else { languageAsked = nil; resume() } } } }
    var languageAsked: (id: String, length: Double)?
    /// The product-market fit question (Sean Ellis): once, after their third exported video
    var pmfOpen = false { didSet { if pmfOpen != oldValue { untell(); if pmfOpen { menuOpen = false; player.pause(); playing = false } else { resume() } } } }
    func answerPMF(_ a: String) {
        kept.askedPMF = true; pmfOpen = false
        Measure.track("pmf", ["answer": a, "videos": kept.exported ?? 0])
        if a != "skipped" { tell("heart", "Thank you", ms: 3000) }
    }
    /// Everything that can be asked, by sections
    var askOpen = false { didSet { if askOpen != oldValue { untell(); if askOpen { menuOpen = false; trayOpen = false; shortcutsOpen = false; libraryOpen = false; usageOpen = false; languageOpen = false; player.pause(); playing = false } else { resume() } } } }
    var usageOpen = false { didSet { if usageOpen != oldValue { untell(); if usageOpen { menuOpen = false; trayOpen = false; shortcutsOpen = false; libraryOpen = false; player.pause(); playing = false; checkClaude() } else { resume() } } } }
    var claude: ClaudeCode.Status?
    /// The first time: who he is, and the only thing to say yes to
    var welcome = false
    /// Until when "Roger that!" is said, after recording
    var rogerThat = Date.distantPast
    var starting = false
    func start() {
        guard welcome, !starting else { return }
        starting = true
        let from = Date()
        Measure.track("setup_step", ["step": "start", "ok": true, "why": "none", "seconds": 0])
        prepareEars()
        Task {
            // Both at once: never in the middle of a recording
            for (k, kind) in [("camera", AVMediaType.video), ("mic", .audio)] { let ok = await Camera.allowed(kind); Measure.track("setup_step", ["step": k, "ok": ok, "why": ok ? "none" : "permission", "seconds": span(from)]) }
            Measure.track("setup_step", ["step": "claude", "ok": claude.map { if case .on = $0 { true } else { false } } ?? false, "why": claude == .missing ? "no_claude" : claude == .signedOut ? "signed_out" : "none", "seconds": span(from)])
            starting = false; welcome = false; kept.welcomed = true
            devicesChanged(); openCamera(); warnClaude()
        }
    }
    func warnClaude() {
        guard message == nil, state == .camera || state == .result else { return }
        // No Claude yet: the way in (the free credits, or their own key)
        if AI.brain == .none { tell("sparkles", "Try Roger free: 50 credits", act: "Start", ms: 0) { self.usageOpen = true }; return }
        guard AI.brain == .code else { return }
        if claude == .missing { tell("exclamationmark.circle", "I need Claude Code to edit", act: "Set up", ms: 0) { self.usageOpen = true } }
        if claude == .signedOut { tell("exclamationmark.circle", "Claude Code isn’t signed in", act: "Set up", ms: 0) { self.usageOpen = true } }
    }
    /// With Roger's Claude: may a new video start (said before it's recorded, never after: nothing is spent)
    func freeAllows() -> Bool {
        let a = Access.shared
        guard a.brain == .roger, a.mine != nil else { return true }
        if a.paid { if (a.creditsLeft ?? 0) < 1 { Measure.track("limit", ["why": "credits", "when": "record"]); tell("exclamationmark.circle", "This month’s credits are used: they’re back on \(a.creditsBack)", ms: 8000); return false }; return true }
        guard let state = a.freeState else { return true }
        if state != "active" { Measure.track("limit", ["why": state == "over" ? "free_used" : "free_empty", "when": "record"]); tell("exclamationmark.circle", state == "over" ? "Your free credits are used" : Access.wayOn, act: "Get Starter", ms: 0) { a.buy(from: "limit") }; return false }
        return true
    }
    /// The voice models, brought once in the background. How much, of 1; nil: they're here
    @ObservationIgnored var ears: Task<Void, Error>?
    var earsAt: Double?
    func prepareEars() {
        guard ears == nil else { return }
        earsAt = 0
        ears = Task {
            let from = Date()
            do { try await Engine.ears { p in Task { @MainActor in if self.earsAt != nil { self.earsAt = p } } }; earsAt = nil; if -from.timeIntervalSinceNow > 2 { Measure.track("setup_step", ["step": "ears", "ok": true, "why": "none", "seconds": span(from)]) } }
            catch { earsAt = nil; ears = nil; Measure.track("setup_step", ["step": "ears", "ok": false, "why": Measure.why(error), "seconds": span(from)]); Measure.problem("ears", error, recovered: false); note("voice models: \(error.localizedDescription)"); throw error }
        }
    }
    /// Never against the clock: the first time they may take a while
    func earsReady() async throws {
        prepareEars()
        guard let e = ears else { return }
        let w = Task { while !Task.isCancelled { if let p = earsAt { working = "Getting my ears ready… \(Int(p * 100))%" }; try? await Task.sleep(for: .milliseconds(300)) } }
        defer { w.cancel() }
        try await withTaskCancellationHandler { try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            let once = Once(c)
            Task { do { try await e.value; once.go(.success(())) } catch { once.go(.failure(error)) } }
            Task { while !w.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }; once.go(.failure(CancellationError())) }
        } } onCancel: { w.cancel() }
        try Task.checkCancellation()
    }
    func checkClaude() { claude = nil; Task { claude = await ClaudeCode.status() } }
    /// The card with their shortcuts, over the video
    var shortcutsOpen = false { didSet { if shortcutsOpen != oldValue { untell(); if shortcutsOpen { learn(["shortcuts"]); menuOpen = false; trayOpen = false; libraryOpen = false; usageOpen = false; player.pause(); playing = false } else { release(off: true); resume() } } } }
    var picking: String?
    var dropping = false
    @ObservationIgnored let camera = Camera()
    @ObservationIgnored let player = AVPlayer()
    @ObservationIgnored var hintFrom = Date()
    @ObservationIgnored var restoring = true
    @ObservationIgnored var stopped = false
    @ObservationIgnored var wasPlaying = false
    @ObservationIgnored var notesPast: [Kept] = []
    @ObservationIgnored var toldTimer: Task<Void, Never>?
    /// The pointer on what Roger said: its time stops
    @ObservationIgnored var toldHover = false
    /// What Roger will say when what it's saying now goes (so one doesn't wipe the other)
    @ObservationIgnored var toldNext: (icon: String, text: String, act: String?, ms: Int, then: (() -> Void)?)?
    @ObservationIgnored var saver: Task<Void, Never>?
    @ObservationIgnored var found: [String: R?] = [:]
    @ObservationIgnored var resized: (Format) -> Void = { _ in }

    var images: [Picture] { kept.images }
    var pics: [String: Pic] { Dictionary(uniqueKeysWithValues: images.filter { $0.video == nil }.map { ($0.id, $0.pic) }) }
    /// How long what goes before the video lasts: what's drawn over it waits for it
    /// What of their videos is pasted in, where: the player plays the finished one; the drawing and the words go by this one's own time
    var pasted: [PasteSpan] { guard let t = take else { return [] }; return pasteSpans(t.edit, t.plan?.layout.pastes ?? [], images) }
    var here: Double { ownTimeNear(now, pasted) }
    /// A moment of this one, in the player
    func finished(_ t: Double) -> Double { finishedTime(t, pasted) }
    var shortcuts: [Shortcut] { get { kept.shortcuts ?? Shortcut.first } set { kept.shortcuts = newValue } }
    var standard: Obj { get { (try? J.parse(kept.standard))?.o ?? Obj() } set { kept.standard = J.obj(newValue).json } }
    var look: Look { if state == .result || state == .working, let t = take { return t.look } else { return kept.look } }
    var format: Format { formatOf(look) }
    var canvasHidden: Bool { state != .result || original }
    var hasTake: Bool { take != nil }
    var idle: Bool { busy == nil && holding == nil && !exporting }

    // MARK: opening

    func open() {
        // Which Claude, from the start (Starter is known once the server answers)
        Measure.way = AI.brain == .code ? "code" : AI.brain == .key ? "key" : AI.brain == .roger ? "free" : "none"
        Home.prepare(); Home.emptyRemoved()
        let new = Kept.isNew
        kept = Kept.load()
        Measure.start(new: new, was: kept.version ?? (new ? nil : "0"))
        kept.version = Measure.version
        Notices.shared.start()
        startJourneys()
        // Who was here before the welcome and the shortcuts of their own keeps what there was
        if !new { if kept.welcomed == nil { kept.welcomed = true }; if kept.shortcuts == nil { kept.shortcuts = Shortcut.first } }
        if new { kept.recorded = 0; kept.changed = false }
        if let i = kept.shortcuts?.firstIndex(where: { $0.id == Shortcut.hook.id }), kept.shortcuts![i].asks != Shortcut.hook.asks { kept.shortcuts![i].asks = Shortcut.hook.asks; kept.shortcuts![i].does = Shortcut.hook.does }
        // What came later, given once: they may have taken it away
        // A test shortcut that came with the first versions (s0, "topejo"): gone, once (one they made themselves isn't touched)
        if !(kept.gifts ?? []).contains("no-s0") { kept.shortcuts?.removeAll { $0.id == "s0" && ["topejo", "close up"].contains(plain($0.say)) }; kept.gifts = (kept.gifts ?? []) + ["no-s0"] }
        if !(kept.gifts ?? []).contains("hook") { if var l = kept.shortcuts, !l.contains(where: { plain($0.say) == "hook" }) { l.append(Shortcut.hook); kept.shortcuts = l }; kept.gifts = (kept.gifts ?? []) + ["hook"] }
        welcome = kept.welcomed != true
        player.actionAtItemEnd = .none
        NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] n in
            guard let i = n.object as? AVPlayerItem else { return }
            MainActor.assumeIsolated { if i === self?.player.currentItem { self?.player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) } }
        }
        for n in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] { NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.devicesChanged() } } }
        camera.ended = { [weak self] in MainActor.assumeIsolated { guard let self else { return }; if self.state == .recording { self.stop() } else { self.closeCamera(); self.openCamera() } } }
        devicesChanged()
        // Each tip has its nine seconds in sight; one that's covered waits
        Task { while true {
            try? await Task.sleep(for: .milliseconds(500))
            watching()
            if line?.kind != "hint" || menuOpen { hintFrom = Date() } else if -hintFrom.timeIntervalSinceNow >= 9 { hintAt += 1; hintFrom = Date() }
        } }
        Task { while true { try? await Task.sleep(for: .milliseconds(200)); if state == .recording { tick += 1
            // A recording goes as far as the credits left can edit: told two minutes before, stopped there (what's recorded is edited)
            if !adding, let most = Access.shared.limit, let s = session {
                let paid = Access.shared.paid
                if s.elapsed >= most - 120, most > 150, !s.warned { s.warned = true; tell("clock", paid ? "About 2 min of this month’s credits left" : "About 2 min of free video left", ms: 6000) }
                if s.elapsed >= most { stop(); tell("clock", paid ? "That’s all this month’s credits can edit" : "That’s all your free credits can edit", ms: 6000) }
            }
        } } }
        Task { await Access.shared.load() }
        Task {
            claude = await ClaudeCode.status()
            if !welcome { warnClaude() }
            today()
        }
        if welcome { Measure.track("setup_step", ["step": "welcome", "ok": true, "why": "none", "seconds": 0]) }
        restoring = false
        // The camera, already on behind the welcome: what pressing Record leads to
        if welcome { resized(format); openCamera(); return }
        prepareEars()
        if let id = kept.take {
            let d = Take.dir(id), left = there(d.appendingPathComponent("original.mp4")) || there(d.appendingPathComponent("part000.mp4"))
            if kept.pending, kept.showing, left { polish(id, kept.length); return }
            take = Take.load(id)
            take?.edit.failed = kept.failed
            if let t = take, kept.showing {
                if let m = kept.more, there(t.dir.appendingPathComponent(m + "/original.mp4")) || there(t.dir.appendingPathComponent(m + "/part000.mp4")) { grow(t, t.file(m), kept.moreLength); return }
                present(kept.stopped ?? 0, still: true); return
            }
        }
        resized(format)
        openCamera()
    }
    func saveLater() { saver?.cancel(); saver = Task { try? await Task.sleep(for: .milliseconds(150)); if !Task.isCancelled { kept.save() } } }
    func quit() { leaving(); if state == .result { kept.stopped = stopped ? now : nil }; kept.save(); Measure.bye() }

    // MARK: the line — always in the same place, one thing at a time

    /// short: the same, in fewer words
    struct Line { var short = "";  var kind: String; var icon: String; var text: String; var key = "", quote = ""; var act: String? = nil; var then: (() -> Void)? = nil; var cancel = false; var step = "" }
    var line: Line? {
        _ = tick
        if state == .recording, let s = session {
            // Holding Space while recording: it's listening (what's said is for Roger, and goes)
            if let _ = s.from, !s.paused { return Line(kind: "hearing", icon: "mic.fill", text: "I’m listening · \(clock(s.elapsed.rounded(.down)))") }
            if s.opening { return Line(kind: "wait", icon: "spinner", text: s.done > 0 ? "Resuming…" : "Starting…") }
            let t = clock(s.elapsed.rounded(.down))
            return s.paused ? Line(kind: "paused", icon: "pause.fill", text: "Paused · \(t)") : Line(kind: "rec", icon: "dot", text: t)
        }
        // Stopped: first Roger says it got it, then goes to work
        if state != .recording, Date() < rogerThat { return Line(kind: "roger", icon: "checkmark", text: "Roger that!") }
        if state == .working { return Line(kind: "working", icon: "spinner", text: working, cancel: job != nil) }
        // Let go: at once, what it heard, as it goes to work (the last words may still be coming)
        if let h = holding, h.ended { return Line(kind: "busy", icon: "spinner", text: h.text.isEmpty ? "…" : "“\(h.text)”") }
        if let h = holding { return h.open ? Line(kind: "hearing", icon: "bars", text: h.text.isEmpty ? "Listening…" : h.text) : Line(kind: "wait", icon: "spinner", text: "Opening the mic…") }
        if let b = busy, !b.quiet { return Line(kind: "busy", icon: "spinner", text: b.text, cancel: b.task != nil) }
        if message != nil { return nil }
        if exporting { return Line(kind: "busy", icon: "spinner", text: "Exporting… \(Int(exported * 100))%", cancel: false) }
        if let t = told { return Line(kind: "told", icon: t.icon, text: t.text, act: t.act, then: t.then) }
        if shortcutsOpen, told == nil { return nil }
        if menuOpen, kept.tips { return fitted(Line(kind: "hint", icon: "mic", text: "Hold ", key: "Space", quote: " and ask me for any of this")) }
        if adding, state == .camera, let t = take { return Line(kind: "more", icon: "video", text: "Continuing your video · \(clock(t.edit.out))", act: "Back", then: backToTake) }
        if original, let t = take { return Line(kind: "original", icon: "film", text: "Original · \(clock(t.edit.duration))", act: "Back", then: compare) }
        return hint
    }
    func clock(_ s: Double) -> String { let n = Int(max(0, s.rounded())); return String(format: "%d:%02d", n / 60, n % 60) }
    /// How long Roger's words stay: long enough to read them over a video (a second to see them, then 17 letters a
    /// second, as subtitles go; 2.5 to 8 s); with an action (Undo…) at least 10 s; what failed (no mic, no server, a full
    /// disk) stays until something else happens or it's clicked away; what it didn't get goes by itself. The time only runs while they're on screen and the pointer isn't on them. ms 0: it stays
    static func lasts(_ icon: String, _ text: String, act: String?, ms: Int) -> Int? {
        if ms == 0 || ["exclamationmark.circle", "exclamationmark", "mic.slash", "video.slash"].contains(icon) { return nil }
        var t = max(ms == 5000 ? 0 : ms, min(8000, max(2500, 1000 + text.count * 60)))
        if act != nil { t = max(t, 10000) }
        return t
    }
    func tell(_ icon: String, _ text: String, act: String? = nil, ms: Int = 5000, then: (() -> Void)? = nil) {
        toldTimer?.cancel(); toldHover = false
        told = Told(icon: icon, text: text, act: act, then: then)
        guard let total = Studio.lasts(icon, text, act: act, ms: ms) else { return }
        toldTimer = Task {
            var left = total
            while left > 0 {
                try? await Task.sleep(for: .milliseconds(250)); if Task.isCancelled { return }
                if line?.kind == "told", !toldHover { left -= 250 }
            }
            told = nil
            if let n = toldNext { toldNext = nil; tell(n.icon, n.text, act: n.act, ms: n.ms, then: n.then) }
        }
    }
    /// Said after what's being said now (or now, if nothing is)
    func tellNext(_ icon: String, _ text: String, act: String? = nil, ms: Int = 5000, then: (() -> Void)? = nil) {
        if told == nil { tell(icon, text, act: act, ms: ms, then: then) } else { toldNext = (icon, text, act, ms, then) }
    }
    func untell() { toldTimer?.cancel(); told = nil; toldNext = nil }
    func nothing(_ t: String, tell us: Bool = false) {
        let t = t.sub("[.\\s]+$", "")
        if us { tell("questionmark.circle", t, act: "Tell the team", ms: 12000) { self.feedback("missing", t) } } else { tell("questionmark.circle", t.contains(" · ") ? t : "\(t) · No changes", ms: 6000) }
    }
    func say(_ title: String, _ text: String, _ act: String, _ then: @escaping () -> Void, _ other: String? = nil, _ otherwise: (() -> Void)? = nil) { message = Message(title: title, text: text, act: act, then: then, other: other, otherwise: otherwise) }
    func answer(_ yes: Bool) { guard let m = message else { return }; message = nil; if yes { m.then() } else { m.otherwise?() } }
    /// Quiet: first what this moment is for, then one thing after another, from the simplest, of what they haven't asked yet.
    /// Before recording, what's said while recording; with the result, what's asked of it. Never mixed
    var hint: Line? {
        if state == .camera, !cameraReady || cameraError || welcome { return nil }
        // No free credits left: not a lesson to record, the way on
        if state == .camera, Access.shared.freeState != nil, !Access.shared.freeOn { return Line(kind: "told", icon: "sparkles", text: Access.wayOn, act: "Get Starter") { Access.shared.buy(from: "limit") } }
        if state == .camera {
            let next = kept.notes.filter { !$0.all }
            if !next.isEmpty { return Line(kind: "hint", icon: "note.text", text: "Next video: ", quote: next.count > 1 ? "\(next.count) requests" : next[0].text) }
        }
        guard kept.tips, message == nil else { return nil }
        // In one line, or not at all
        let tips = (state == .result ? editTips : state == .camera ? recordTips : []).compactMap { t in t.1.kind == "learn" ? t : fitted(t.1).map { (t.0, $0) } }
        guard let first = tips.first else { return nil }
        let rest = tips.dropFirst().filter { !kept.used.contains($0.0) }
        return hintAt == 0 || rest.isEmpty ? first.1 : Array(rest)[(hintAt - 1) % rest.count].1
    }
    /// The window, to know what fits in it
    var room = CGSize(width: 560, height: 700)
    /// What the line leaves at each side: the cards are at its right
    var lineSide: Double { state == .result && room.width / room.height >= 0.6 && !(images.isEmpty && awaited.isEmpty) ? 84 : 16 }
    var lineRoom: Double { Double(room.width) - lineSide * 2 - 48 }
    func wide(_ l: Line) -> Double {
        let f = [NSAttributedString.Key.font: NSFont.systemFont(ofSize: 13, weight: .medium)], k = [NSAttributedString.Key.font: NSFont.systemFont(ofSize: 12, weight: .medium)]
        return ((l.text + l.quote) as NSString).size(withAttributes: f).width + (l.key.isEmpty ? 0 : (l.key as NSString).size(withAttributes: k).width + 24) + 4
    }
    /// As it's said in full, or in fewer words; nil: it doesn't fit
    func fitted(_ l: Line, in most: Double? = nil) -> Line? {
        let most = most ?? lineRoom
        if wide(l) <= most { return l }
        var x = l
        x.text = l.text.sub("^While recording, say ", "Say ").sub("^Review it\\. ", "")
        x.quote = l.quote.sub("^ and say ", ": ").sub("^ and ask me, as you record or after$", " and ask me").sub("^Talk about anything, like your day\\. ", "Talk about anything. ").sub(", like “add a title: my day”$", ": I’ll do it after")
        if wide(x) <= most { return x }
        if x.short.isEmpty { return nil }
        x.quote = x.quote.sub("“.*”", "“\(x.short.replacingOccurrences(of: "$", with: ""))”")
        return wide(x) <= most ? x : nil
    }
    /// Each one can be said as it is, and something comes of it: where, what or when, never "here"
    var recordTips: [(String, Line)] {
        func live(_ k: String, _ say: String, _ then: String = "", short: String = "") -> (String, Line) { (k, Line(short: short, kind: "hint", icon: "mic", text: "Hold ", key: "Space", quote: " and say “\(say)”\(then)")) }
        let own = images.first { $0.video == nil }?.name.lowercased()
        // Someone new learns one thing a video (Kathy Sierra: a skill at a time, the first win as early as it can be): the first, only to record, about anything (what to ask
        // comes with the result, holding Space); once they've had a change made, to ask as they record; and so on
        if let l = preLesson { return [l] }
        return [("hello", Line(kind: "hint", icon: "person.wave.2", text: "Hi, I’m Roger. Hold ", key: "Space", quote: " and ask me, as you record or after")),
            live("format", "this video is for TikTok"), hookTip, ("shortcuts", Line(kind: "hint", icon: "bolt", text: "Make your own edits: press ", key: "⌘K", quote: "")), live("zoom", "zoom in when I say ramen"), live("layout", "add a title: 3 days in Tokyo"), live("remove", "cut the last sentence"),
            live("search", "show a photo of Mount Fuji when I say Fuji"),
            own.map { live("image", "show \($0) when I say ramen") } ?? ("image", Line(kind: "hint", icon: "photo", text: "Drop images, hold ", key: "Space", quote: ": “show the first when I say ramen”")),
            live("place", "put me in the corner, with Tokyo behind me"), live("list", "list my three reasons"), live("move", "move the last sentence to the start"),
            live("repeat", "let me say that sentence again")]
    }
    #if DEBUG
    var allTips: [String] { (state == .result ? editTips : recordTips).map { t in fitted(t.1).map { "TIP \(t.0): \($0.text)\($0.key)\($0.quote) [\(Int(wide($0)))/\(Int(lineRoom))]" } ?? "TIP \(t.0): (doesn’t fit)" } }
    #endif
    var hookTip: (String, Line) { ("hook", Line(kind: "hint", icon: "wand.and.stars", text: "Hold ", key: "Space", quote: " and say “hook”: I’ll open with your best line")) }
    var editTips: [(String, Line)] {
        guard let t = take, t.edit.speech else { return [] }
        func held(_ k: String, _ say: String, _ short: String = "") -> (String, Line) { (k, Line(short: short, kind: "hint", icon: "mic", text: "Hold ", key: "Space", quote: " and say “\(say)”")) }
        // A word of theirs, said once: what's asked lands on it. A long one says more
        let once = t.edit.words.filter { w in plain(w.text).count > 3 && !w.zoom && findPhrase(t.edit.heard, plain(w.text), t.edit.words.map(\.no)).count == 1 }.map { plain($0.text) }
        // A thing, not "everyone" nor "from"
        let said = t.edit.words.map(\.text).joined(separator: " "), tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = said; tagger.setLanguage(NLLanguage(rawValue: t.edit.language), range: said.startIndex..<said.endIndex)
        var things = Set<String>()
        tagger.enumerateTags(in: said.startIndex..<said.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitWhitespace, .omitPunctuation]) { tag, r in if tag == .noun { things.insert(plain(String(said[r]))) }; return true }
        let nouns = once.filter { things.contains($0) && !["everyone", "thanks", "hello"].contains($0) }
        let word = nouns.filter { $0.count < 9 }.max { $0.count < $1.count } ?? nouns.min { $0.count < $1.count } ?? once.max { $0.count < $1.count }, last = nouns.filter { $0.count < 9 }.last { $0 != word } ?? word
        // As they'd write it: Japan
        func put(_ w: String?) -> String? { w.map { w in t.edit.words.first { plain($0.text) == w }?.text.sub("^[^\\p{L}\\p{N}]+|[^\\p{L}\\p{N}]+$", "") ?? w } }
        let shown0 = put(word), shown1 = put(last)
        if let l = editLesson() { return [l] }
        var out = [("review", Line(kind: "hint", icon: "play.circle", text: "Review it. Hold ", key: "Space", quote: " and tell me what to change"))]
        if sentences(t.edit.words).count > 1 { out.append(held("cut", "cut the last sentence")) }
        out.append(("hook", Line(kind: "hint", icon: "wand.and.stars", text: "Hold ", key: "Space", quote: " and say “hook”: I’ll open with your best line")))
        out.append(("shortcuts", Line(kind: "hint", icon: "bolt", text: "Make your own edits: press ", key: "⌘K", quote: "")))
        out += [held("color", "yellow captions"), held("format", format.tall ? "make it for LinkedIn" : "make it for TikTok")]
        if let word = shown0 { out.append(held("zoom", "zoom in when I say \(word)")) }
        if !zoomMoments(t.edit.words).isEmpty { out.append(held("unzoom", "remove the last zoom")) }
        out += [held("captions", "captions in the center"), held("title", "add a title at the top: 3 days in Tokyo", "add a title: 3 days in Tokyo")]
        if let l = listTimes(t.edit, t.plan).first { out.append(held("item", "remove point \(l.items.count)")) }
        if let word = shown0 { out.append(held("scene", "put me in the corner, with Tokyo behind me, when I say \(word)", "put me in the corner, with Tokyo behind me")) }
        if let last = shown1, let s = images.filter({ $0.video == nil }).min(by: { $0.name.count < $1.name.count }) { out.append(held("image", "show \(s.name.lowercased()) when I say \(last)")) }
        if let last = shown1 { out.append(held("search", "show a photo of \(images.contains { plain($0.name).contains("tokyo") } ? "Paris" : "Tokyo") when I say \(last)", "show Tokyo when I say \(last)")) }
        if sentences(t.edit.words).count > 1 { out.append(held("move", "move the last sentence to the start", "start with the last sentence")) }
        if let word = shown0 { out.append(held("times", "zoom x3 when I say \(word)")) }
        if !t.past.isEmpty { out.append(held("undo", "undo that")) }
        return out
    }
    func taught(_ ops: [J]) -> [String] {
        ops.flatMap { o -> [String] in
            let p = o["piece"]?.s ?? "", k = o["op"]?.s ?? ""
            return (p.hasPrefix("text:") ? ["title", "layout"] : []) + (p == "captions" ? ["captions"] : []) + (images.contains { $0.id == p } ? ["image"] : []) + (p == "camera" ? ["scene", "place"] : []) + (k == "move" ? ["move"] : []) + (k.hasPrefix("zoom") && cleanTimes(o["times"]) != nil ? ["times"] : [])
        }
    }
    func learn(_ k: [String]) {
        let more = k.filter { !$0.isEmpty && !kept.used.contains($0) }
        if !more.isEmpty { kept.used += more }
        // A step of the first videos, done
        if kept.recorded != nil { for x in more where Studio.lessons.contains(x) { Measure.track("learned", ["step": x]) } }
    }
    // MARK: the first three videos, one thing at a time (Kathy Sierra: the first win early, a skill at a time, said plainly)
    // Video 1: record (about their day), then a title, a photo, export. Video 2: ask while recording, then move a part.
    // Video 3: keep something for all their videos, then open their shortcuts. Who pays has been through it already
    static let lessons = ["title", "image", "exported", "move", "shortcuts"]
    var learner: Bool { kept.recorded != nil && !Access.shared.paid }
    /// The key is shown as a key, as everywhere
    private func lesson(_ k: String, _ text: String) -> (String, Line) {
        for key in ["Space"] { if let r = text.range(of: key) { return (k, Line(kind: "learn", icon: "", text: String(text[..<r.lowerBound]), key: key, quote: String(text[r.upperBound...]), step: k)) } }
        return (k, Line(kind: "learn", icon: "", text: text, step: k))
    }
    /// A lesson seen: said once (with when it's done, it tells where people stop)
    func lessonShown(_ step: String) {
        guard !step.isEmpty, !(kept.lessonsShown ?? []).contains(step) else { return }
        kept.lessonsShown = (kept.lessonsShown ?? []) + [step]
        Measure.track("lesson", ["step": step])
    }
    var preLesson: (String, Line)? {
        guard learner, let n = kept.recorded, n < 3 else { return nil }
        switch n {
        case 0: return lesson("first", "Press record and tell me about your day, in any language")
        case 1: return lesson("ask_recording", "While you record, hold Space and ask for anything: “zoom in on my face”. I’ll do it and cut what you said")
        default: return lesson("shortcut", "Hold Space and tell me: “new shortcut: Apple logo in all my videos”")
        }
    }
    func editLesson() -> (String, Line)? {
        guard learner, let n = kept.recorded, (1...3).contains(n) else { return nil }
        var steps: [(String, String)] = []
        if n == 1 {
            steps.append(("title", "Hold Space and tell me: “add a title: My day”"))
            steps.append(("image", "Hold Space and tell me: “a photo of a sunset in a corner”"))
            steps.append(("exported", "Hold Space and tell me: “export the video”"))
        } else if n == 2 {
            steps.append(("move", "Hold Space and tell me: “move my last sentence to the start”"))
        } else { steps.append(("shortcuts", "Hold Space and tell me: “open my shortcuts”")) }
        return steps.first { !kept.used.contains($0.0) }.map { lesson($0.0, $0.1) }
    }
}
