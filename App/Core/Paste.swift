import Foundation

// Their videos, pasted into this one like text: the whole of one or the stretch of it that's said (by its words), at the start,
// at the end or right before a word of this one. The gallery keeps each video's words with their
// times for that. What's pasted keeps its own captions and pieces: nothing of this video is drawn over it.

/// A video of their gallery in this one. place: start, end or before (before the word before). from, to: its words; none, all of it
struct Pasted: Equatable {
    var video: String; var place: String; var before: Int? = nil; var from: Int? = nil; var to: Int? = nil
    var j: J {
        var o = Obj([("video", .str(video)), ("where", .str(place))])
        if let before { o["before"] = .num(Double(before)) }
        if let from { o["from"] = .num(Double(from)) }
        if let to { o["to"] = .num(Double(to)) }
        return .obj(o)
    }
    init(video: String, place: String, before: Int? = nil, from: Int? = nil, to: Int? = nil) { self.video = video; self.place = place; self.before = before; self.from = from; self.to = to }
    init?(j: J) {
        guard let v = j["video"]?.s, let d = j["where"]?.s, ["start", "end", "before"].contains(d) else { return nil }
        video = v; place = d; before = j["before"]?.int; from = j["from"]?.int; to = j["to"]?.int
        if d == "before", before == nil { return nil }
    }
}
/// A word of a gallery video, in its own time
struct ClipWord: Codable, Equatable { var t: String; var s: Double; var e: Double }

/// Where each pasted stretch goes in this video's own time (at: before what of it), and what of the clip: a to b, in its time
struct PasteSpan: Equatable { var at: Double; var a: Double; var b: Double; var video: String; var len: Double { b - a } }
func pasteSpans(_ edit: Edit, _ pastes: [Pasted], _ images: [Picture]) -> [PasteSpan] {
    var out: [PasteSpan] = []
    for p in pastes {
        guard let v = images.first(where: { $0.id == p.video }), let d = v.video, d > 0 else { continue }
        var a = 0.0, b = d
        // A stretch: from its first word to its last, with a breath either side
        if let w = v.words, !w.isEmpty, let f = p.from ?? p.to, w.indices.contains(f) {
            let t = min(max(p.to ?? w.count - 1, f), w.count - 1)
            a = max(0, w[f].s - 0.15); b = min(d, w[t].e + 0.25)
            if p.from == nil { a = 0 }
        }
        let at: Double
        switch p.place {
        case "start": at = -1
        case "end": at = .infinity
        default:
            guard let n = p.before, let w = edit.words.first(where: { $0.no == n }) else { continue }
            at = max(0, w.s - 0.1)
        }
        if b - a > 0.2 { out.append(PasteSpan(at: at, a: a, b: b, video: p.video)) }
    }
    return out.sorted { $0.at < $1.at }
}
/// This video's moment t, in the finished one (with what's pasted)
func finishedTime(_ t: Double, _ spans: [PasteSpan]) -> Double { t + spans.filter { $0.at <= t && $0.at.isFinite }.map(\.len).reduce(0, +) }
/// A moment of the finished video, in this one's own time; nil while a pasted one plays
func ownTime(_ t: Double, _ spans: [PasteSpan]) -> Double? {
    var off = 0.0
    for s in spans where s.at.isFinite {
        let start = max(0, s.at) + off
        if t < start { break }
        if t < start + s.len { return nil }
        off += s.len
    }
    return t - off
}
/// The same, and while a pasted one plays, where it went in
func ownTimeNear(_ t: Double, _ spans: [PasteSpan]) -> Double {
    if let x = ownTime(t, spans) { return x }
    var off = 0.0
    for s in spans where s.at.isFinite { let start = max(0, s.at) + off; if t < start + s.len { return max(0, s.at) }; off += s.len }
    return t
}
