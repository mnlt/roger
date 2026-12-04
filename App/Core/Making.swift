import Foundation

// The making of a video: what they asked Roger, while recording and while editing, each order as a moment.
// The video stops just before what the order changed; Roger listens (the order, as Roger would leave it:
// no fillers, no words said twice, no long pauses), and the change lands right there, and it goes on.
// This decides what goes in; the engine draws it (Engine/Making.swift), as the prototype in build/making-of.

/// The order and its words, before it's laid out
private struct Order { var at: Double; var raw: Double; var words: [Int]; var voice: String? = nil; var heard: [MakingWord] = []; var film: String? = nil; var filmAt = 0.0; var before: String? = nil; var after: String? = nil }
/// Asked while editing (holding Space): its sound, its words as they sound in it, and the word where its change landed
/// before: the video as it was right before it was asked; after: as it was right after (nil: the finished one)
struct EditAsk { var voice: String; var words: [MakingWord]; var said: String; var at: Int?; var film: String? = nil; var filmAt: Double = 0; var before: String? = nil; var after: String? = nil }

/// nil: nothing was asked of Roger in it
func makingOf(_ edit: Edit, _ plan: Plan, _ frame: FrameSpec, asks: [EditAsk] = []) -> [MakingPiece]? {
    let h = edit.heard, kind0 = plan.kind, out = edit.out
    let kind = kind0.count == h.count ? kind0 : [String](repeating: "", count: h.count)
    guard kind.contains("order") || !asks.isEmpty else { return nil }
    // The take as it's kept: each stretch, and where it starts in the result
    var kept: [(s: Double, e: Double, f0: Double)] = [], t = 0.0
    for g in edit.segments { kept.append((g.s, g.e, t)); t += g.e - g.s }
    // The orders: the words said to Roger in each stretch that was cut, wherever the cut is
    // What Roger couldn't do or wasn't sure of (its doubts: "I can't remind you where you were") never goes in a
    // moment that ends in Done: as if it had been done
    let undone = Set(plan.doubts.flatMap { $0.from <= $0.to ? Array($0.from...$0.to) : [] })
    func orderWords(_ a: Double, _ b: Double) -> [Int] { h.indices.filter { h[$0].s >= a - 0.05 && h[$0].e <= b + 0.05 && kind[$0] == "order" && !undone.contains($0) } }
    var orders: [Order] = [], prev = 0.0
    for k in kept {
        let w = orderWords(prev, k.s); if !w.isEmpty { orders.append(Order(at: k.f0, raw: h[w[0]].s, words: w) ) }
        prev = k.e
    }
    let last = orderWords(prev, edit.duration); if !last.isEmpty { orders.append(Order(at: out, raw: h[last[0]].s, words: last)) }
    let recorded = orders.count
    // What each order made, and where the result first shows it: the order goes right before it
    func token(_ s: String) -> String { plain(s).replacingOccurrences(of: "[^\\p{L}\\p{N}]", with: "", options: .regularExpression) }
    let shown = Dictionary(edit.words.compactMap { w in w.n.map { ($0, w.s) } }, uniquingKeysWith: { a, _ in a })
    func when(_ at: Int) -> Double? { shown.keys.filter { $0 >= at }.min().flatMap { shown[$0] } }
    var taken = Set<Int>()
    for at in Set(plan.layout.changes.compactMap(\.at).filter { $0 >= 0 }).sorted() where at < h.count {
        let name = token(h[at].text)
        let byName = orders.indices.first { !taken.contains($0) && orders[$0].words.contains { token(h[$0].text) == name } }
        let before = orders.indices.filter { !taken.contains($0) && orders[$0].raw < h[at].s && orders[$0].at > 0 }.max { orders[$0].raw < orders[$1].raw }
        guard let i = byName ?? before else { continue }
        taken.insert(i)
        if let s = when(at), s < orders[i].at { orders[i].at = s }
    }
    _ = recorded
    // Asked while editing: right before where its change landed (one for the whole video: at the start)
    for a in asks where !a.words.isEmpty || !a.said.isEmpty {
        let at = a.at.flatMap { when($0) } ?? 0
        let words = a.words.isEmpty ? a.said.split(separator: " ").enumerated().map { MakingWord(text: String($0.element), t: Double($0.offset) * 0.35) } : a.words
        orders.append(Order(at: min(at, out), raw: a.at.flatMap { h.indices.contains($0) ? h[$0].s : nil } ?? -1, words: [], voice: a.voice, heard: words, film: a.film, filmAt: a.filmAt, before: a.before, after: a.after))
    }
    if orders.isEmpty { return nil }
    // In the order it was made: what was asked while editing, in the order asked (each on the video as it was then, so
    // nothing already put goes away), going back in the video if it landed earlier; what was said recording, where it is
    let asked = orders.filter { $0.voice != nil }, said = orders.filter { $0.voice == nil }.sorted { $0.at < $1.at }
    var seq: [Order] = [], r = 0, cursor = 0.0
    for v in asked {
        if v.at >= cursor { while r < said.count, said[r].at <= v.at { seq.append(said[r]); r += 1 } }
        seq.append(v); cursor = v.at
    }
    orders = seq + said[r...]
    // Said at the same point, while recording: one moment (each asked while editing keeps its own: its own sound)
    var one: [Order] = []
    for o in orders { if let l = one.last, l.voice == nil, o.voice == nil, abs(l.at - o.at) < 0.01 { one[one.count - 1].words += o.words } else { one.append(o) } }
    // Laid out: where it stops (just before its change starts), the order as Roger would leave it, and on
    var pieces: [MakingPiece] = [], from = 0.0, idle = 0.1
    // The video as it is at this point of the making of: before the first thing asked while editing; the finished one after the last
    var now = asked.first?.before
    func add(_ p: MakingPiece) { var p = p; if p.video == nil, p.voice == nil { p.video = now }; pieces.append(p) }
    for o in one {
        let (ring, change) = changeAt(frame, o.at, out)
        let stop = max(0, min(o.at - 0.05, change.map { $0 - 0.1 } ?? .infinity, out - 0.05))
        if stop - from > 0.05 { add(MakingPiece(kind: "play", f0: from, f1: stop, idle: idle, after: pieces.last?.kind == "hold" ? true : nil)) }
        if let v = o.voice {
            // While they ask: the video as it was before (nothing of it there yet); then a moment of it as it was right after
            // (only that change), before the next; after the last, the finished video goes on
            var piece = MakingPiece(kind: "hold", f0: stop, idle: o.raw >= 0 ? o.raw : idle, words: o.heard, ring: ring, voice: v); piece.film = o.film; piece.filmAt = o.film == nil ? nil : o.filmAt; piece.video = o.before
            pieces.append(piece); from = stop   // the window: their face as they asked (or what they watched, if it wasn't filmed)
            now = o.after
            if let a = o.after { var shown = MakingPiece(kind: "play", f0: stop, f1: min(stop + 2.5, out), idle: idle, ring: ring, after: true); shown.video = a; pieces.append(shown); from = shown.f1 }
            continue
        }
        let (spans, words) = tidied(h, o.words)
        if spans.isEmpty { continue }
        add(MakingPiece(kind: "hold", f0: stop, idle: idle, spans: spans, words: words, ring: ring))
        idle = spans.last![1] - 0.1; from = stop
    }
    if out - from > 0.05 { add(MakingPiece(kind: "play", f0: from, f1: out, idle: idle, after: pieces.last?.kind == "hold" ? true : nil)) }
    // What the order changed is pointed at just after it, as it plays
    for i in pieces.indices where pieces[i].kind == "play" && pieces[i].after == true { pieces[i].ring = pieces[i - 1].ring }
    return pieces
}

