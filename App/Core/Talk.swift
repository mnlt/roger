import Foundation

// What the person says holding Space: the clear things are understood here, at once; the rest goes to Claude.

/// Where a phrase is said: first and last word
func findPhrase(_ heard: [Word], _ phrase: String, _ among: [Int]) -> [(Int, Int)] {
    let list = among.map { ($0, token(heard[$0].text)) }.filter { !$0.1.isEmpty }
    func look(_ bits: [String]) -> [(Int, Int)] {
        guard list.count >= bits.count else { return [] }
        return (0...(list.count - bits.count)).compactMap { a in
            let part = list[a..<a + bits.count]
            for (k, x) in part.enumerated() where x.1 != bits[k] || (k > 0 && x.0 <= list[a + k - 1].0) { return nil }
            return (part.first!.0, part.last!.0)
        }
    }
    let bits = plain(phrase).split(separator: " ").map { token(String($0)) }.filter { !$0.isEmpty }
    if bits.isEmpty { return [] }
    return look(bits)
}
struct ZoomMoment { var zoom: Bool; var ns: [Int]; var e: Double }
/// The zooms of the result, as they are seen: said twice in a row, it's one
func zoomMoments(_ words: [Word]) -> [ZoomMoment] {
    var out: [ZoomMoment] = []
    for w in words {
        if w.zoom { if let l = out.last, l.zoom, w.s - l.e < 1.91 { out[out.count - 1].ns.append(w.no); out[out.count - 1].e = w.e } else { out.append(ZoomMoment(zoom: true, ns: [w.no], e: w.e)) } }
        if let x = w.x, x != "return" { out.append(ZoomMoment(zoom: false, ns: [w.no], e: w.e)) }
    }
    return out
}
func sentences(_ words: [Word]) -> [[Int]] {
    var out: [[Int]] = [], s: [Int] = []
    for w in words { s.append(w.no); if w.text.has("[.?!…][\"»”]?$") { out.append(s); s = [] } }
    return s.isEmpty ? out : out + [s]
}
func runs(_ list: [Int]) -> [(Int, Int)] {
    var out: [(Int, Int)] = []
    for n in list.sorted() { if let l = out.last, n == l.1 + 1 { out[out.count - 1].1 = n } else { out.append((n, n)) } }
    return out
}
/// The network named in a few words, however the Mac wrote it
func netNamed(_ said: String) -> String? {
    let t = plain(said).replacingOccurrences(of: " ", with: "")
    if t.has("shorts?$|sorts$") { return "shorts" }
    if t.has("^(tik|tic|tick)(tok|toc|tock)$") { return "tiktok" }
    if t.has("reels?$|^rils?$|^instagram$") { return "reels" }
    if t.has("^(link|linke)d?in$") { return "linkedin" }
    if t.has("^you ?tube$") { return "youtube" }
    for (net, p) in [("x", "^(x|xcom|twitter)$"), ("reddit", "^(reddit|redit)$"), ("facebook", "^facebook$"), ("pinterest", "^pinterest$"), ("whatsapp", "^(whatsapp|whatsap)(status)?$"), ("stories", "^(instagram)?(stories|story)$"),
                     ("instagram", "^(instagram(feed|post))$"), ("vertical", "^vertical$"), ("horizontal", "^(horizontal|landscape)$"), ("square", "^square$"), ("portrait", "^portrait$")] where t.has(p) { return net }
    return nil
}
/// What was understood of something said about the result
struct Ask {
    var no: String? = nil, undo = false, original = false, kind = "", ops: [J] = [], look: LookPatch? = nil, all = false
    var always = "", std: Obj? = nil, seek: [Wanted] = [], doing = "", done = ""
    /// What the app does with the video, not in it: keep it in the gallery (its name), their shortcuts (new, changed, gone), export it
    var keep: String? = nil, shortcuts: J? = nil, export = false
    /// What they made looks like their own, for every video (a logo, an outro): the name it could be kept as
    var reuse: String? = nil
    /// The app's own: a new video, keep recording, the original, a card, the language
    var app = ""
    static func no(_ t: String) -> Ask { Ask(no: t) }
    static func ops(_ kind: String, _ ops: [J], _ doing: String, _ done: String) -> Ask { Ask(kind: kind, ops: ops, doing: doing, done: done) }
}
func op(_ name: String, _ more: (String, J)...) -> J { .obj(Obj([("op", .str(name))] + more)) }
func n(_ v: Int) -> J { .num(Double(v)) }
/// The take as it was said, nothing cut: what Claude's layout is made on, and a take it hasn't edited
func rawPlan(_ edit: Edit, _ standard: Obj = Obj()) -> Plan {
    var p = Plan()
    p.layout = Montage(std: standard); p.kind = Array(repeating: "", count: edit.heard.count); p.order = Array(edit.heard.indices)
    return p
}
/// A new plan with only these changes; the one given stays as it was
func applyOps(_ plan: Plan, _ ops: [J], _ heard: [Word]) throws -> Plan {
    var p = plan
    let count = heard.count
    for i in p.effects.indices where p.order.contains(p.effects[i].at) { p.effects[i].firm = true }
    func num(_ j: J?, _ most: Int? = nil) throws -> Int { guard let x = j?.int, x >= 0, x <= most ?? count - 1 else { throw Fail("outside the take") }; return x }
    func span(_ o: J) throws -> [Int] { let a = try num(o["from"]), b = try num(o["to"]); if b < a { throw Fail("outside the take") }; return Array(a...b) }
    func at0(_ j: J?) -> Int? { guard let j, !j.isNull, j != .str(""), let x = j.int, x >= 0 else { return nil }; return x }
    // Exactly that close: the "closer" said before no longer add up
    func plainAt(_ at: Int?) { for i in p.effects.indices where p.effects[i].kind == "zoom" && (at == nil || landing(p.effects[i], p.order) == at) { p.effects[i].more = nil } }
    func put(_ o: J) throws { try putChange(&p.layout, o, pics: p.pics, lists: p.lists, count) }
    func list(_ j: J?) throws -> Int { guard let i = j?.int, p.lists.indices.contains(i) else { throw Fail("unclear: which list") }; return i }
    func change(_ o: J) throws -> Int { guard let i = p.layout.changes.firstIndex(where: { $0.id == o["id"]?.s }) else { throw Fail("unclear: which change") }; return i }
    func point(_ x: J) throws -> Point { let s = try span(x), t = (x["text"]?.text ?? "").trimmed.upTo(80); if t.isEmpty { throw Fail("unclear: which point") }; return Point(from: s[0], to: s.last!, text: t.capitalFirst) }
    for o in ops {
        let name = o["op"]?.s ?? ""
        switch name {
        case "cut":
            let why = ["filler", "repetition", "slip", "order"].contains(o["kind"]?.s ?? "") ? o["kind"]!.s! : "cut"
            for i in try span(o) { if p.kind[i].isEmpty { p.kind[i] = why }; p.keep.removeAll { $0 == i } }
            let kind = p.kind; p.order.removeAll { !kind[$0].isEmpty }
        case "restore":
            for i in try span(o) {
                p.kind[i] = ""
                if !p.keep.contains(i) { p.keep.append(i) }
                if p.order.contains(i) { continue }
                var q = i - 1; while q >= 0, !p.order.contains(q) { q -= 1 }
                if q >= 0 { p.order.insert(i, at: p.order.firstIndex(of: q)! + 1) }
                else { var r = i + 1; while r < count, !p.order.contains(r) { r += 1 }; p.order.insert(i, at: r < count ? p.order.firstIndex(of: r)! : 0) }
            }
        case "move":
            let part = try span(o), before = try num(o["before"])
            if part.contains(before) || !p.order.contains(before) { throw Fail("unclear: before what") }
            let going = p.order.filter(part.contains)
            var rest = p.order.filter { !part.contains($0) }
            rest.insert(contentsOf: going, at: rest.firstIndex(of: before)!); p.order = rest
        // Said once, seen twice: before a word, at the start or at the end
        case "repeat":
            let part = try span(o), at: Int
            if let n = o["before"]?.int, n >= 0 { if !p.order.contains(n) || part.contains(n) { throw Fail("unclear: before what") }; at = n }
            else { at = (o["where"]?.s ?? "") == "end" ? -2 : -1 }
            if !part.contains(where: p.order.contains) { throw Fail("that part is cut") }
            p.copies.append(Copy(a: part.first!, b: part.last!, at: at))
        case "unrepeat":
            if let a = o["from"]?.int { p.copies.removeAll { $0.a <= a && a <= $0.b } } else { p.copies.removeAll() }
        case "zoom", "close", "return":
            let at = try num(o["at"])
            if !p.order.contains(at) { throw Fail("that word is cut") }
            if name == "zoom", heard[at].zoom, p.still.contains(at) { p.still.removeAll { $0 == at } }
            else {
                if name != "zoom" { let order = p.order; p.effects.removeAll { $0.kind != "zoom" && landing($0, order) == at } }
                p.effects.append(Effect(at: at, kind: name, firm: true, more: true))
            }
            if name != "return", let v = o["times"], v.isNull || cleanTimes(v) != nil {   // null: as close as always
                try put(.obj(Obj([("piece", .str("zoom")), ("at", n(at)), ("set", .obj(Obj([("times", v)])))]))); plainAt(at)
            }
        case "unzoom", "unmove":
            let at = try num(o["at"])
            p.layout.zooms[at]?["times"] = nil
            let order = p.order; p.effects.removeAll { ($0.kind == "zoom") == (name == "unzoom") && landing($0, order) == at }
            if name == "unzoom", heard[at].zoom, !p.still.contains(at) { p.still.append(at) }
        case "caption":
            let t = (o["text"]?.text ?? "").trimmed
            // One word per caption: a fix that isn't one is left out, quietly (the words are still right as heard)
            if !t.isEmpty, !t.has("\\s") { p.fixes[try num(o["n"])] = t }
        case "gap": let g = try num(o["n"], count); if !p.gaps.contains(g) { p.gaps.append(g) }
        case "ungap": let g = try num(o["n"], count); p.gaps.removeAll { $0 == g }; p.hush = false
        // The pieces: one more change, or only what's said of one there is
        case "set":
            let at = at0(o["at"]), id = o["piece"]?.text ?? ""
            if at != nil, !p.order.contains(try num(o["at"])) { throw Fail("that word is cut") }
            try put(o)
            let set = o["set"]?.o ?? Obj()
            if id == "zoom", set.has("times") { plainAt(at) }
        case "adjust":
            let i = try change(o), set = cleanSet(kindOf(p.layout.changes[i].piece), o["set"], p.pics), at = at0(o["at"]), secs = cleanSecs(o["seconds"])
            let ends = o["until"].flatMap { $0.isNull || $0 == .str("") ? nil : $0 }, edge = ["start", "end"].contains(o["with"]?.s ?? "")
            let copy = o["copy"]?.s.flatMap { ["copy", "original", "both"].contains($0) ? $0 : nil }
            if set.isEmpty, at == nil, ends == nil, secs == nil, !edge, copy == nil { throw Fail("unclear: what to set") }
            p.layout.changes[i].props = mix(p.layout.changes[i].props, set)
            if let copy { p.layout.changes[i].copy = copy == "both" ? nil : copy }
            if at != nil { p.layout.changes[i].at = try num(o["at"]); p.layout.changes[i].with = nil; p.layout.changes[i].after = nil }
            if edge { p.layout.changes[i].with = o["with"]?.s; p.layout.changes[i].at = nil; p.layout.changes[i].after = nil }
            if let ends { p.layout.changes[i].seconds = nil; p.layout.changes[i].until = (ends.n ?? 0) < 0 || (ends.int ?? 0) >= count ? nil : try num(ends) }   // past the last word: to the end
            if let secs { p.layout.changes[i].seconds = secs; p.layout.changes[i].until = nil }
        case "remove":
            // A change by its id, or a piece by its own (list:0): all of it
            let id = o["id"]?.s ?? ""
            if let i = p.layout.changes.firstIndex(where: { $0.id == id }) { p.layout.changes.remove(at: i) }
            else if p.layout.base[id] != nil || p.layout.changes.contains(where: { $0.piece == id }) { p.layout.base[id] = nil; p.layout.changes.removeAll { $0.piece == id } }
            else { throw Fail("unclear: which change") }
        // One image instead of another: wherever it is, however it is
        case "change":
            let a = o["to"]?.s ?? "", from = o["from"]?.s ?? ""
            if p.pics[a] == nil || from.isEmpty || kindOf(from) != "image" || a == from { throw Fail("unclear: which image") }
            let was = p.layout
            p.layout = swapPiece(p.layout, from, a)
            if p.layout == was { throw Fail("unclear: which image to change") }
            // The part that was seen of the other one means nothing in this one
            for i in p.layout.changes.indices where p.layout.changes[i].piece == a { p.layout.changes[i].props = cropFor(p.layout.changes[i].props) }
            if let b = p.layout.base[a]?.o { p.layout.base[a] = .obj(cropFor(b)) }
        // One of their videos, whole or a stretch (its words from..to), at the start, the end or before a word that stays
        case "paste":
            let d = o["where"]?.s ?? "end"
            guard ["start", "end", "before"].contains(d), let v = o["video"]?.s, !v.isEmpty else { throw Fail("unclear: which video") }
            var x = Pasted(video: v, place: d, from: o["from"]?.int, to: o["to"]?.int)
            if d == "before" { let n = try num(o["before"]); if !p.order.contains(n) { throw Fail("that word is cut") }; x.before = n }
            if d != "before" { p.layout.pastes.removeAll { $0.place == d } }
            p.layout.pastes.append(x)
        case "unpaste":
            let d = o["where"]?.s ?? ""
            if d.isEmpty { p.layout.pastes = [] } else { p.layout.pastes.removeAll { $0.place == d || $0.video == d } }
        case "hush": p.hush = true
        case "unhush": p.hush = false
        case "item", "unitem":
            let id = (o["id"]?.text ?? "").split(separator: ".").compactMap { Int($0) }, text = (o["text"]?.text ?? "").trimmed.upTo(80)
            guard id.count == 2, p.lists.indices.contains(id[0]), p.lists[id[0]].items.indices.contains(id[1]), name == "unitem" || !text.isEmpty else { throw Fail("unclear: which point") }
            if name == "unitem" { p.lists[id[0]].items[id[1]].off = true } else { p.lists[id[0]].items[id[1]].text = text.capitalFirst }
        case "unlist": let i = try list(o["list"]); for k in p.lists[i].items.indices { p.lists[i].items[k].off = true }
        // -1: it stays to the end (asked); a word: gone there
        case "until": let i = try list(o["list"]); p.lists[i].until = (o["at"]?.n ?? 0) < 0 || (o["at"]?.int ?? 0) >= count ? -1 : try num(o["at"])
        case "additem": let i = try list(o["list"]); p.lists[i].items.append(try point(o))
        case "list": p.lists.append(PointList(items: try (o["items"]?.a ?? []).map(point), until: (o["until"]?.n ?? 0) < 0 && o["until"]?.n != nil ? -1 : isWord(o["until"], count)))
        default: throw Fail("unclear: what to do")
        }
    }
    if p.order.isEmpty { throw Fail("nothing would be left") }
    return p
}
/// The word where a change shows
func changedAt(_ plan: Plan, _ next: Plan, _ ops: [J]) -> Int? {
    func on(_ n: Int?) -> Int? { n.flatMap { n in next.order.first { $0 >= n } } }
    func here(_ n: Int?) -> Int? { n.flatMap { next.order.contains($0) ? $0 : on($0) } }
    guard let o = ops.first else { return nil }
    switch o["op"]?.s ?? "" {
    case "cut":
        guard let a = o["from"]?.int, let b = o["to"]?.int, let i = plan.order.firstIndex(where: { $0 >= a && $0 <= b }) else { return next.order.last }
        return plan.order[i...].first(where: next.order.contains) ?? next.order.last
    case "change": return on(next.layout.changes.first { $0.piece == o["to"]?.s && $0.at != nil }?.at)
    case "adjust", "remove":
        let c = plan.layout.changes.first { $0.id == o["id"]?.s }
        return c?.with == "start" ? next.order.first : here(c?.at)
    case "set":
        if let a = o["at"]?.int, a >= 0 { return a }
        if o["with"]?.s == "end" { return next.order.last }
        if o["with"]?.s == "start" || cleanSecs(o["seconds"]) != nil { return next.order.first }
        let id = o["piece"]?.s ?? ""
        if id.hasPrefix("list:"), let i = Int(id.dropFirst(5)), next.lists.indices.contains(i) { return on(next.lists[i].items.first?.from) }
        return id == "zoom" ? on(next.effects.first { $0.kind == "zoom" }?.at) : nil
    case "item", "unitem":
        let i = (o["id"]?.text ?? "").split(separator: ".").compactMap { Int($0) }
        return i.count == 2 && next.lists.indices.contains(i[0]) && next.lists[i[0]].items.indices.contains(i[1]) ? on(next.lists[i[0]].items[i[1]].from) : nil
    case "list": return on(next.lists.last?.items.first?.from)
    case "additem", "restore", "move", "repeat": return here(o["from"]?.int)
    case "caption", "gap", "ungap": return here(o["n"]?.int)
    default: return here(o["at"]?.int)
    }
}
/// Their standard way, with one piece like this from now on
func withStandard(_ std: Obj, _ o: J, _ pics: [String: Pic]) -> Obj {
    let said = o["piece"]?.text ?? "", kind = CAN[said] != nil ? said : kindOf(said)
    var set = cropFor(cleanSet(kind, o["set"], pics)).without("seen", "text", "image")
    if set.isEmpty { return std }
    // Small in a corner is how they are in a corner, never all along
    let to = kind == "camera" && placeOf(set.s("place")).corner ? "corner" : kind
    if set.s("place").has("^(below|above|to the left of|to the right of|beside|between) ") { set["place"] = nil }
    var out = std
    out[to] = .obj((std[to]?.o ?? Obj()).with(set))
    return out
}
/// What the engine does with a plan
func decided(_ w: [Word], _ plan: Plan, same: Bool? = nil) throws -> Choices {
    let kind = plan.kind, order = plan.order.filter { kind[$0].isEmpty }
    if order.isEmpty { throw Fail("nothing would be left") }
    // An effect on a word that's gone starts on the next one that stays
    var zooms: [Int] = [], moves: [String: String] = [:], power: [String: Int] = [:]
    for f in plan.effects {
        guard let at = landing(f, order) else { continue }
        if f.kind == "zoom" {
            if f.more == true, zooms.contains(at) || (w[at].zoom && !plan.still.contains(at)) { power[String(at), default: 0] += 1 }
            zooms.append(at)
        } else { moves[String(at)] = f.kind }
    }
    // One cut for each run of words, whatever they are called
    var cuts: [Cut] = [], i = 0
    while i < w.count {
        if kind[i].isEmpty { i += 1; continue }
        var j = i; while j < w.count, !kind[j].isEmpty { j += 1 }
        cuts.append(Cut(a: i, b: j, k: kind[i..<j].first { $0 != "filler" } ?? kind[i])); i = j
    }
    var once: [Int] = []; for z in zooms where !once.contains(z) { once.append(z) }
    return Choices(cuts: cuts, fixes: Dictionary(uniqueKeysWithValues: plan.fixes.map { (String($0.key), $0.value) }), order: order, zooms: once, moves: moves, keep: plan.keep, gaps: plan.gaps, hush: plan.hush, still: plan.still, power: power, same: same, copies: plan.copies.isEmpty ? nil : plan.copies)
}
/// Takes from before the words had a number
func numbered(_ edit: Edit) -> Edit {
    var e = edit, i = 0
    for k in e.words.indices where e.words[k].n == nil { while i < e.heard.count, e.heard[i].text != e.words[k].text { i += 1 }; e.words[k].n = i; i += 1 }
    return e
}
/// The plan of the new words, after the one there was. count: how many words there were
func growPlan(_ old: Plan, _ a: Plan, _ count: Int) -> Plan {
    var p = old, m = a.layout
    // "Until the end" (asked) was the end there was
    for i in p.lists.indices where p.lists[i].until == -1 { p.lists[i].until = count }
    func texts(_ m: Montage) -> Int { (m.base.keys + m.changes.map(\.piece)).compactMap { $0.match("^text:(\\d+)$")?[1] }.compactMap { Int($0) }.max() ?? 0 }
    let shift = texts(p.layout)
    if !p.lists.isEmpty { for k in a.lists.indices.reversed() { m = swapPiece(m, "list:\(k)", "list:\(k + p.lists.count)") } }
    if shift > 0 { for k in (0...texts(m)).reversed() { m = swapPiece(m, "text:\(k)", "text:\(k + shift)") } }
    let on = { (x: Int) in x + count }
    p.kind += a.kind; p.order += a.order.map(on)
    p.effects += a.effects.map { var f = $0; f.at += count; return f }
    p.doubts += a.doubts.map { var d = $0; d.from += count; d.to += count; return d }
    for (k, v) in a.fixes { p.fixes[k + count] = v }
    p.keep += a.keep.map(on); p.gaps += a.gaps.map(on); p.still += a.still.map(on)
    p.lists += a.lists.map { l in PointList(items: l.items.map { var x = $0; x.from += count; x.to += count; return x }, until: l.until.map(on)) }
    for (k, v) in m.base { p.layout.base[k] = .obj(mix(p.layout.of(k), v.o ?? Obj())) }
    for (k, v) in m.zooms { p.layout.zooms[k + count] = v }
    for var c in m.changes {
        // The start of what's new is no longer the start of the video
        if c.with == "start", let first = a.order.first { c.with = nil; c.at = first }
        p.layout.seq += 1; c.id = "c\(p.layout.seq)"; c.at = c.at.map(on); c.until = c.until.map(on)
        p.layout.changes.append(c)
    }
    p.pics.merge(a.pics) { $1 }
    p.hush = p.hush || a.hush; p.asides += a.asides; p.said += a.said.filter { !old.said.contains($0) }
    if !a.net.isEmpty { p.net = a.net }
    p.missed = []
    return p
}
