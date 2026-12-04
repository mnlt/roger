import AVFoundation
import CoreImage
import Foundation
import NaturalLanguage
import Speech
import Vision

// MARK: polishing

let HOP = 0.005

struct Loudness {
    var db: [Double]; var thr: Double; var islands: [Span]
    init(_ pcm: [Float]) {
        let hop = 80, win = 320
        // Rumble out (a one-pole high-pass at about 90 Hz)
        var hp = [Float](repeating: 0, count: pcm.count); var px: Float = 0, py: Float = 0
        for i in 0..<pcm.count { py = 0.965 * (py + pcm[i] - px); px = pcm[i]; hp[i] = py }
        var d = [Double]()
        var i = 0
        while i < pcm.count {
            let a = max(0, i + hop / 2 - win / 2), b = min(pcm.count, i + hop / 2 + win / 2)
            var sum = 0.0
            if a < b { for k in a..<b { sum += Double(hp[k] * hp[k]) } }
            d.append(10 * log10(sum / Double(max(1, b - a)) + 1e-12))
            i += hop
        }
        db = d
        let sorted = d.sorted()
        let speech = sorted.isEmpty ? -20 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.92))]
        let floor = sorted.isEmpty ? -70 : max(sorted[Int(Double(sorted.count) * 0.06)], speech - 50)
        thr = floor + 0.3 * (speech - floor)
        var isl = [Span](); var start = -1
        for k in 0...d.count {
            let on = k < d.count && d[k] > thr
            if on && start < 0 { start = k }
            if !on && start >= 0 { isl.append(Span(s: Double(start) * HOP, e: Double(k) * HOP)); start = -1 }
        }
        var merged = [Span]()
        for x in isl {
            if let l = merged.last, x.s - l.e < 0.08 { merged[merged.count - 1].e = x.e } else { merged.append(x) }
        }
        islands = merged.filter { $0.e - $0.s >= 0.04 }
    }
    /// The quietest moment between two times
    func quietest(_ a: Double, _ b: Double) -> Double {
        let i = max(0, Int(a / HOP)), j = min(db.count - 1, Int(b / HOP))
        if i >= j { return (a + b) / 2 }
        var best = i, v = Double.infinity
        for k in i...j {
            let p = (db[max(0, k - 2)] + db[max(0, k - 1)] + db[k] + db[min(db.count - 1, k + 1)] + db[min(db.count - 1, k + 2)]) / 5
            if p < v - 0.01 { v = p; best = k }
        }
        return (Double(best) + 0.5) * HOP
    }
    func level(_ x: Span) -> Double {
        let i = max(0, Int(x.s / HOP)), j = min(db.count - 1, Int(x.e / HOP))
        return i >= j ? -120 : db[i...j].max()!
    }
}

func norm(_ t: String) -> String {
    let f = t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US")).lowercased()
    return String(f.filter { $0.isLetter || $0.isNumber })
}
let fillerRE = try! NSRegularExpression(pattern: "^(e+h+m*|e+m+|h*m{2,}|h+m+|m+|e+|u+m+|u+h+m*|a+h+m*|e+r+m*)$")
func isFiller(_ t: String) -> Bool { let n = norm(t); return fillerRE.firstMatch(in: n, range: NSRange(n.startIndex..., in: n)) != nil }
func overlap(_ a: Span, _ b: Span) -> Double { max(0, min(a.e, b.e) - max(a.s, b.s)) }


