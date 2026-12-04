import AppKit
import AVFoundation
import NaturalLanguage
import SwiftUI


// The result: playing it, comparing, more of the same video, and export
extension Studio {
    // MARK: the result

    var now: Double { let t = player.currentTime().seconds; return t.isFinite ? t : 0 }
    var long: Double { let d = player.currentItem?.duration.seconds ?? 0; return d.isFinite ? d : 0 }
    /// Keeps the frame on screen until the next video has its own
    func hold0() {
        guard let o = output, player.currentItem != nil, let p = o.copyPixelBuffer(forItemTime: player.currentTime(), itemTimeForDisplay: nil) else { return }
        let i = CIImage(cvPixelBuffer: p)
        still(Studio.ink.createCGImage(i, from: i.extent))
    }
    static let ink = CIContext()
    func load(_ u: URL, at: Double = 0, play: Bool) {
        // Its own name each time: what's shown is never an old copy of the same file
        hold0()
        let item = AVPlayerItem(asset: AVURLAsset(url: u)), out = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        item.add(out); output = out
        player.replaceCurrentItem(with: item)
        if at > 0 { player.seek(to: CMTime(seconds: at, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
        if play { player.play() } else { player.pause() }
        playing = play
    }
    func show(_ at: Double = 0) { guard let t = take else { return }; load(t.file(original ? "original.mp4" : "polished.mp4"), at: at, play: !stopped) }
    func present(_ at: Double = 0, still: Bool = false) {
        guard let t = take else { return }
        job = nil; importing = false; closeCamera(); original = false; picking = nil; stopped = still
        state = .result
        kept.take = t.id; kept.showing = true; kept.pending = false
        scene = Scene(t.edit, t.plan, t.look)
        resized(format); show(at)
    }
    func go() { stopped = false; kept.stopped = nil; player.play(); playing = true }
    func resume() { if state == .result, !stopped { player.play(); playing = true } }
    func toggle() {
        guard state == .result, busy == nil, holding == nil, message == nil, !cardOpen else { return }
        flash += 1
        if playing { stopped = true; player.pause(); playing = false; kept.stopped = now } else { go() }
    }
    func seek(_ t: Double) { let d = long; if d > 0 { player.seek(to: CMTime(seconds: t.within(0, d - 0.05), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) } }
    func scrub(_ on: Bool) { if on { wasPlaying = playing; player.pause(); playing = false } else if wasPlaying, state == .result, idle { player.play(); playing = true } }
    var canSeek: Bool { state == .result && busy == nil && holding == nil && long > 0 }
    func compare() { guard state == .result, idle else { return }; untell(); original.toggle(); stopped = false; show() }
    func again() {
        guard idle, state == .result || (state == .camera && adding) else { return }
        leaving()
        adding = false; kept.showing = false; player.pause(); playing = false; untell(); original = false; state = .camera; cameraError = false
        resized(format); openCamera()
    }
    func backToTake() { guard state == .camera, let t = take, t.edit.speech || t.edit.duration > 0, session == nil else { return }; adding = false; message = nil; untell(); present(still: true) }
    func choose(_ which: String, _ c: String) {
        guard idle else { return }
        let p = which == "text" ? LookPatch(text: c, off: false) : LookPatch(back: c, off: false)
        if (which == "text" ? look.text : look.back) == c, !look.off { return }
        // The video on screen, and from now on
        let l = readable(look.with(p), p)
        kept.look.text = l.text; kept.look.back = l.back; kept.look.off = false
        guard state == .result, let t = take else { return }
        let b = Busy("Changing the color…"); b.quiet = true; busy = b
        Task {
            do { try await change([], LookPatch(text: l.text, back: l.back, off: false), plan: t.plan ?? rawPlan(t.edit, standard), done: "\(which == "text" ? "Text" : "Background"): \((COLOR_NAMES[c] ?? "").lowercased())", b) } catch { Measure.problem("color", error); note("color: \(error.localizedDescription)") }
            if busy === b { busy = nil }
        }
    }

    // MARK: more of the video there is

    func more() {
        guard hasTake, idle, !adding, state == .result || state == .camera else { return }
        player.pause(); playing = false; untell(); original = false; cameraError = false; message = nil
        adding = true; state = .camera
        resized(format); openCamera()
    }
    func grow(_ t0: Take, _ dir: URL, _ length: Double) {
        var t = t0
        let whole = dir.appendingPathComponent("whole")
        take = t; adding = false; state = .working; working = "Saving…"; player.pause(); playing = false
        openCamera()
        kept.showing = true; kept.more = dir.lastPathComponent; kept.moreLength = length
        job = Task {
            do {
                if !there(dir.appendingPathComponent("original.mp4")) { try await Engine.run(["join", dir.path], seconds: 120) }
                working = "Listening to the new part…"
                try await listen(dir, length, t.edit.speech && ["es", "en"].contains(t.edit.language) ? t.edit.language : kept.lang)
                let edit = numbered(try Engine.edit(dir.appendingPathComponent("edit.json")))
                if !edit.speech { kept.more = nil; present(); tell("questionmark.circle", "No words heard in the new part · No changes", ms: 8000); return }
                working = "Joining it…"
                try? FM.removeItem(at: whole); try FM.createDirectory(at: whole, withIntermediateDirectories: true)
                try FM.linkItem(at: t.file("original.mp4"), to: whole.appendingPathComponent("part000.mp4")); try FM.linkItem(at: dir.appendingPathComponent("original.mp4"), to: whole.appendingPathComponent("part001.mp4"))
                try await Engine.run(["join", whole.path], seconds: 180)
                for f in (try? FM.contentsOfDirectory(atPath: t.dir.path)) ?? [] where f.hasPrefix("pic-") { try? FM.linkItem(at: t.file(f), to: whole.appendingPathComponent(f)) }
                func pauses(_ d: URL) -> [Double] { (try? JSONDecoder().decode([Double].self, from: Data(contentsOf: d.appendingPathComponent("pauses.json")))) ?? [] }
                guard let d = pauses(whole).first else { throw Fail("the new part is empty") }
                try encoded(pauses(t.dir) + [d] + pauses(dir).map { $0 + d }).write(to: whole.appendingPathComponent("pauses.json"), options: .atomic)
                if !t.edit.speech {   // nothing had been edited: the two as one take
                    if let j = try? JSONEncoder().encode(toldOf(dir).map { Span(s: $0.s + d, e: $0.e + d) }) { try? j.write(to: t.file("told.json")) }
                    try move(whole.appendingPathComponent("original.mp4"), t.file("original.mp4")); try move(whole.appendingPathComponent("pauses.json"), t.file("pauses.json")); try? FM.removeItem(at: dir)
                    kept.more = nil; polish(t.id, d + edit.duration); return
                }
                await lookedAt()
                working = "Editing the new part…"
                var p: Plan
                do { p = try await edited(edit, kept.notes.filter(\.all), before: String(t.edit.words.map(\.text).joined(separator: " ").suffix(1500)), talk: AI.Talk(dir), told: toldOf(dir)) { self.working = $0 } }
                catch is CancellationError { throw CancellationError() } catch { try Task.checkCancellation(); Measure.problem("grow", error, recovered: false); note("couldn’t edit the new part: \(error.localizedDescription)"); p = rawPlan(edit) }
                let n = t.edit.heard.count; var next = growPlan(t.plan ?? rawPlan(t.edit, standard), p, n)
                var l = t.look; if !p.net.isEmpty { l.net = p.net }
                var all = t.edit
                all.where = nil; all.failed = nil; all.duration = d + edit.duration
                all.heard += edit.heard.map { var w = $0; w.n = nil; w.s += d; w.e += d; return w }
                working = "Polishing…"
                try encoded(all).write(to: whole.appendingPathComponent("edit.json"), options: .atomic)
                var w = t; w.dir = whole
                var made = try await recut(w, try decided(all.heard, next, same: true), "edit.json")
                made = try await knowFace(w, made, next, l, "edit.json")
                next = await placeFree(w, made, next, l) ?? next
                // Its pieces where the take keeps them: the new take, moved there, is the same file
                try await render(w, Scene(made, next, l), "edit.json", w.file("polished.mp4"), captions: nil, ends: next.layout.pastes, pieces: t.file("pieces")) { self.working = "Polishing… \(Int($0 * 100))%" }
                try Task.checkCancellation()
                let v = stamp(), longer = made.out - t.edit.out
                player.replaceCurrentItem(with: nil)
                t.past = Array((t.past + [Past(v: v, cut: true, shot: true, grew: true, plan: t.plan?.j.json, look: t.look, done: "Continued")]).suffix(20))
                try move(t.file("original.mp4"), t.file("o\(v).mp4")); if there(t.file("pauses.json")) { try move(t.file("pauses.json"), t.file("o\(v).json")) }
                try move(t.file("edit.json"), t.file("h\(v).json")); try move(t.file("polished.mp4"), t.file("h\(v).mp4"))
                for f in (try? FM.contentsOfDirectory(atPath: whole.path)) ?? [] where f.has("^(original\\.mp4|polished\\.mp4|pauses\\.json|edit\\.json|faces\\.json|pic-.*)$") { if f.hasPrefix("pic-"), there(t.file(f)) { continue }; try move(whole.appendingPathComponent(f), t.file(f)) }
                t.edit = made; t.plan = next; t.look = l; t.shown += 1
                try t.save()
                Done.add(t.dir) { $0.continued += 1; if !p.net.isEmpty { $0.said = true } }
                kept.more = nil; if !p.net.isEmpty { kept.look.net = p.net; kept.netSaid = true }
                try? FM.removeItem(at: dir)
                take = t
                present(made.words.first { $0.no >= n }.map { max(0, $0.s - 1.5) } ?? 0)
                let no = p.missed + p.doubts.map { $0.why.sub("[.\\s]+$", "") }
                tell(no.isEmpty ? "checkmark" : "questionmark.circle", no.first ?? "\(clock(longer)) more in your video", act: "Undo", ms: no.isEmpty ? 8000 : 15000) { self.undo() }
                learn(p.said)
            } catch {
                let gone = error is CancellationError || Task.isCancelled
                if !gone { Measure.problem("grow", error, recovered: false); note("couldn’t add the new part: \(error.localizedDescription)") } else { kept.more = nil }
                take = t0; present()
                tell("questionmark.circle", gone ? "The new part is saved, not added" : isFull(error) ? "The disk is full · The new part is saved" : "Couldn’t add it · It’s saved", act: gone ? "Add" : "Try again", ms: 0) { self.grow(t0, dir, length) }
            }
        }
    }
    func cancel() { if let b = busy { b.task?.cancel(); return }; if state == .working { job?.cancel() } }

    // MARK: export

    func export() {
        guard state == .result, idle, let t = take else { return }
        if original { original = false; show() }
        // What Roger had just said (a change and its Undo) waits: it's said again after "Exported"
        let now: Told? = self.told, had = now.map { (icon: $0.icon, text: $0.text, act: $0.act, ms: 5000, then: $0.then) }
        exporting = true; exported = 0; menuOpen = false; untell(); toldNext = had
        let from = Date()
        func told(_ ok: Bool, _ w: String) { Measure.track("exported", ["take_id": Measure.id(t.id), "ok": ok, "why": w, "seconds": span(from), "net": t.look.net.isEmpty ? "none" : t.look.net, "changes": t.past.count]) }
        Task {
            defer { exporting = false }
            do {
                let s = Scene(t.edit, t.plan, t.look), dir = t.file("captions")
                try? FM.removeItem(at: dir); try FM.createDirectory(at: dir, withIntermediateDirectories: true)
                try await captions(s, dir) { self.exported = $0 * 0.1 }
                // Built next to the take, then moved: a half-made video never shows in Movies
                let made = t.file("export.mp4")
                try await render(t, s, "edit.json", made, captions: dir, ends: t.plan?.layout.pastes) { self.exported = 0.1 + $0 * 0.9 }
                let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH.mm"
                let movies = ProcessInfo.processInfo.environment["ROGER_HOME"] != nil ? Home.root : FM.urls(for: .moviesDirectory, in: .userDomainMask)[0], base = "Video \(f.string(from: Date()))"
                var out = movies.appendingPathComponent(base + ".mp4"), n = 2
                while FM.fileExists(atPath: out.path) { out = movies.appendingPathComponent("\(base) \(n).mp4"); n += 1 }
                try FM.createDirectory(at: movies, withIntermediateDirectories: true)
                try FM.moveItem(at: made, to: out)
                try? FM.removeItem(at: dir)
                exporting = false; told(true, "none")
                Done.add(t.dir) { $0.exports += 1 }; facts("exported"); journeyExported(t); learnExported(t); learn(["exported"])
                kept.exported = (kept.exported ?? 0) + 1
                if (kept.exported ?? 0) >= 3, kept.askedPMF != true { Task { try? await Task.sleep(for: .seconds(2.5)); for _ in 0..<120 where self.told != nil { try? await Task.sleep(for: .milliseconds(250)) }; if self.idle, !self.cardOpen, self.state == .result { self.pmfOpen = true } } }
                if ProcessInfo.processInfo.environment["ROGER_HOME"] == nil { NSWorkspace.shared.activateFileViewerSelecting([out]) }
                if let l = tooLong(t.edit.out, t.look.net) { tell("exclamationmark.circle", "Exported · \(l)", ms: 12000) } else { tell("checkmark", "Exported · In Movies") }
            } catch {
                exporting = false; told(false, Measure.why(error)); Measure.problem("export", error, recovered: false); note("couldn’t export: \(error.localizedDescription)"); player.pause(); playing = false
                say("Couldn’t export", isFull(error) ? "The disk is full. Free up some space and try again." : "Your take is still here: try again.", "Back", { self.resume() })
            }
        }
    }
    /// The pictures the engine burns in: a band for each lit word, and each drawing
    func captions(_ s: Scene, _ dir: URL, _ progress: (Double) -> Void) async throws {
        struct Shot: Codable { var s: Double; var e: Double; var y: Double; var png: String }
        struct Over: Codable { var shots: [Shot]; var sprites: [SpriteSpec] }
        let shots = s.look.off ? [] : s.shots, all = Double(max(1, shots.count + s.over.count))
        for (i, q) in shots.enumerated() {
            if let d = canvas(s.F.w, BAND.h, { drawCaption($0, q, s.look, q.cx, BAND.h - BAND.foot) }).flatMap(pngData) { try d.write(to: dir.appendingPathComponent("c\(i).png")) }
            if i % 8 == 0 { progress(Double(i) / all); await Task.yield() }
        }
        for x in s.over { if let d = x.image.flatMap(pngData) { try d.write(to: dir.appendingPathComponent(x.file)) } }
        try encoded(Over(shots: shots.enumerated().map { Shot(s: $1.s, e: $1.e, y: s.F.h - $1.foot - BAND.foot, png: "c\($0).png") }, sprites: s.over.map(\.spec))).write(to: dir.appendingPathComponent("captions.json"))
    }
}
