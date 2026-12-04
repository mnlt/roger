import AppKit
import AVFoundation
import NaturalLanguage
import SwiftUI


// Their images, dropped or found, and the keys
extension Studio {
    // MARK: their images — dropped on the window, called by what they are

    func put(_ p: Picture) { var l = kept.images.filter { $0.id != p.id }; l.append(p); kept.images = l.sorted { $0.order < $1.order } }
    func add(_ files: [URL]) {
        if let v = files.first(where: { Import.kinds.contains($0.pathExtension.lowercased()) }) { importVideo(v); return }
        let good = files.filter { Pictures.kinds.contains($0.pathExtension.lowercased()) }
        if good.isEmpty { if !files.isEmpty { tell("info.circle", "Only images, MP4 and MOV") }; return }
        let base = String(Int(Date().timeIntervalSince1970 * 1000), radix: 36), ids = good.indices.map { "i\(base)\($0)" }
        awaited += ids
        Task {
            var ok: [Picture] = []
            await withTaskGroup(of: (String, Picture?).self) { g in
                for (f, id) in zip(good, ids) {
                    g.addTask {
                        guard let m = try? await Pictures.read(f, Home.picture(id), Home.small(id)) else { return (id, nil) }
                        let n = Pictures.nameOf(f.lastPathComponent)
                        return (id, Picture(id: id, name: n.isEmpty ? "Image" : n, text: m.text, file: f.lastPathComponent, w: m.w, h: m.h, alpha: m.alpha))
                    }
                }
                for await (id, p) in g { awaited.removeAll { $0 == id }; if let p { put(p); ok.append(p); see(p) } else { Measure.problem("picture", "other"); note("couldn’t read an image") } }
            }
            let bad = files.count - ok.count
            if ok.isEmpty { tell("questionmark.circle", good.count == 1 ? "Couldn’t read \(good[0].lastPathComponent)" : "Couldn’t read them") }
            else { tell("photo", "\(ok.count == 1 ? "1 image ready" : "\(ok.count) images ready")\(bad > 0 ? " · \(bad) not read" : ok.count == 1 && kept.tips ? " · Say “show \(ok[0].name.lowercased()) on the right”" : "")", ms: 7000) }
        }
    }
    func see(_ p: Picture) {
        if p.video != nil { return }
        looking.insert(p.id)
        Task {
            defer { looking.remove(p.id) }
            do {
                let a = try await Pictures.look(p)
                guard var x = images.first(where: { $0.id == p.id }) else { return }
                x.about = a.about
                if x.name == "Image", !x.renamed, !a.name.isEmpty { x.name = a.name.capitalFirst }
                put(x)
            } catch { Measure.problem("look", error); note("couldn’t look at \(p.file): \(error.localizedDescription)") }
        }
    }
    func rename(_ id: String, _ name: String) { let n = name.trimmed.upTo(40); guard !n.isEmpty, var x = images.first(where: { $0.id == id }), x.name != n else { return }; x.name = n; x.renamed = true; put(x) }
    func drop(_ id: String) {
        guard let x = images.first(where: { $0.id == id }) else { return }
        kept.images.removeAll { $0.id == id }
        // Its file stays: undoing, or a video that had it, still finds it
        tell("trash", "“\(x.name)” removed", act: "Undo") { self.put(x) }
    }
    func pick() {
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.allowedContentTypes = [.image]
        if p.runModal() == .OK { add(p.urls) }
    }
    /// What's asked of the web, into their images: by what Claude called it, and what wasn't found
    func bring(_ list: [Wanted], _ saying: (String) -> Void) async throws -> ([String: String], [Wanted]) {
        var ids: [String: String] = [:], missed: [Wanted] = []
        // All that's asked, never fewer: they're searched at once. The same image asked again (a pizza each time
        // "pizza" is said) is searched once, and each one that asked for it gets it
        var wanted: [Wanted] = [], sameAs: [String: [String]] = [:]
        // Written the same; an emoji is only symbols, which plain() leaves empty: those, as they are
        func same(_ a: String, _ b: String) -> Bool { let x = plain(a), y = plain(b); return x.isEmpty || y.isEmpty ? a.trimmed == b.trimmed : x == y }
        for w in list {
            if let first = wanted.first(where: { $0.type == w.type && same($0.search, w.search) && $0.other == w.other }) { sameAs[first.id, default: []].append(w.id) }
            else { wanted.append(w) }
        }
        let base = String(Int(Date().timeIntervalSince1970 * 1000), radix: 36)
        if wanted.isEmpty { return (ids, missed) }
        saying(wanted.count == 1 ? "Searching for “\(wanted[0].name)”…" : "Searching for \(wanted.count) images…")
        let skips = wanted.map { w in images.first { $0.id == w.other }.map { [$0.from ?? ""] + $0.not } ?? [] }
        try await withThrowingTaskGroup(of: (Int, Search.Got?).self) { g in
            for (i, w) in wanted.enumerated() {
                g.addTask {
                    do { return (i, w.type == "emoji" ? try await Search.emoji(w.search, "i\(base)\(i)") : try await Search.find(w, skip: skips[i].filter { !$0.isEmpty })) }
                    catch is CancellationError { throw CancellationError() } catch { Measure.problem("search", error); note("searching \(w.name): \(error.localizedDescription)"); return (i, nil) }
                }
            }
            for try await (i, got) in g {
                let w = wanted[i], id = "i\(base)\(i)"
                guard let got else { missed.append(w); continue }
                // As it comes: what's see-through stays see-through
                try move(got.png, Home.picture(id)); try move(got.jpg, Home.small(id))
                put(Picture(id: id, name: w.name, about: got.about.isEmpty && w.type == "emoji" ? "Emoji \(got.found.title) (\(w.what))" : got.about, text: w.type == "emoji" ? "" : got.made.text, file: got.found.title, w: got.made.w, h: got.made.h, alpha: got.made.alpha, from: got.found.from, not: skips[i]))
                ids[w.id] = id
                for other in sameAs[w.id] ?? [] { ids[other] = id }
            }
        }
        try Task.checkCancellation()
        return (ids, missed)
    }
    func know(_ ids: [String]) async { for x in images where ids.contains(x.id) && x.focus == nil { if let k = try? await Pictures.know(x) { put(k) } } }
    /// The crops asked for by what's in the image, found: each op gets its place; and what isn't there, said
    func crop(_ ops0: [J], _ plan: Plan?, _ saying: (String) -> Void) async throws -> ([J], [String]) {
        var ops = ops0, missed: [String] = [], jobs: [(i: Int, id: String, what: String, name: String)] = [], used: [String] = []
        for i in ops.indices {
            guard var c = ops[i]["set"]?["crop"]?.o else { continue }
            let was = ops[i]["op"]?.s == "adjust" ? plan?.layout.changes.first { $0.id == ops[i]["id"]?.s } : nil, id = was?.piece ?? ops[i]["piece"]?.text ?? ""
            c["box"] = nil
            if let name = images.first(where: { $0.id == id })?.name ?? plan?.pics[id]?.name {
                used.append(id)
                if let q = c["what"]?.s?.trimmed.upTo(100) {
                    c["what"] = .str(q)
                    if q.isEmpty { c["box"] = .null }
                    else if was?.props["crop"]?["what"]?.s == q, let b = was?.props["crop"]?["box"] { c["box"] = b }
                    else { jobs.append((i, id, q, name)) }
                }
            }
            var props = ops[i]["set"]!; props["crop"] = .obj(c); ops[i]["set"] = props
        }
        // One of them may have been there since before this was known
        await know(used)
        if !jobs.isEmpty { saying(jobs.count == 1 ? "Finding “\(jobs[0].what)” in the image…" : "Finding what to crop…") }
        for j in jobs {
            let key = "\(j.id) \(plain(j.what))"
            if found[key] == nil { found[key] = .some(try await Pictures.find(j.id, j.what)) }
            if let b = found[key] ?? nil { var props = ops[j.i]["set"]!, c = props["crop"]!; c["box"] = boxJ(b); props["crop"] = c; ops[j.i]["set"] = props }
            else { missed.append("Can’t see “\(j.what)” in “\(j.name)”") }
        }
        return (ops, missed)
    }

    // MARK: hands. Space: less than 0.3 s is a tap; more, they're talking to it

    func tap() { if welcome { start(); return }; if message != nil || cardOpen { return }; switch state { case .camera: record(); case .recording: pause(); case .result: toggle(); default: break } }
    func escape() {
        if holding != nil { release(off: true) } else if writing != nil { endWriting() } else if makingOpen { closeMaking() } else if Notices.shared.reading != nil { Notices.shared.endReading() } else if trayOpen { trayOpen = false } else if usageOpen { usageOpen = false } else if languageOpen { languageOpen = false } else if askOpen { askOpen = false } else if pmfOpen { answerPMF("skipped") } else if libraryOpen { if renaming != nil { renaming = nil } else { libraryOpen = false } } else if shortcutsOpen { if busy != nil { cancel() } else { shortcutsOpen = false } } else if menuOpen { menuOpen = false } else if trayOpen { trayOpen = false }
        else if state == .working || busy != nil { cancel() } else if message?.other != nil { answer(false) } else if original { compare() } else if state == .camera { backToTake() }
    }
}