/// Where the recording was paused: a cut like any other, with its change of framing
func split(_ list: [Span], _ pauses: [Double]) -> [Span] {
    list.flatMap { g -> [Span] in
        var out = [Span](), from = g.s
        for p in pauses where p > from + 0.1 && p < g.e - 0.1 { out.append(Span(s: from, e: p)); from = p }
        return out + [Span(s: from, e: g.e)]
    }
}
func pausesOf(_ video: URL) -> [Double] {
    (try? JSONDecoder().decode([Double].self, from: Data(contentsOf: video.deletingLastPathComponent().appendingPathComponent("pauses.json")))) ?? []
}
/// Each cut changes the framing a little; a change of order doesn't: its soft zoom does
func framed(_ edit: Edit, _ was: Edit? = nil) -> [Int] {
    if was == nil, let f = edit.frames, f.count == edit.segments.count { return f }
    var out = [Int]()
    let joins = edit.joins ?? []
    for i in edit.segments.indices { out.append(i == 0 ? 0 : joins.contains(i) ? out[i - 1] : out[i - 1] == 0 ? 1 : 0) }
    guard let was else { return out }
    // What was there stays as it was; only where two that looked the same now meet, the shorter one changes
    let before = framed(was)
    var old = [Bool](repeating: false, count: out.count)
    for (i, g) in edit.segments.enumerated() {
        if let j = was.segments.indices.max(by: { overlap(was.segments[$0], g) < overlap(was.segments[$1], g) }), overlap(was.segments[j], g) > (g.e - g.s) * 0.5 { out[i] = before[j]; old[i] = true }
    }
    func length(_ i: Int) -> Double { edit.segments[i].e - edit.segments[i].s }
    for i in out.indices.dropFirst() where out[i] == out[i - 1] && !joins.contains(i) {
        // Two that already met like this keep it
        if old[i] && old[i - 1] && was.segments.indices.dropFirst().contains(where: { before[$0] == before[$0 - 1] && abs(was.segments[$0].s - edit.segments[i].s) < 0.01 && abs(was.segments[$0 - 1].e - edit.segments[i - 1].e) < 0.01 }) { continue }
        let c = old[i] != old[i - 1] ? (old[i] ? i - 1 : i) : length(i) < length(i - 1) ? i : i - 1
        let sides = [c - 1, c + 1].filter { out.indices.contains($0) }.map { out[$0] }
        out[c] = [0, 1, 2].first { !sides.contains($0) } ?? 2
    }
    return out
}

