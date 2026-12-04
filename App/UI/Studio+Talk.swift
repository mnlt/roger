import AppKit
import AVFoundation
import NaturalLanguage
import Speech
import SwiftUI


// Talking to it while Space is held: what they ask, Claude's answer, the change, undo; their videos and shortcuts
extension Studio {
    // MARK: talking to it — hold Space

    func hold() {
        // Recording: from when Space went down, what's said is for Roger (it's cut, and done)
        if state == .recording, let s = session, !s.paused, !s.opening, !s.ending, s.from == nil {
            s.from = max(0, s.elapsed - 0.3); tick += 1; return   // no sound: the microphone would keep it
        }
        guard idle, message == nil, !welcome, !libraryOpen, !usageOpen, !trayOpen, writing == nil, Notices.shared.reading == nil, !restoring, state == .result || (state == .camera && !cameraError) else { return }
        menuOpen = false; untell()
        let h = Holding(state, take?.id)
        h.playing = state == .result && playing
        if state == .result, let t = take {
            if original { original = false; show(); h.playing = true }
            let at = here, w = t.edit.words.first { $0.s <= at && at < $0.e } ?? t.edit.words.first { $0.s >= at } ?? t.edit.words.last
            h.here = w?.n
            player.pause(); playing = false
        }
        // Editing: what they say is kept, for the making of (it goes if nothing comes of it)
        if state == .result, let t = take { let f = t.file("asked"); try? FM.createDirectory(at: f, withIntermediateDirectories: true); h.ear.keep = f.appendingPathComponent(Measure.fresh() + ".caf") }
        holding = h; level = 0
        Chime.play("listen-start")
        // Their face while they ask, for the making of: the camera only while Space is held (its light says so)
        if state == .result, let k = h.ear.keep {
            let mov = k.deletingPathExtension().appendingPathExtension("mov"), name = kept.video
            h.film = mov
            Task { do { try await camera.open(name); if holding === h, !h.ended, !h.off { camera.film(mov) } else if state == .result { camera.close() } } catch {} }
        }
        h.ear.level = { [weak self] l in Task { @MainActor in guard let self, self.holding === h else { return }; h.open = true; self.level = l; self.tick += 1 } }
        h.ear.hearing = { [weak self] t in Task { @MainActor in guard let self, self.holding === h, !t.isEmpty else { return }; h.open = true; h.text = t; self.tick += 1 } }
        Task {
            var text = "", failed: Error?
            do { text = try await h.ear.listen({ (l: String) in l == "en" ? "en-US" : l == "es" ? "es-ES" : l }(kept.lang == "auto" ? take?.edit.language ?? Studio.macLang : kept.lang)) } catch { failed = error }
            if holding === h { holding = nil }
            if h.off || h.take != take?.id || h.from != state { if let k = h.ear.keep { try? FM.removeItem(at: k) }; after(h); return }
            if let failed { after(h); Measure.problem("hold", failed, recovered: false); note("couldn’t hear: \(failed.localizedDescription)"); tell("mic.slash", "Couldn’t open the mic · No changes"); return }
            if text.trimmed.isEmpty || failed != nil, let k = h.ear.keep { try? FM.removeItem(at: k) }
            // Held a while and nothing said: said so, kindly (a quick press that heard nothing says nothing)
            if text.trimmed.isEmpty, failed == nil, h.held >= 0.8 { tell("waveform", "Looks like you didn’t say anything") }
            text.trimmed.isEmpty ? after(h) : understand(text.trimmed, h)
        }
    }
    func release(off: Bool = false) {
        if let s = session, let f = s.from { s.told.append(Span(s: f, e: s.elapsed + 0.15)); s.from = nil; tick += 1; return }
        guard let h = holding else { return }
        h.off = h.off || off; h.held = Date().timeIntervalSince(h.since)
        if !h.off {
            h.ended = true; Chime.play("listen-stop")
            // It heard something: "Roger that!", a moment, then what it heard as it goes to work
            if !h.text.trimmed.isEmpty { rogerThat = Date().addingTimeInterval(0.9); Task { try? await Task.sleep(for: .milliseconds(950)); tick += 1 } }
        }
        h.ear.stop()
        if let mov = h.film {
            let start = h.clock
            Task {
                if let first = await camera.cut(), let j = try? JSONEncoder().encode(["offset": first - start]) { try? j.write(to: mov.deletingPathExtension().appendingPathExtension("json")) } else { try? FM.removeItem(at: mov) }
                if state == .result, holding == nil, !cameraReady { camera.close() }
            }
        }
    }
    /// Nothing was asked: as it was
    func after(_ h: Holding) { if h.playing, state == .result, busy == nil { go() } }
    func understand(_ said: String, _ h: Holding) {
        if adding, h.from == .camera { tell("info.circle", "Record, then hold Space and ask for it", ms: 4000); return }
        let b = Busy("“\(said)”")
        busy = b
        asking = Asking(when: h.from == .camera ? "before" : "correcting", take: h.from == .result ? take?.id : nil)
        asking?.said = said
        if let k = h.ear.keep, there(k) { asking?.voice = k.lastPathComponent; asking?.words = h.ear.words }
        let voice = asking?.voice, dir = take?.dir
        b.task = Task {
            defer {
                if busy === b { busy = nil }
                // Its sound stays only if something came of it (a change kept, for the making of)
                if let voice, let dir, take?.past.contains(where: { $0.voice == voice }) != true { for f in Studio.askFiles(voice) { try? FM.removeItem(at: dir.appendingPathComponent("asked/" + f)) } }
            }
            do { if h.from == .camera { try await before(said, b) } else { try await fix(said, h, b) } }
            catch {
                let gone = error is CancellationError || Task.isCancelled
                if busy === b { busy = nil }
                if h.from == .result { after(h) }
                if gone { asked("cancelled"); if state != .recording { tell("xmark", "Canceled · No changes", ms: 3000) }; return }
                let m = error.localizedDescription, w = Measure.why(error)
                if let lim = ["free_spent", "free_used", "free_empty", "free_long", "free_credits"].first(where: { m.contains($0) }) { Measure.track("limit", ["why": lim == "free_credits" ? "credits" : lim, "when": "edit"]) }
                asked(["no_claude", "signed_out", "out_of_usage", "old_claude"].contains(w) ? "no_ai" : ["unreadable_answer", "outside_take", "unclear_piece", "nothing_left"].contains(w) ? "refused" : "failed", w)
                Measure.problem(h.from == .camera ? "plan" : "fix", error, recovered: false)
                note("couldn’t do “\(said)”: \(m)")
                nothing(AI.freeWhy(m) ?? (AI.outOfUsage(m) ? "No Claude usage left right now" : m.has("nothing would be left") ? "Nothing would be left" : m.has("answer|JSON|outside the take|unclear|is cut|one word per", i: true) ? "I heard “\(said)” but didn’t get it · Try something like “zoom in on my face”" : m.has("too long") ? "It took too long" : m.has("no AI") ? "Claude Code isn’t installed" : "Couldn’t do it"))
            }
        }
    }
    // MARK: their videos

