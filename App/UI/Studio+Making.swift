import AppKit
import CryptoKit
import Foundation

// The making of a video: what they asked Roger, each order as a moment (App/Core/Making.swift decides it,
// Engine/Making.swift draws it). Made once, kept beside the take while nothing in it changes.
extension Studio {
    enum Making: Equatable { case none, working(Double), ready(URL), failed(String) }

    /// When there is one: a video with something asked of Roger in it, as it's shown
    var makingAvailable: Bool { state == .result && !original && busy == nil && (take?.plan?.kind.contains("order") == true || !(take.map(editAsks) ?? []).isEmpty) }
    /// What was asked holding Space and is still in the video (undone ones aren't), with its sound
    func editAsks(_ t: Take) -> [EditAsk] {
        t.past.compactMap { p in
            guard let v = p.voice, let said = p.said, there(t.file("asked/" + v)) else { return nil }
            var a = EditAsk(voice: t.file("asked/" + v).path, words: p.words ?? [], said: said, at: p.at)
            let b = (v as NSString).deletingPathExtension, mov = t.file("asked/" + b + ".mov")
            if there(mov), let d = try? Data(contentsOf: t.file("asked/" + b + ".json")), let j = try? JSONDecoder().decode([String: Double].self, from: d), let o = j["offset"] { a.film = mov.path; a.filmAt = o }
            return a
        }
    }

    func openMaking() {
        guard let t = take, makingAvailable else { return }
        makingOpen = true; makingWatchedAt = []
        makingTell("opened")
        if case .working = making { return }
        let s = Scene(t.edit, t.plan, t.look)
        // Asked while editing: the video as it was right before each (its plan, its look, its cuts then), drawn as the final is
        var asks = editAsks(t), befores: [(file: URL, edit: String, scene: Scene)] = []
        for i in asks.indices {
            guard let p = t.past.firstIndex(where: { $0.voice.map { t.file("asked/" + $0).path } == asks[i].voice }) else { continue }
            var editFile = "edit.json"
            for k in stride(from: t.past.count - 1, through: p, by: -1) where t.past[k].cut { editFile = "h\(t.past[k].v).json" }
            guard let e = try? numbered(Engine.edit(t.file(editFile))) else { continue }
            let plan = t.past[p].plan.flatMap { try? J.parse($0) }.map { Plan(j: $0) }
            let f = t.file("making-before-\(i).mp4")
            befores.append((f, editFile, Scene(e, plan, t.past[p].look))); asks[i].before = f.path
        }
        for i in asks.indices where i + 1 < asks.count { asks[i].after = asks[i + 1].before }
        guard let pieces = makingOf(t.edit, t.plan ?? Plan(), s.spec, asks: asks) else { making = .failed("Nothing was asked of Roger in this video"); return }
        // The same video and the same moments: the one already made
        let out = t.file("making.mp4"), keyFile = t.file("making.key")
        let key = Insecure.MD5.hash(data: encoded(pieces) + encoded(s.spec) + encoded(t.look) + encoded(t.edit.segments)).map { String(format: "%02x", $0) }.joined()
        if there(out), (try? String(contentsOf: keyFile, encoding: .utf8)) == key { making = .ready(out); return }
        making = .working(0)
        let from = Date()
        makingTask = Task {
            let dir = t.file("making-captions"), final = t.file("making-final.mp4"), prog = t.file("making.progress")
            defer { try? FM.removeItem(at: dir); try? FM.removeItem(at: final); try? FM.removeItem(at: prog); for b in befores { try? FM.removeItem(at: b.file) } }
            do {
                // The final as it would be exported, captions in it; then the making of over it
                try? FM.removeItem(at: dir); try FM.createDirectory(at: dir, withIntermediateDirectories: true)
                try await captions(s, dir) { self.making = .working($0 * 0.04) }
                let n = Double(befores.count + 1)
                try await render(t, s, "edit.json", final, captions: dir) { self.making = .working(0.04 + $0 * 0.46 / n) }
                for (i, b) in befores.enumerated() {
                    let bd = t.file("making-captions-\(i)"); defer { try? FM.removeItem(at: bd) }
                    try? FM.removeItem(at: bd); try FM.createDirectory(at: bd, withIntermediateDirectories: true)
                    try await captions(b.scene, bd) { _ in }
                    try await render(t, b.scene, b.edit, b.file, captions: bd) { self.making = .working(0.04 + (Double(i + 1) + $0) * 0.46 / n) }
                }
                let spec = MakingSpec(final: final.path, raw: t.file("original.mp4").path, out: out.path, progress: prog.path, pieces: pieces)
                try encoded(spec).write(to: t.file("making.json"), options: .atomic)
                try? FM.removeItem(at: prog)
                try await withThrowingTaskGroup(of: Void.self) { g in
                    g.addTask { _ = try await Engine.run(["making", t.file("making.json").path], seconds: max(600, t.edit.duration * 6)) }
                    g.addTask { @MainActor in
                        while true {
                            try await Task.sleep(for: .milliseconds(250))
                            if let p = (try? String(contentsOf: prog, encoding: .utf8)).flatMap({ Double($0.trimmed) }) { self.making = .working(0.5 + min(1, p) * 0.5) }
                        }
                    }
                    defer { g.cancelAll() }
                    try await g.next()
                }
                try key.write(to: keyFile, atomically: true, encoding: .utf8)
                making = .ready(out)
                makingTell("made", ["seconds": span(from), "moments": pieces.filter { $0.kind == "hold" }.count], t)
            } catch {
                if Task.isCancelled { making = .none; return }
                making = .failed("Couldn’t make it. Try again in a moment")
                Measure.problem("making_of", error, recovered: false); note("couldn’t make the making of: \(error.localizedDescription)")
                makingTell("failed", ["seconds": span(from), "moments": pieces.filter { $0.kind == "hold" }.count], t)
            }
        }
    }
    // Measured by video: offered → opened → made → watched (25, 50, 90 %) → share → shared, and where to
    func makingTell(_ did: String, _ more: [String: Any] = [:], _ on: Take? = nil) {
        guard let t = on ?? take else { return }
        Measure.track("making_of", ["take_id": Measure.id(t.id), "did": did].merging(more) { $1 })
    }
    /// The button was there for this video: counted once
    func makingOffered() { if let t = take, makingSeen.insert(t.id).inserted { makingTell("shown") } }
    /// How far it's been watched, the first time through each time it's opened
    func makingWatched(_ f: Double) { for p in [25, 50, 90] where f * 100 >= Double(p) && makingWatchedAt.insert(p).inserted { makingTell("watched", ["percent": p]) } }