/// What an order put on screen at a moment: what's new there, or where the camera went; and when it starts
private func changeAt(_ f: FrameSpec, _ at: Double, _ out: Double) -> ([Double]?, Double?) {
    let keys = f.stage, W = Double(f.w), H = Double(f.h)
    guard let k1 = keys.last(where: { $0.t <= at + 0.6 }) else { return (nil, nil) }
    let k0 = keys.last { $0.t <= at - 0.4 }
    let old = Set((k0?.pics ?? []).map(\.id)), new = k1.pics.filter { !old.contains($0.id) }.map(\.at)
    var r: [Double]
    if !new.isEmpty { r = [new.map { $0[0] }.min()!, new.map { $0[1] }.min()!, new.map { $0[0] + $0[2] }.max()!, new.map { $0[1] + $0[3] }.max()!] }
    else if let k0, k0.box != k1.box || k0.cam != k1.cam { let c = k1.box > 0.5 ? k1.cam : [0, 0, W, H]; r = [c[0], c[1], c[0] + c[2], c[1] + c[3]] }
    else { return (nil, nil) }
    let m = 28.0
    return ([max(m, r[0]), max(m, r[1]), min(W - m, r[2]), min(H - m, r[3])], k1.t)
}

/// An order as Roger would leave it: no fillers, no false starts, nothing said twice, no long pauses.
/// Its stretches of the take, and when each word sounds once they're put together
private func tidied(_ h: [Word], _ idx: [Int]) -> ([[Double]], [MakingWord]) {
    let w = idx.map { h[$0] }, t = w.map { plain($0.text).replacingOccurrences(of: "[^\\p{L}\\p{N}]", with: "", options: .regularExpression) }
    var keep = [Bool](repeating: true, count: w.count)
    for i in w.indices {
        if t[i].has("^(e+h*m*|u+h*m+|m+|a+h+)$") || t[i].isEmpty { keep[i] = false }
        // A false start: "total, totalmente"
        if i + 1 < w.count, t[i].count >= 3, t[i + 1] != t[i], t[i + 1].hasPrefix(t[i]) { keep[i] = false }
        // Heard over the word before, barely: it wasn't said
        if i > 0, w[i].c < 0.4, w[i].s < w[i - 1].e - 0.05 { keep[i] = false }
        // The same words twice in a row: the first goes
        for k in stride(from: 6, through: 1, by: -1) where i + 2 * k <= w.count && Array(t[i..<i + k]) == Array(t[(i + k)..<(i + 2 * k)]) && keep[i..<i + k].allSatisfy({ $0 }) {
            for j in i..<i + k { keep[j] = false }
        }
    }
    var spans: [[Double]] = []
    for (x, ok) in zip(w, keep) where ok {
        // A word held on too long was a hesitation: as long as it takes to say it
        let a = max(0, x.s - 0.06), b = min(x.e, x.s + max(0.3, 0.09 * Double(x.text.count) + 0.15)) + 0.06
        if let l = spans.last, a - l[1] < 0.12 { spans[spans.count - 1][1] = max(l[1], b) } else { spans.append([a, b]) }
    }
    var words: [MakingWord] = [], at = 0.0
    for s in spans {
        for (x, ok) in zip(w, keep) where ok && s[0] <= x.s + 0.001 && x.s < s[1] { words.append(MakingWord(text: x.text, t: at + x.s - s[0])) }
        at += s[1] - s[0]
    }
    return (spans, words)
}