    func readLibrary() {
        let keep = [take?.id, session?.id].compactMap { $0 }
        Task { let l = await Task.detached { Entry.all(keep) }.value; library = l }
    }
    func openTake(_ e: Entry) {
        guard idle, state == .result || state == .camera, session == nil else { return }
        if e.id == take?.id, state == .result { libraryOpen = false; return }
        untell(); adding = false; message = nil; cameraError = false
        guard e.polished else { libraryOpen = false; polish(e.id, e.length); return }
        guard let t = Take.load(e.id) else { tell("questionmark.circle", "Couldn’t open it"); return }
        leaving()
        player.pause(); playing = false
        take = t; kept.failed = false; kept.stopped = nil
        // It waits to be played, as everything that's opened does
        stopped = true; libraryOpen = false
        present(still: true)
    }
    func rename(_ e: Entry) { saveName(); draft = e.title; renaming = e.id }
    /// As it's left: by a click anywhere else, Return, or closing the card. Empty: its first words again
    func saveName() {
        guard let id = renaming else { return }
        renaming = nil
        guard let e = library?.first(where: { $0.id == id }) else { return }
        let t = draft.sub("\\s+", " ").trimmed.upTo(80), new = t.isEmpty ? e.auto : t
        if new == e.title { return }
        guard setName(id, new) else { return }
        libraryPast.append { _ = self.setName(id, e.title) }
        tell("checkmark", "Renamed", act: "Undo") { self.undo() }
    }
    func setName(_ id: String, _ t: String) -> Bool {
        guard let i = library?.firstIndex(where: { $0.id == id }) else { return false }
        do { try library![i].name(t); library![i].title = t; return true }
        catch { Measure.problem("library", error); note("couldn’t rename \(id): \(error.localizedDescription)"); tell("questionmark.circle", "Couldn’t rename it"); return false }
    }
    func removeTake(_ e: Entry) {
        saveName()
        guard idle else { return }
        do { try FM.createDirectory(at: Home.removed, withIntermediateDirectories: true); try move(Take.dir(e.id), Home.removed.appendingPathComponent(e.id)) }
        catch { Measure.problem("library", error); note("couldn’t remove \(e.id): \(error.localizedDescription)"); tell("questionmark.circle", "Couldn’t remove it"); return }
        let was = library, shown = take?.id == e.id
        library?.removeAll { $0.id == e.id }
        if shown { player.replaceCurrentItem(with: nil); playing = false; take = nil; scene = nil; kept.take = nil; kept.showing = false; if state == .result { state = .camera; resized(format); openCamera() } }
        libraryPast.append {
            do { try move(Home.removed.appendingPathComponent(e.id), Take.dir(e.id)); self.library = was } catch { self.tell("questionmark.circle", "Couldn’t bring it back") }
        }
        tell("trash", "Removed", act: "Undo", ms: 8000) { self.undo() }
    }
    /// What they asked the app to do, not the video: the same before, while and after recording, said in any words
    func app(_ w: String) {
        switch w {
        case "undo": undo()
        case "record": if state == .result { again() }; Task { for _ in 0..<40 where !self.cameraReady { try? await Task.sleep(for: .milliseconds(150)) }; self.record() }
        case "new": again()
        case "continue": more()
        case "original": compare()
        case "videos": libraryOpen = true
        case "shortcuts": shortcutsOpen = true
        case "gallery": trayOpen = true
        case "usage": usageOpen = true
        case "help": askOpen = true
        case _ where w.hasPrefix("language:"): speak(String(w.dropFirst(9)))
        case _ where w.hasPrefix("mic:"): device(.audio, String(w.dropFirst(4)))
        case _ where w.hasPrefix("camera:"): device(.video, String(w.dropFirst(7)))
        default: kept.tips = w == "tips_on"; tell("checkmark", kept.tips ? "Suggestions on" : "Suggestions off", ms: 2000)
        }
    }
    /// It was for one video, and it looks like they'd want it in every one (a logo, an outro, "every time I say X"): how to
    /// keep it. The same before, while and after recording; only how it's shown changes. Never for one that's a shortcut already
    func reuseHint(_ n: String?) -> String? {
        guard let n, !shortcuts.contains(where: { plain($0.say) == plain(n) }) else { return nil }
        return "To keep it for every video, say “new shortcut: \(n)”"
    }
    /// What the assembler said of their shortcuts, done, and it can be undone
    func reshortcut(_ j: J) {
        let was = kept.shortcuts, list = reshortcuts(shortcuts, j)
        if list == shortcuts { return }
        notesPast.append(kept); shortcuts = list
        let made = list.filter { s in !(was ?? []).contains(s) }, gone = (was ?? []).filter { !list.map(\.say).contains($0.say) }
        tell("bolt", made.first.map { "Shortcut “\($0.say)” · \($0.does)" } ?? gone.first.map { "“\($0.say)” removed" } ?? "Shortcuts changed", act: "Undo") { self.kept.shortcuts = was }
    }
    func removeShortcut(_ s: Shortcut) {
        let was = kept.shortcuts
        shortcuts = shortcuts.filter { $0.id != s.id }
        tell("trash", "“\(s.say)” removed", act: "Undo") { self.kept.shortcuts = was }
    }
    func saying(_ b: Busy) -> (String) -> Void { { t in b.text = t; self.tick += 1 } }
    func fix(_ said0: String, _ h: Holding, _ b: Busy) async throws {
        guard let t = take else { return }
        let said = said0
        if !t.edit.speech, false { busy = nil; after(h); asked("cannot", "no_words"); nothing("No words were heard in this take"); return }
        var plan = t.plan ?? rawPlan(t.edit, standard)
        plan.pics.merge(pics) { $1 }
        var r: Ask
        // Claude understands it, in any language: the video, and the app (undo, export, another camera…)
        r = try await fixer(said, t, plan, h.here)
        asking?.kind = r.undo ? "undo" : r.kind
        if asking?.by == "mac", let n = r.look?.net { Measure.wanted(n, "correcting", t.id) }
        if r.undo { busy = nil; asking = nil; learn(["undo"]); undo(); return }
        // What the app does with the video: after what's done in it, one after another
        if !r.app.isEmpty, r.ops.isEmpty, r.look == nil {
            busy = nil; asked("done")
            app(r.app)
            return
        }
        if r.original { busy = nil; asking = nil; original = false; compare(); return }
        if let no = r.no { busy = nil; after(h); asked(lack.any ? "cannot" : "not_understood"); nothing(no + (reuseHint(r.reuse).map { " · " + $0 } ?? ""), tell: lack.other); return }
        if !r.seek.isEmpty {
            // What takes the place of another is never that same one again
            let seek = r.seek.map { w -> Wanted in var x = w; if let c = r.ops.first(where: { $0["op"]?.s == "change" && $0["to"]?.s == w.id }) { x.other = c["from"]?.s ?? x.other }; return x }
            let (ids, missed) = try await bring(seek, saying(b))
            // Half of what was asked isn't done: nothing is
            if let m = missed.first { busy = nil; after(h); asked("not_found", "not_found"); nothing("Couldn’t find “\(m.name)”"); return }
            r.ops = withIds(r.ops, ids); r.shortcuts = r.shortcuts.map { withIds([$0], ids)[0] }; plan.pics.merge(pics) { $1 }
            if r.ops.isEmpty, r.look == nil, r.std == nil, r.always.isEmpty, r.shortcuts == nil, r.keep == nil, !r.export { busy = nil; after(h); asked("done"); learn(["search"]); if let n = images.first(where: { ids.values.contains($0.id) }) { tell("photo", "“\(n.name)” is in your images") }; return }
        }
        if r.shortcuts == nil, let h = reuseHint(r.reuse) { r.done += " · " + h }
        if r.keep != nil || r.shortcuts != nil || r.export {
            let k = r.keep, sc = r.shortcuts, ex = r.export
            let rest: @MainActor () -> Void = { if let sc { self.reshortcut(sc) }; if ex { self.export() } }
            if r.ops.isEmpty, r.look == nil { busy = nil; asked("done"); if let k { keepInGallery(k) { rest() } } else { rest() }; return }
            then = { if let k { self.keepInGallery(k) { rest() } } else { rest() } }
        }
        if r.ops.contains(where: { $0["set"]?["crop"]?.isObject == true }) {
            let (ops, unseen) = try await crop(r.ops, plan, saying(b))
            if let u = unseen.first { busy = nil; after(h); asked("not_found", "not_found"); nothing(u); return }
            r.ops = ops; plan.pics.merge(pics) { $1 }; learn(["crop"])
        }
        // Of what was asked, what can be: done; what can't, said, instead of nothing at all
        var left = 0
        var unsaid: [String] = []; for o in r.ops { for w in unused(o, plan) where !unsaid.contains(w) { unsaid.append(w) } }
        if let l = r.look, let w = gaveWay(r.all ? kept.look : t.look, l) { unsaid.append(w) }
        if !unsaid.isEmpty { r.done += " · " + unsaid.joined(separator: " · ") }
        if r.ops.count > 1 || (!r.ops.isEmpty && r.look != nil) {
            var p0 = plan, good: [J] = [], why: [String] = []
            for o in r.ops { if let p1 = try? applyOps(p0, [o], t.edit.heard) { p0 = p1; good.append(o) } else { left += 1; let w = couldnt(o, plan.pics); if !why.contains(w) { why.append(w) } } }
            if left > 0, !good.isEmpty || r.look != nil { r.ops = good; r.done += " · " + why.joined(separator: " · ") } else { left = 0 }
        }
        b.text = r.doing; tick += 1
        // Plain borders count as far: measured before anything goes next to them
        func borders(_ o: Obj?) -> Bool { o?["crop"]?["edges"]?.flag == true }
        let bordered = plan.layout.changes.filter { borders($0.props) }.map(\.piece) + plan.layout.base.filter { borders($0.1.o) }.map(\.0) + r.ops.filter { borders($0["set"]?.o) }.compactMap { $0["piece"]?.s }
        if !bordered.isEmpty { await know(bordered); try Task.checkCancellation(); plan.pics.merge(pics) { $1 } }
        var off: [String] = []
        if !r.ops.isEmpty { (r, off) = try await lookedOver(said, r, t, plan, h.here) }
        if !r.always.isEmpty { kept.notes.append(Note(id: "n\(stamp())", text: r.always, all: true)) }
        if r.all, let l = r.look { kept.look = readable(kept.look.with(l), l) }
        // From now on, in the next videos: this one stays as it is
        let std = r.std.flatMap { $0 != standard ? standard : nil }
        if r.ops.isEmpty, r.look == nil {
            busy = nil; after(h); asked("done")
            if r.std != nil, std == nil { nothing("It was already like that"); return }
            if let std, let new = r.std {
                var t2 = t
                t2.past.append(Past(v: stamp(), cut: false, shot: false, plan: t.plan?.j.json, look: t.look, done: r.done, std: J.obj(std).json))
                try t2.save(); take = t2; standard = new
                tell("checkmark", r.done, act: "Undo") { self.undo() }
            } else { tell("checkmark", r.done) }
            learn([r.kind]); return
        }
        if try await change(r.ops, r.look, plan: plan, done: r.done, std: std, off: off, b) { asked(off.isEmpty ? "done" : "partly", off.isEmpty ? "none" : "off_screen"); if std != nil { standard = r.std! }; learn([r.kind] + taught(r.ops)); let after = then; then = nil; after?() } else { asked("done"); after(h); let next = then; then = nil; next?() }
    }
    func fixer(_ said: String, _ t: Take, _ plan: Plan, _ here: Int?, tried: (ops: [J], why: String)? = nil) async throws -> Ask {
        // The video's own conversation: Claude remembers what was asked of it; what it is now is sent each time
        var talk = AI.Talk(t.dir)
        let system = prompt("assembler") + Measure.lacksText
        func asked() async throws -> String { try await AI.ask(correctionAsk(said, t.edit, plan, here, images, t.look, fresh: talk.turns == 0, tried: tried, shortcuts: shortcuts, liked: likedLine(standard)), stage: "ask", system: system, effort: "medium", talk: talk) }
        var text: String
        do { text = try await asked() }
        catch where "\(error)".has("No conversation found", i: true) {
            // Its conversation is gone (Claude Code keeps them a while): a new one, told the whole video again
            try? FM.removeItem(at: t.file("talk.json")); talk = AI.Talk(t.dir)
            text = try await asked()
        }
        if AI.read(text) == nil { text = try await AI.ask("That wasn’t valid JSON. Answer again with only the JSON, nothing else.", stage: "ask", system: system, effort: "medium", talk: talk) }
        guard let said0 = AI.read(text) else { throw Fail("unreadable answer") }
        var a = correction(said0, plan, t.edit, images, shortcuts: shortcuts)
        #if DEBUG
        note("fixer said: \(a.json.upTo(3000))")
        #endif
        if let ops = a["ops"]?.a, let i = ops.firstIndex(where: { $0["op"]?.s == "format" && $0["to"]?.s?.hasPrefix("other:") == true }) {
            var o = ops
            let n = ops[i]["to"]!.s!
            if let k = try await shape(n, { self.busy?.text = $0; self.tick += 1 }) { var x = o[i]; x["to"] = .str(k); o[i] = x; a["ops"] = .arr(o) }
            else { Measure.track("missing", ["what": "other_network", "part": false, "when": "correcting"]); return .no(noShape) }
        }
        if tried == nil { lack = Measure.missing(a, "correcting", t.id) }
        return fixed(a, plan, standard: standard)
    }
    /// The answer tried out on the side: if the app can't do it, it's asked once more with why
    func lookedOver(_ said: String, _ r: Ask, _ t: Take, _ plan: Plan, _ here: Int?) async throws -> (Ask, [String]) {
        do { _ = try applyOps(plan, r.ops, t.edit.heard); return (r, []) } catch is CancellationError { throw CancellationError() } catch {
            let why = "The app couldn’t do it: \(error.localizedDescription)"
            note("asked again (“\(said)”): \(why)"); Measure.problem("fix", error, kind: "refused")
            var again: Ask?
            do { again = try await fixer(said, t, plan, here, tried: (r.ops, why)) } catch is CancellationError { throw CancellationError() } catch { try Task.checkCancellation() }
            if let a = again, !a.ops.isEmpty, a.seek.isEmpty, !a.ops.contains(where: { !($0["set"]?["crop"]?["what"]?.s ?? "").isEmpty }), (try? applyOps(plan, a.ops, t.edit.heard)) != nil {
                var x = r; x.ops = a.ops; x.done = a.done; x.kind = a.kind
                return (x, [])
            }
            throw error
        }
    }
    /// What they exported is how the next video starts: exporting it is saying it's good,
    /// whoever chose each part (they, concrete or vague, or Claude). The captions: on or off, their colours and all their style.
    /// The titles: how the last one looked; where it went, Claude sees as theirs and keeps unless a place is clearly better
    func learnExported(_ t: Take) {
        kept.look.text = t.look.text; kept.look.back = t.look.back; kept.look.off = t.look.off
        if !t.look.net.isEmpty { kept.look.net = t.look.net }
        guard let m = t.plan?.layout else { return }
        var s = standard
        let caps = Obj(m.way("captions").with(m.of("captions")).filter { ["place", "size", "font", "outline"].contains($0.0) })
        s["captions"] = caps.isEmpty ? nil : .obj(caps)
        func said(_ id: String) -> Obj { var x = m.of(id); for c in m.changes where c.piece == id { x = mix(x, c.props) }; return x }
        let last = m.changes.filter { $0.piece.hasPrefix("text:") && titled(said($0.piece)) }.max { ($0.at ?? -1) < ($1.at ?? -1) }?.piece
        if let last {
            let all = m.way("text").with(m.way("title")).with(said(last))
            let look = Obj(all.filter { ["color", "background", "panel", "font", "outline", "size", "place"].contains($0.0) })
            s["title"] = look.isEmpty ? nil : .obj(look)
        }
        if s != standard { standard = s }
    }
    var captions: Obj {
        let std = standard["captions"]?.o ?? Obj(), now = state == .result ? (take?.plan?.layout).map { $0.way("captions").with($0.of("captions")) } ?? std : std
        return now.with(asked)
    }
    /// From the menu: the video on screen, and from now on. Seen at once; the video follows
    func captions(_ set: Obj, _ done: String) {
        guard !occupied else { return }
        guard state == .result, take?.edit.speech == true else {
            var s = standard; s["captions"] = .obj((s["captions"]?.o ?? Obj()).with(set)); standard = s
            if !menuOpen { tell("checkmark", "\(done) · from now on", ms: 3000) }
            return
        }
        asked.merge(set)
        if let b = busy { if b.quiet { b.text = done }; return }   // it's on its way: it goes with that one
        let b = Busy(done); b.quiet = true; busy = b
        b.task = Task {
            while let t = take, !asked.isEmpty {
                let set = asked
                do { try await change([op("set", ("at", n(-1)), ("piece", .str("captions")), ("set", .obj(set)))], nil, plan: t.plan ?? rawPlan(t.edit, standard), done: b.text, b) }
                catch { if !(error is CancellationError) { Measure.problem("captions", error, recovered: false); note("captions: \(error.localizedDescription)"); nothing("Couldn’t do it") }; asked = Obj(); break }
                // What was asked meanwhile goes next
                for (k, v) in set where asked[k] == v { asked[k] = nil }
                if !asked.isEmpty { busy = b }
            }
            if busy === b { busy = nil }
        }
    }
    func stamp() -> String { String(Int(Date().timeIntervalSince1970 * 1000)) }
    /// The edit there is, with only what was asked changed. The one before is kept whole, to go back to
    @discardableResult
    func change(_ ops: [J], _ l: LookPatch?, plan: Plan, whole: Plan? = nil, done: String, std: Obj? = nil, off: [String] = [], _ b: Busy) async throws -> Bool {
        guard var t = take else { return false }
        var std = std
        let was = scene?.notes ?? [], old = t
        var cut = !ops.isEmpty || whole != nil
        var next = try whole ?? (ops.isEmpty ? t.plan : applyOps(plan, ops, t.edit.heard))
        var newLook = l.map { readable(t.look.with($0), $0) } ?? t.look
        if let n = whole?.net, !n.isEmpty { newLook.net = n }
        var edit = t.edit, file = "edit.json", shot = false
        // The same words in the same order, with the same camera: nothing to cut again
        let same0 = try !ops.isEmpty && next != nil && encoded(decided(t.edit.heard, t.plan ?? plan)) == encoded(decided(t.edit.heard, next!))
        if cut, same0 { cut = false }
        else if cut, let next {
            file = "edit.next.json"
            try? FM.removeItem(at: t.file(file)); try FM.copyItem(at: t.file("edit.json"), to: t.file(file))
            edit = try await recut(t, try decided(t.edit.heard, next, same: whole == nil), file)
            edit.failed = t.edit.failed
            func seen(_ e: Edit) -> [String] { e.words.map { "\($0.no) \($0.s) \($0.e) \($0.zoom) \($0.x ?? "") \($0.k ?? 0)" } }
            let was = t.edit
            shot = edit.segments != was.segments
            if (edit.joins ?? []) != (was.joins ?? []) || edit.frames != was.frames { shot = true }
            if seen(edit) != seen(was) { shot = true }
        } else if ops.isEmpty, newLook == t.look { busy = nil; nothing("It was already like that"); return false }
        // The words may be the same and where the face is too: not looked for again
        if !shot, edit.where == nil { edit.where = t.edit.where }
        edit = try await knowFace(t, edit, next, newLook, file)
        next = await placeFree(t, edit, next, newLook)
        if cut { try encoded(edit).write(to: t.file(file), options: .atomic) }
        let before = Scene(old.edit, old.plan, old.look), now2 = Scene(edit, next, newLook)
        func drawn(_ s: Scene) -> [String] {
            let shots = s.shots.map { q -> String in "\(q.s) \(q.cx) \(q.foot) \(q.k) " + q.group.words[q.word].text }
            return shots + [encoded(s.spec).base64EncodedString(), encoded(s.over.map(\.spec)).base64EncodedString()]
        }
        let same: Bool = encoded(before.spec) == encoded(now2.spec)
        if next?.layout.pastes != old.plan?.layout.pastes { shot = true }
        if whole == nil, !ops.isEmpty, !shot, newLook == t.look, edit.words == t.edit.words, next?.layout.of("captions") == (old.plan?.layout ?? Montage()).of("captions"), drawn(before) == drawn(now2), (next?.layout ?? Montage()).j.json == (old.plan?.layout ?? Montage()).j.json { busy = nil; nothing("It was already like that"); return false }
        // Changed but not seen yet (a background behind them full screen): kept, and Claude says why it isn't seen
        if !same { shot = true }
        // Only what's drawn over the video: it's seen already, and the video follows
        if b.quiet, !cut, state == .result { scene = now2 }
        if shot { do { try await render(t, now2, file, t.file("polished.next.mp4"), captions: nil, ends: next?.layout.pastes, pieces: t.file("pieces")) { p in if p > 0.02 { b.pct = p; self.tick += 1 } } } catch { if b.quiet { scene = before }; throw error } }
        try Task.checkCancellation()
        let v = stamp(), at = now
        let anchor = ops.isEmpty ? nil : changedAt(plan, next ?? plan, ops)
        t.past.append(Past(v: v, cut: cut, shot: shot, plan: old.plan?.j.json, look: old.look, done: done, std: std.map { J.obj($0).json }, ask: asking?.id, said: asking.map { $0.said }, voice: asking?.voice, words: asking.map { $0.words }, at: anchor))
        while t.past.count > 20 { let x = t.past.removeFirst(); for e in ["mp4", "json"] { try? FM.removeItem(at: t.file("h\(x.v).\(e)")) }; if let f = x.voice { for y in Studio.askFiles(f) { try? FM.removeItem(at: t.file("asked/" + y)) } } }
        // Whole videos only for the last 3 steps back (each is as big as the video): further back, it's made again from the
        // original and what was decided, which is small
        for x in t.past.dropLast(Studio.keptWhole) { try? FM.removeItem(at: t.file("h\(x.v).mp4")) }
        if cut { try move(t.file("edit.json"), t.file("h\(v).json")); try move(t.file("edit.next.json"), t.file("edit.json")) }
        if shot { hold0(); try move(t.file("polished.mp4"), t.file("h\(v).mp4")); try move(t.file("polished.next.mp4"), t.file("polished.mp4")) }
        t.edit = edit; t.plan = next; t.look = newLook; t.shown += 1
        try t.save()
        // The last shape they asked for is the one from now on
        if l?.net != nil || whole.map({ !$0.net.isEmpty }) == true { kept.netSaid = true; Done.add(t.dir) { $0.said = true } }
        if newLook.net != old.look.net { kept.look.net = newLook.net }
        Done.add(t.dir) { if asking != nil { $0.voice += 1 } else { $0.menu += 1 } }
        busy = nil; take = t
        if b.quiet {   // nothing moves: the same moment, playing or not
            if shot || cut { let at = now; scene = now2; load(t.file("polished.mp4"), at: at, play: playing) } else { scene = now2 }
            if !menuOpen { tell("checkmark", done, act: "Undo") { self.undo() } }
            return true
        }
        let w = anchor.flatMap { a in edit.words.first { $0.no == a } ?? edit.words.first { $0.no > a } }
        if shot || cut { present(w.map { finished(max(0, $0.s - 2)) } ?? (whole != nil ? 0 : at)) } else { scene = now2; if let w { seek(finished(max(0, w.s - 2))) }; go() }
        // What didn't fit as they asked is said, once
        let fits = (off.isEmpty ? Scene.unseen(now2, next).filter { !Scene.unseen(before, old.plan).contains($0) } : off) + now2.notes.filter { !was.contains($0) }
        let long = tooLong(t.edit.out, t.look.net).flatMap { tooLong(old.edit.out, old.look.net) == $0 ? nil : $0 }
        if let long { tell("exclamationmark.circle", "\(done) · \(long)", act: "Undo", ms: 12000) { self.undo() }; return true }
        tell("checkmark", fits.first.map { "\(done) · \($0)" } ?? done, act: "Undo", ms: fits.isEmpty ? 5000 : 10000) { self.undo() }
        return true
    }
    func undo() {
        if libraryOpen {
            if let back = libraryPast.popLast() { tell("arrow.uturn.backward", "Back as it was", ms: 3000); back() } else { tell("info.circle", "Nothing to undo", ms: 3000) }
            return
        }
        if state == .camera { undoNotes(); return }
        guard state == .result, idle, var t = take else { return }
        guard let last = t.past.popLast() else { tell("info.circle", "Nothing to undo", ms: 3000); resume(); return }
        if let f = last.voice { for x in Studio.askFiles(f) { try? FM.removeItem(at: t.file("asked/" + x)) } }
        AI.Talk(t.dir).note("They undid the last change\(last.done.isEmpty ? "" : " («\(last.done)»)"): the video is back to how it was before it")
        let at = now
        do {
            hold0()
            if last.grew {
                try move(t.file("o\(last.v).mp4"), t.file("original.mp4")); try? FM.removeItem(at: t.file("pauses.json"))
                if there(t.file("o\(last.v).json")) { try move(t.file("o\(last.v).json"), t.file("pauses.json")) }
            }
            if last.cut { try move(t.file("h\(last.v).json"), t.file("edit.json")); let f = t.edit.failed; t.edit = numbered(try Engine.edit(t.file("edit.json"))); t.edit.failed = f }
            // The video as it was: kept whole, or (further back) made again
            let again = last.shot && !there(t.file("h\(last.v).mp4"))
            if last.shot, !again { try move(t.file("h\(last.v).mp4"), t.file("polished.mp4")) }
            t.plan = last.plan.flatMap { try? J.parse($0) }.map { Plan(j: $0) }
            if t.look.net != last.look.net { kept.look.net = last.look.net }
            t.look = last.look; t.shown += 1
            if let s = last.std { kept.standard = s }
            try t.save(); take = t
            if again {
                let b = Busy("Going back…"), u = t
                busy = b; player.pause(); playing = false
                b.task = Task {
                    defer { if busy === b { busy = nil } }
                    do {
                        try? FM.removeItem(at: u.file("polished.next.mp4"))
                        try await render(u, Scene(u.edit, u.plan, u.look), "edit.json", u.file("polished.next.mp4"), captions: nil, ends: u.plan?.layout.pastes, pieces: u.file("pieces")) { p in if p > 0.02 { b.pct = p; self.tick += 1 } }
                        try move(u.file("polished.next.mp4"), u.file("polished.mp4"))
                        busy = nil; present(max(0, min(at, u.edit.out - 2) - 2))
                    } catch { Measure.problem("undo", error, recovered: false); busy = nil; present(at); tell("questionmark.circle", "Couldn’t make it again · Try undo once more") }
                }
            } else { present(max(0, min(at, t.edit.out - 2) - 2)) }
            Done.add(t.dir) { $0.undone += 1 }
            let mins = max(0, min(1_000_000, Int((Date().timeIntervalSince1970 - (Double(last.v) ?? 0) / 1000) / 60))), what = last.ask
            Measure.track("ask_reversed", ["take_id": Measure.id(t.id), "minutes": mins].merging(what.map { ["ask_id": $0] } ?? [:]) { $1 })
            // Just asked, and undone: was it us?
            if let what, mins < 10 { tell("arrow.uturn.backward", "Back as it was", act: "Not what I asked", ms: 8000) { Measure.track("told_us", ["kind": "not_asked", "ask_id": what]); self.tell("checkmark", "Thanks, noted", act: "Tell us", ms: 8000) { self.feedback("not_asked", ask: what) } } }
            else { tell("arrow.uturn.backward", "Back as it was") }
        } catch { Measure.problem("undo", error, recovered: false); note("couldn’t undo: \(error.localizedDescription)"); present(at); tell("questionmark.circle", "Couldn’t undo it · No changes") }
    }
    func retry() {
        guard state == .result, idle, let t = take else { return }
        let b = Busy("Editing…"), asked = kept.notes
        busy = b; player.pause(); playing = false
        b.task = Task {
            defer { if busy === b { busy = nil } }
            do {
                try? FM.removeItem(at: t.file("talk.json"))   // edited again from the start: a new conversation
                let p = try await edited(t.edit, asked, before: "", talk: AI.Talk(t.dir), told: toldOf(t.dir), saying: saying(b))
                b.text = "Polishing…"; tick += 1
                if try await change([], nil, plan: p, whole: p, done: "Edited", b) { kept.notes.removeAll { x in !x.all && asked.contains(x) }; learn(p.said); summary() }
            } catch {
                let gone = error is CancellationError || Task.isCancelled
                if busy === b { busy = nil }
                if !gone { Measure.problem("edit", error, recovered: false); note("couldn’t edit the take: \(error.localizedDescription)") }
                resume()
                tell("questionmark.circle", gone ? "Canceled · No changes" : AI.freeWhy(error.localizedDescription) ?? (!AI.ready ? "Claude Code isn’t installed" : "Couldn’t edit it · No changes"), act: "Try again", ms: 0) { self.retry() }
            }
        }
    }
    /// Ready to record: it's for the next video, or for all of them
    func before(_ said: String, _ b: Busy) async throws {
        // The same assembler as when recording and correcting, without a video yet: it takes note
        var a = try await AI.json(beforeAsk(said, kept.notes, images, shortcuts: shortcuts), stage: "before", system: prompt("assembler") + Measure.lacksText)
        lack = Measure.missing(a, "before")
        if let n = a["net"]?.s, n.hasPrefix("other:") {
            guard let k = try await shape(n, saying(b)) else { busy = nil; Measure.track("missing", ["what": "other_network", "part": false, "when": "before"]); asked("not_found", "no_shape"); nothing(noShape); return }
            a["net"] = .str(k)
        }
        var r = planned(a, kept.notes, standard: standard, pics: pics, images: images)
        asking?.kind = r.net ? "format" : !r.seek.isEmpty ? "search" : r.all || r.notes.contains { $0.all } ? "always" : "next"
        if let no = r.no { busy = nil; asked(lack.any ? "cannot" : "not_understood"); nothing(no, tell: lack.other); return }
        if !r.app.isEmpty { busy = nil; asked("done"); app(r.app); return }
        if r.notes.isEmpty, r.forget.isEmpty, r.look == nil, r.lang.isEmpty, r.std == nil, r.seek.isEmpty, r.shortcuts == nil { busy = nil; asked("done"); tell("checkmark", r.done); return }
        if !r.seek.isEmpty {
            let (ids, missed) = try await bring(r.seek, saying(b))
            if let m = missed.first { busy = nil; asked("not_found", "not_found"); nothing("Couldn’t find “\(m.name)”"); return }
            r.shortcuts = r.shortcuts.map { withIds([$0], ids)[0] }
            if r.shortcuts == nil, r.notes.isEmpty, r.forget.isEmpty, r.look == nil, r.lang.isEmpty, r.std == nil { busy = nil; learn(["search"]); if let n = images.first(where: { ids.values.contains($0.id) }) { tell("photo", "“\(n.name)” in your images\(kept.tips ? " · While recording, say “show \(n.name) on the right”" : "")", ms: 7000) }; return }
        }
        if let sc = r.shortcuts, r.notes.isEmpty, r.forget.isEmpty, r.look == nil, r.lang.isEmpty, r.std == nil { busy = nil; asked("done"); reshortcut(sc); return }
        notesPast.append(kept)
        if let s = r.std { standard = s }
        kept.notes.removeAll { r.forget.contains($0.id) }
        kept.notes += r.notes.enumerated().map { Note(id: "n\(stamp())\($0)", text: $1.text, all: $1.all) }
        var done = r.done
        if r.shortcuts == nil, let h = reuseHint(r.reuse) { done += " · " + h }
        if var l = r.look {
            if r.all, let w = gaveWay(kept.look, l) { done += " · " + w }
            // The shape is kept until they say another
            if let n = l.net { kept.netSaid = true; kept.look.net = n; l.net = nil; resized(format) }
            if !l.isEmpty { if r.all { kept.look = readable(kept.look.with(l), l) } else { kept.nextLook = l.over(kept.nextLook) } }
        }
        if !r.lang.isEmpty { kept.lang = r.lang }
        if let sc = r.shortcuts { shortcuts = reshortcuts(shortcuts, sc) }
        asked("done")
        learn([r.net ? "format" : r.all || r.notes.contains { $0.all } ? "always" : "next"])
        busy = nil
        tell("checkmark", done, act: "Undo") { self.undoNotes() }
    }
    func undoNotes() {
        guard let w = notesPast.popLast() else { tell("info.circle", "Nothing to undo", ms: 3000); return }
        kept.notes = w.notes; kept.look = w.look; kept.nextLook = w.nextLook; kept.lang = w.lang; kept.standard = w.standard; kept.shortcuts = w.shortcuts
        resized(format); tell("arrow.uturn.backward", "Back as it was")
    }
    /// Another microphone or camera, as Claude says it: "next" (the following one) or words of its name
    func device(_ kind: AVMediaType, _ said: String) {
        devicesChanged()
        let all = kind == .audio ? audioNames : videoNames, chosen = kind == .audio ? kept.audio : kept.video, what = kind == .audio ? "microphone" : "camera"
        if said == "next" {
            guard all.count > 1 else { tell("questionmark.circle", "There is only one \(what)"); return }
            use(kind, all[((all.firstIndex { plain($0) == plain(chosen) } ?? 0) + 1) % all.count]); return
        }
        let w = plain(said).split(separator: " ").map(String.init).filter { $0.count > 2 }
        let fits = all.filter { n in w.allSatisfy { plain(n).contains($0) } }
        if fits.count == 1 { use(kind, fits[0]) } else if said == "mac" { use(kind, all.first { plain($0).has("macbook|imac|facetime|built") } ?? "") } else { tell("questionmark.circle", "Can’t find that \(what)") }
    }
    func speak(_ l: String) {
        let again = languageAsked
        kept.lang = l; languageOpen = false
        if let again, l != "auto" { polish(again.id, again.length); return }
        tell("globe", l == "auto" ? "Language: automatic" : "You speak \(Studio.languageName(l))", ms: 3000)
    }
    /// The ones offered: English, Spanish, the ones this Mac is set to, and the one chosen
    static var languages: [String] {
        var out: [String] = []
        for l in ["en", "es"] + Locale.preferredLanguages.map({ String($0.prefix(2)) }) + [Studio.shared.kept.lang] where l != "auto" && !l.isEmpty && !out.contains(l) { out.append(l) }
        return out
    }
    static func languageName(_ l: String) -> String { Locale(identifier: "en").localizedString(forLanguageCode: l)?.capitalized ?? l }
    /// As it calls itself (Deutsch, Français)
    static func nativeName(_ l: String) -> String { Locale(identifier: l).localizedString(forLanguageCode: l)?.capitalized ?? languageName(l) }
    /// Every language this Mac writes down: the Mac's own first, then by name
    static func heardLanguages() async -> [String] {
        let codes = Set(await SpeechTranscriber.supportedLocales.compactMap { $0.language.languageCode?.identifier })
        let mine = languages.filter { codes.contains($0) || codes.isEmpty }
        return mine + codes.subtracting(mine).sorted { languageName($0) < languageName($1) }
    }
}

/// Roger's two sounds when it listens: two soft notes going up when it starts, going down when it's got it
@MainActor enum Chime {
    private static var sounds: [String: NSSound] = [:]
    static func play(_ name: String) {
        if sounds[name] == nil, let u = Bundle.main.url(forResource: name, withExtension: "wav") { sounds[name] = NSSound(contentsOf: u, byReference: true) }
        guard let n = sounds[name] else { return }
        n.stop(); n.play()
    }
}

extension Studio {
    /// What's kept of one thing asked while editing: its voice, and the film of their face with when it began
    static func askFiles(_ voice: String) -> [String] { let b = (voice as NSString).deletingPathExtension; return [voice, b + ".mov", b + ".json"] }
}