    /// The Mac's own way to share, from the button: AirDrop, Messages, Mail…
    func shareMaking(_ from: NSView?) {
        guard case .ready(let url) = making, let t = take, let v = from else { return }
        // Sent with a name that says what it is, not the take's file
        let dir = FM.temporaryDirectory.appendingPathComponent("Roger share/\(t.id)"), named = dir.appendingPathComponent("Making of.mp4")
        try? FM.removeItem(at: dir); try? FM.createDirectory(at: dir, withIntermediateDirectories: true)
        if (try? FM.linkItem(at: url, to: named)) == nil { try? FM.copyItem(at: url, to: named) }
        let item = there(named) ? named : url
        makingTell("share")
        let sharer = MakingSharer { [weak self] did, to in self?.makingTell(did, ["to": to], t) }
        makingSharer = sharer
        let picker = NSSharingServicePicker(items: [item]); picker.delegate = sharer
        picker.show(relativeTo: v.bounds, of: v, preferredEdge: .minY)
    }

    func closeMaking() {
        makingOpen = false
        // Half made, it's not kept: next time it starts again
        if case .working = making { makingTask?.cancel(); making = .none }
        if case .failed = making { making = .none }
    }
}

/// What became of a share: where it went, and whether it went
final class MakingSharer: NSObject, NSSharingServicePickerDelegate, NSSharingServiceDelegate {
    let told: (String, String) -> Void
    private var to = "other"
    init(_ told: @escaping (String, String) -> Void) { self.told = told }
    func sharingServicePicker(_ p: NSSharingServicePicker, delegateFor s: NSSharingService) -> NSSharingServiceDelegate? { to = Self.place(s); return self }
    func sharingService(_ s: NSSharingService, didShareItems items: [Any]) { told("shared", to) }
    func sharingService(_ s: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        if (error as NSError).code != NSUserCancelledError { told("share_failed", to) }
    }
    /// The service by what the Mac calls it inside ("com.apple.share.AirDrop.send"), never by its title, which is in their language
    static func place(_ s: NSSharingService) -> String {
        let id = String(describing: s).lowercased()
        for (k, v) in [("airdrop", "airdrop"), ("messages", "messages"), ("mail", "mail"), ("notes", "notes"), ("iphoto", "photos"), ("photos", "photos")] where id.contains(k) { return v }
        return "other"
    }
}