func polish(_ pcm: [Float], _ lang: String, _ all: [Word], _ choices: Choices? = nil, _ pauses: [Double] = []) -> Edit {
    let dur = Double(pcm.count) / 16000
    let L = Loudness(pcm)
    if all.isEmpty || L.islands.isEmpty {
        return Edit(language: lang, duration: dur, out: dur, fillers: 0, silences: 0, repeats: 0,
                    segments: split([Span(s: 0, e: dur)], pauses), words: [], heard: all, speech: false)
    }
    // Each word's main stretch of sound
    func main(_ w: Word) -> Int {
        let r = Span(s: w.s, e: w.e)
        var best = 0, v = -1.0
        for (i, x) in L.islands.enumerated() { let o = overlap(x, r); if o > v { v = o; best = i } }
        if v > 0.01 { return best }
        let c = (w.s + w.e) / 2
        return L.islands.indices.min { a, b in
            func d(_ x: Span) -> Double { max(0, max(x.s - c, c - x.e)) }
            return d(L.islands[a]) < d(L.islands[b])
        }!
    }
    // Their times, on what really sounds: rounded ones lean into the silence
    var ws = all
    for i in ws.indices {
        let x = L.islands[main(ws[i])]
        var s = max(ws[i].s, x.s), e = min(ws[i].e, x.e)
        if e - s < 0.03 { s = max(x.s, min(s, x.e - 0.06)); e = max(s + 0.06, e) }
        ws[i].s = s; ws[i].e = e
    }
    for i in ws.indices where i == 0 || main(all[i]) != main(all[i - 1]) {
        let x = L.islands[main(all[i])]
        // The first word of a stretch starts where the sound does
        if ws[i].s - x.s < 0.6 { ws[i].s = x.s; ws[i].e = max(ws[i].e, x.s + 0.06) }
    }
    let home = all.map(main)
    let filler = all.map { $0.f == true || isFiller($0.text) }

    var dropIsland = Set<Int>(); var fillers = 0; var gone = Set<Int>()
    // The silences asked back, each from one word to the next
    let gaps = (choices?.gaps ?? []).filter { $0 >= 0 && $0 <= ws.count }.map { Span(s: $0 == 0 ? 0 : (ws[$0 - 1].s + ws[$0 - 1].e) / 2, e: $0 == ws.count ? dur : (ws[$0].s + ws[$0].e) / 2) }
    // A sound between pauses that the Mac heard as no word at all: a hum it didn't write down, or a breath
    for (k, x) in L.islands.enumerated() where !dropIsland.contains(k) && !gaps.contains(where: { $0.s <= x.s + 0.01 && x.e <= $0.e + 0.01 }) {
        if x.e - x.s > 0.9 || zip(all, ws).contains(where: { overlap($0.p == true ? Span(s: $0.s, e: $0.e) : Span(s: $1.s, e: $1.e), x) > 0.04 }) || home.contains(k) { continue }
        let before = k == 0 ? 9 : x.s - L.islands[k - 1].e, after = k == L.islands.count - 1 ? 9 : L.islands[k + 1].s - x.e
        if before < 0.2 || after < 0.2 { continue }
        dropIsland.insert(k)
        if L.level(x) > L.thr + 12 && x.e - x.s > 0.12 { fillers += 1 }
    }

    // What Claude cut, word by word
    let idx = Array(ws.indices)
    var dead = [Bool](repeating: false, count: idx.count)
    var cuts = [Span](); var repeats = 0
    func edge(_ p: Int) -> Double {                      // the quietest moment just before word p
        if p >= idx.count { return dur }
        let w = ws[idx[p]]
        let mid = (w.s + w.e) / 2
        let prev = idx[p] > 0 ? (ws[idx[p] - 1].s + ws[idx[p] - 1].e) / 2 : 0
        return L.quietest(max(prev, w.s - 0.25), min(mid, w.s + 0.06))
    }
    var slips = 0, asides = 0
    for c in choices?.cuts ?? [] where c.a >= 0 && c.a < c.b && c.b <= idx.count {
        for q in c.a..<c.b { dead[q] = true }
        if c.k == "filler" { fillers += 1 } else if c.k == "repetition" { repeats += 1 } else if c.k == "order" { asides += 1 } else if c.k != "cut" { slips += 1 }
        // A word the transcriber only imagined has no sound of its own: it leaves the captions only
        let s = edge(c.a), e = edge(c.b)
        if e - s > 0.08 { cuts.append(Span(s: s, e: e)) }
    }
    for (q, i) in idx.enumerated() where dead[q] { gone.insert(i) }
    cuts.sort { $0.s < $1.s }
    for i in ws.indices where filler[i] && cuts.contains(where: { $0.s <= ws[i].s + 0.02 && $0.e >= ws[i].e - 0.02 }) { gone.insert(i) }

    // What's kept: the stretches of sound, less all that
    struct Piece { var s: Double; var e: Double }
    var pieces = [Piece]()
    for (k, x) in L.islands.enumerated() where !dropIsland.contains(k) {
        var parts = [Piece(s: x.s, e: x.e)]
        for c in cuts {
            parts = parts.flatMap { q -> [Piece] in
                if c.e <= q.s || c.s >= q.e { return [q] }
                var r = [Piece]()
                if c.s > q.s { r.append(Piece(s: q.s, e: c.s)) }
                if c.e < q.e { r.append(Piece(s: c.e, e: q.e)) }
                return r
            }
        }
        pieces.append(contentsOf: parts.filter { $0.e - $0.s > 0.035 })
    }
    let kept = ws.indices.filter { !gone.contains($0) }
    guard let f = kept.first, let l = kept.last else {
        return Edit(language: lang, duration: dur, out: dur, fillers: 0, silences: 0, repeats: 0,
                    segments: [Span(s: 0, e: dur)], words: [], heard: all, speech: false)
    }
    pieces = pieces.filter { $0.e > ws[f].s && $0.s < ws[l].e }
    if pieces.isEmpty { pieces = [Piece(s: ws[f].s, e: ws[l].e)] }

    let removed = cuts + dropIsland.map { L.islands[$0] }
    var segs = [Span](); var silences = 0
    func stays(_ a: Double, _ b: Double) -> Bool { gaps.contains { let m = (a + b) / 2; return $0.s - 0.02 <= m && m <= $0.e + 0.02 } }
    // The air before and after never reaches into what was cut
    let before = removed.filter { $0.s < pieces[0].s - 0.001 && $0.e <= pieces[0].s + 0.02 }.map { min($0.e, pieces[0].s) }.max() ?? 0
    let end = pieces.last!.e, after = removed.filter { $0.e > end + 0.001 && $0.s >= end - 0.02 }.map { max($0.s, end) }.min() ?? dur
    var open = f == 0 && stays(0, pieces[0].s) ? 0 : max(before, pieces[0].s - 0.2)
    for i in 0..<(pieces.count - 1) {
        let a = pieces[i].e, b = pieces[i + 1].s
        let holes = removed.filter { $0.e > a - 0.001 && $0.s < b + 0.001 }.sorted { $0.s < $1.s }
        var t = a, gaps = [Double]()
        for h in holes { gaps.append(max(0, h.s - t)); t = max(t, h.e) }
        gaps.append(max(0, b - t))
        let total = gaps.reduce(0, +)
        if holes.isEmpty && (total <= 0.6 || choices?.hush == true || stays(a, b)) { continue }
        silences += gaps.filter { $0 > 0.6 }.count
        let target = min(total, 0.25)
        // More after a word than before the next one: endings fade, beginnings don't
        var tail = min(gaps.first!, target * 0.56), head = min(gaps.last!, target - tail)
        tail = min(gaps.first!, target - head)
        if tail > 0.09 { tail = L.quietest(a + tail - 0.03, a + min(gaps.first!, tail + 0.03)) - a }
        if head > 0.09 { head = b - L.quietest(b - min(gaps.last!, head + 0.03), b - head + 0.03) }
        segs.append(Span(s: open, e: a + tail)); open = b - head
    }
    segs.append(Span(s: open, e: l == ws.count - 1 && stays(pieces.last!.e, dur) ? dur : min(after, pieces.last!.e + 0.2)))
    segs = split(segs.filter { $0.e - $0.s > 0.02 }, pauses)

    let asSaid = segs
    // Told to go in another order: the runs of words that stay together, each with its own stretch of the take
    var line = kept, joins = [Int](), starts = Set<Int>()
    if let asked = choices?.order {
        let stay = Set(kept), want = asked.filter { stay.contains($0) }
        if want != kept && want.count == kept.count && Set(want) == stay {
            let place = Dictionary(uniqueKeysWithValues: kept.enumerated().map { ($1, $0) })
            var runs = [[Int]]()
            for i in want {
                if let l = runs.last?.last, place[i]! == place[l]! + 1 { runs[runs.count - 1].append(i) } else { runs.append([i]) }
            }
            var moved = [Span]()
            for (n, r) in runs.enumerated() {
                let a = place[r.first!]!, b = place[r.last!]!
                let lo = a == 0 ? 0 : edge(kept[a]), hi = b + 1 == kept.count ? dur : edge(kept[b + 1])
                let sound = pieces.filter { $0.e > lo + 0.01 && $0.s < hi - 0.01 }
                let from = max(lo, max(lo, sound.first?.s ?? lo) - 0.11), to = min(hi, min(hi, sound.last?.e ?? hi) + 0.14)
                let mine = segs.map { Span(s: max($0.s, from), e: min($0.e, to)) }.filter { $0.e - $0.s > 0.02 }
                // A step back or a step over words that come later: that's where it shows
                let jump = n > 0 && !mine.isEmpty && (a < place[runs[n - 1].last!]! || kept[(place[runs[n - 1].last!]! + 1)..<a].contains { w in !want[..<want.firstIndex(of: r[0])!].contains(w) })
                if jump { joins.append(moved.count); starts.insert(r[0]) }
                moved.append(contentsOf: mine)
            }
            segs = moved; line = want
        }
    }

    // The words that stay, when they sound in the result
    var words = [Word]()
    let zooms = Set(choices?.zooms ?? [])
    for i in line {
        var at = 0.0, put: (Double, Double)?
        var best = 0.0
        for g in segs {
            let o = overlap(g, Span(s: ws[i].s, e: ws[i].e))
            if o > best { best = o; put = (at + max(ws[i].s, g.s) - g.s, at + min(ws[i].e, g.e) - g.s) }
            at += g.e - g.s
        }
        if let q = put { words.append(Word(text: choices?.fixes[String(i)] ?? all[i].text, s: max(q.0, words.last?.s ?? 0), e: q.1, c: all[i].c, z: zooms.contains(i) ? true : choices?.still?.contains(i) == true ? nil : all[i].z, x: choices?.moves?[String(i)], j: starts.contains(i) ? true : nil, n: i, k: choices?.power?[String(i)])) }
    }
    // Said once, seen twice: the stretch of the take again, where they asked; the rest moves on after it
    for c in choices?.copies ?? [] {
        let src = kept.filter { $0 >= c.a && $0 <= c.b }
        guard let f = src.first, let l = src.last else { continue }
        let lo = edge(f), hi = kept.first { $0 > l }.map(edge) ?? dur
        let sound = pieces.filter { $0.e > lo + 0.01 && $0.s < hi - 0.01 }
        let from = max(lo, (sound.first?.s ?? lo) - 0.11), to = min(hi, (sound.last?.e ?? hi) + 0.14)
        let mine = asSaid.map { Span(s: max($0.s, from), e: min($0.e, to)) }.filter { $0.e - $0.s > 0.02 }
        if mine.isEmpty { continue }
        let D = mine.reduce(0) { $0 + $1.e - $1.s }
        // Where it goes: the quiet just before that word, in the result
        var k = segs.count, T = segs.reduce(0) { $0 + $1.e - $1.s }
        if c.at == -1 { k = 0; T = 0 }
        else if c.at >= 0, let w = words.first(where: { $0.n == c.at }) {
            var acc = 0.0
            for (i, g) in segs.enumerated() {
                let len = g.e - g.s
                if w.s < acc + len - 1e-6 {
                    let S = max(g.s, min(g.e, edge(c.at)))
                    if S - g.s < 0.02 { k = i; T = acc }
                    else { segs[i] = Span(s: g.s, e: S); segs.insert(Span(s: S, e: g.e), at: i + 1); k = i + 1; T = acc + S - g.s; joins = joins.map { $0 > i ? $0 + 1 : $0 } }
                    break
                }
                acc += len
            }
        } else if c.at >= 0 { continue }
        segs.insert(contentsOf: mine, at: k)
        joins = joins.map { $0 >= k ? $0 + mine.count : $0 }
        if k > 0 { joins.append(k) }
        if k + mine.count < segs.count { joins.append(k + mine.count) }
        for i in words.indices where words[i].s >= T - 1e-6 { words[i].s += D; words[i].e += D }
        // Its words, where they sound in the copy
        var copied = [Word]()
        for i in src {
            guard let o = words.first(where: { $0.n == i }) else { continue }
            var at = 0.0, put: (Double, Double)?, best = 0.0
            for g in mine {
                let v = overlap(g, Span(s: ws[i].s, e: ws[i].e))
                if v > best { best = v; put = (at + max(ws[i].s, g.s) - g.s, at + min(ws[i].e, g.e) - g.s) }
                at += g.e - g.s
            }
            if let q = put { var x = o; x.s = T + q.0; x.e = T + q.1; x.j = copied.isEmpty ? true : nil; x.x = nil; copied.append(x) }
        }
        if let n = words.firstIndex(where: { $0.s >= T + D - 1e-6 }) { words[n].j = true }
        words.append(contentsOf: copied); words.sort { $0.s < $1.s }
    }
    joins = Array(Set(joins)).sorted()
    return Edit(language: lang, duration: dur, out: segs.reduce(0) { $0 + $1.e - $1.s }, fillers: max(0, fillers), silences: silences,
                repeats: repeats, segments: segs, words: words, heard: all, speech: true, slips: slips, ai: choices != nil, joins: joins.isEmpty ? nil : joins, asides: asides)
}
