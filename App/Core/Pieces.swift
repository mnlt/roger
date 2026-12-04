import Foundation

// The pieces a video is made of, and how they are at each moment. Only names here, never pixels: Places measures them.

func plain(_ t: String) -> String {
    var u = String.UnicodeScalarView()
    for s in t.decomposedStringWithCanonicalMapping.unicodeScalars where !(0x300...0x36F).contains(s.value) { u.append(s) }
    return String(u).lowercased().sub("[^\\p{L}\\p{N}\\s]", " ").sub("\\s+", " ").trimmed
}
/// A word as it's compared with another: plain, without spaces
func token(_ t: String) -> String { plain(t).replacingOccurrences(of: " ", with: "") }

let TEXT_NAMES = ["white": "#ffffff", "black": "#141416", "yellow": "#ffd640", "green": "#6ee798", "blue": "#6dbbff", "pink": "#ff8ac0", "orange": "#ff9f5a"]
let BACK_NAMES = ["none": "none", "black": "#121214", "white": "#ffffff", "blue": "#0a66c2", "yellow": "#ffd640", "red": "#d4382f", "purple": "#5b3fd6"]
let TEXTS = ["#ffffff", "#141416", "#ffd640", "#6ee798", "#6dbbff", "#ff8ac0", "#ff9f5a"]
let BACKS = ["none", "#121214", "#ffffff", "#0a66c2", "#ffd640", "#d4382f", "#5b3fd6"]
let COLOR_NAMES = ["none": "None", "#ffffff": "White", "#141416": "Black", "#121214": "Black", "#ffd640": "Yellow", "#6ee798": "Green", "#6dbbff": "Blue", "#ff8ac0": "Pink", "#ff9f5a": "Orange", "#0a66c2": "Blue", "#d4382f": "Red", "#5b3fd6": "Purple"]
func colourName(_ w: String) -> String { w.replacingOccurrences(of: "grey", with: "gray") }
/// For a colour said vaguely ("a blue"): designed once, in two families. Bright: intense, like Spotify.
/// Soft: muted, like Notion. A concrete one (their brand's, a code, "burgundy") goes as it is, as a code
let PALETTE: [(name: String, hex: String)] = [
    ("bright red", "#ff4b4b"), ("bright orange", "#ff8a3d"), ("bright yellow", "#ffd23f"), ("bright green", "#1ed760"), ("bright turquoise", "#19c3c3"),
    ("bright blue", "#2e77ff"), ("bright purple", "#8b5cf6"), ("bright pink", "#ff5fa2"),
    ("soft red", "#d9736c"), ("soft orange", "#e0975c"), ("soft yellow", "#e8c56b"), ("soft green", "#7fb69a"), ("soft turquoise", "#6fb7b0"),
    ("soft blue", "#7aa6c9"), ("soft purple", "#a48dc7"), ("soft pink", "#d895b5"), ("soft brown", "#a8846b"), ("soft gray", "#9b9a97"),
]
/// A caption colour said (a name, a palette one or a code): its code. back: "none" is no background
func captionColour(_ said: String, back: Bool) -> String? {
    if back, ["none", "no", "no background"].contains(plain(said)) { return "none" }
    let c = colourOf(colourSaid(.str(said)), text: !back)
    return c.isEmpty ? nil : c
}

let ORD: [String: Int] = ["mini": 0, "small": 1, "normal": 2, "large": 3, "huge": 4, "full": 5]
private let CAM_CAN = ["seen", "place", "size", "closeness", "shape", "outline", "shadow", "opacity", "speed"]
let CAN: [String: [String]] = [
    "camera": CAM_CAN, "corner": CAM_CAN, "zoom": CAM_CAN + ["times", "duration", "style"],
    "image": ["seen", "place", "size", "crop", "shape", "background", "outline", "shadow", "opacity", "enter", "exit", "speed"],
    "text": ["seen", "text", "role", "font", "weight", "italic", "uppercase", "align", "letter_spacing", "line_spacing", "scale", "outline", "shadow", "place", "size", "color", "panel", "background", "opacity", "enter", "exit", "speed"],
    "list": ["seen", "place", "size", "marks", "flow", "color", "panel", "background", "opacity", "enter", "exit", "speed", "me"],
    "captions": ["seen", "place", "size", "font", "outline"], "background": ["type", "color", "image"],
    "filter": ["style", "strength"], "transition": ["style", "duration"],
]
/// As it's always been: what nobody says
private let FACTORY: [String: Obj] = {
    let all: [String: String] = [
        "camera": #"{"seen":true,"place":"full","size":"","closeness":"normal","shape":"","outline":"none","shadow":true,"opacity":"none","speed":"normal"}"#,
        "image": #"{"seen":false,"place":"","size":"","crop":"","shape":"","background":"","outline":"none","shadow":false,"opacity":"none","enter":"appear","exit":"appear","speed":"normal"}"#,
        "text": #"{"seen":false,"text":"","role":"","font":"","weight":"","italic":false,"uppercase":false,"align":"","letter_spacing":"","line_spacing":"","scale":"","outline":"none","shadow":"","place":"","size":"","color":"","panel":false,"background":"","opacity":"none","enter":"appear","exit":"appear","speed":"normal"}"#,
        "list": #"{"seen":true,"place":"","size":"","marks":"numbers","flow":"vertical","color":"","panel":null,"background":"","opacity":"none","enter":"","exit":"","speed":"normal","me":null}"#,
        "captions": #"{"seen":true,"place":"bottom","size":""}"#, "background": #"{"type":"","color":"","image":""}"#, "zoom": "{}",
        "filter": #"{"style":"none","strength":"medium"}"#, "transition": #"{"style":"crossfade","duration":""}"#,
    ]
    return all.mapValues { (try! J.parse($0)).o! }
}()
let SPEED: [String: Double] = ["slow": 0.45, "normal": 1, "fast": 1.8], SEEN: [String: Double] = ["none": 1, "low": 0.8, "medium": 0.55, "high": 0.3]
let SEEN_LEAST = 2.0
let TEXT_MOST = 400, TIMES_LEAST = 1.2, TIMES_MOST = 5.0

/// The five heights of the captions, top to bottom; nobody said: the bottom, in every shape
let CAP_HEIGHTS = ["top", "high", "center", "low", "bottom"]
func capHeight(_ said: String) -> String? {
    let s = plain(said).sub("^((at|in|on) )?(the )?", "")
    if s.has("^((a (little|bit) |slightly )?(higher|high)|(slightly )?above (the )?(center|middle))$") { return "high" }
    if s.has("^((a (little|bit) |slightly )?(lower|low)|(slightly )?below (the )?(center|middle))$") { return "low" }
    if s.has("^(center|centre|middle|half)$") { return "center" }
    if s.has("top") { return "top" }
    if s.has("bottom") { return "bottom" }
    return nil
}
func kindOf(_ id: String) -> String {
    id.has("^text:\\w+$") ? "text" : id.has("^list:\\d+$") ? "list" : ["camera", "captions", "background", "zoom", "filter", "transition"].contains(id) ? id : "image"
}
/// How many times closer a zoom may be told to go
func cleanTimes(_ v: J?) -> Double? {
    guard let v, let n = Double(v.text.trimmed.sub("^x\\s*|\\s*x$", "", i: true).replacingOccurrences(of: ",", with: ".")), n > 1 else { return nil }
    return (n.within(TIMES_LEAST, TIMES_MOST) * 100).rounded() / 100
}
func colourSaid(_ v: J) -> String { let t = v.text; return t.has("^\\s*#[0-9a-f]{6}\\s*$", i: true) ? t.trimmed.lowercased() : plain(t) }
func colourOf(_ name: String, text: Bool = false) -> String {
    if name.isEmpty { return "" }
    if name.has("^#[0-9a-f]{6}$", i: true) { return name }
    let n = colourName(plain(name))
    if let p = PALETTE.first(where: { $0.name == n }) { return p.hex }
    for m in text ? [TEXT_NAMES, BACK_NAMES] : [BACK_NAMES, TEXT_NAMES] { if let c = m[n], c != "none" { return c } }
    return n == "gray" ? "#7c7c80" : ""
}
/// Where a name says: a zone of the video, a half, or next to another piece
struct Place { var u = false, d = false, l = false, r = false, half = false, full = false, face = false, caps = false, corner = false; var rel = "", side = "", and = "" }
func placeOf(_ s: String) -> Place {
    if let m = s.match("^(below|above|to the left of|to the right of|beside) (.+)$") {
        return Place(rel: m[2]!, side: ["below": "d", "above": "u", "to the left of": "l", "to the right of": "r", "beside": "r"][m[1]!]!)
    }
    if let m = s.match("^between (\\S+) and (\\S+)$") { return Place(rel: m[1]!, and: m[2]!) }
    var p = Place(u: s.contains("top"), d: s.contains("bottom"), l: s.contains("left"), r: s.contains("right"), half: s.contains("half"), full: s == "full", face: s == "face", caps: s == "captions")
    p.corner = !p.half && (p.u || p.d) && (p.l || p.r)
    return p
}
private func cleanPlace(_ v: J) -> String? {
    let t = v.text, s = plain(t)
    // Next to another piece is no place of its own: only just over the captions
    if s.has("^above (the )?captions$") { return "above captions" }
    if s.has("^(below|above|to the left of|to the right of|beside|between) ") { return nil }
    if s == "full" || s == "center" { return s }
    if s.has("^((on|over) )?((the|my) )?face$") { return "face" }
    if s.has("^((on|over|behind) )?(the )?captions$") { return "captions" }
    var u = s.contains("top"), d = s.contains("bottom"), l = s.contains("left"), r = s.contains("right")
    if u && d { u = false; d = false }
    if l && r { l = false; r = false }
    let at = [u ? "top" : d ? "bottom" : "", l ? "left" : r ? "right" : ""].filter { !$0.isEmpty }.joined(separator: " ")
    return s.contains("half") ? "\(at) half".trimmed : !at.isEmpty ? at : s.isEmpty ? "" : nil
}
/// The number a text starts with, as "12,5 %" does
func leading(_ v: J) -> Double? { v.text.replacingOccurrences(of: ",", with: ".").match("^\\s*([-+]?\\d*\\.?\\d+)").flatMap { Double($0[1]!) } }
/// What's said of a piece, only with what there is; null: as it's always been
func cleanSet(_ kind: String, _ set: J?, _ pics: [String: Pic]) -> Obj {
    var out = Obj()
    let can = CAN[kind] ?? [], fresh = FACTORY[kind == "corner" ? "camera" : kind] ?? Obj(), camera = ["camera", "corner", "zoom"].contains(kind)
    for (k0, v) in set?.o ?? Obj() {
        let k = k0
        guard can.contains(k) else { continue }
        if v.isNull { out[k] = fresh[k] ?? .str(""); continue }
        let empty = v == .str("")
        switch k {
        case "place":
            if kind == "captions" { if let h = capHeight(v.text) { out[k] = .str(h) } }
            else if let p = cleanPlace(v), !(camera && ["face", "captions", "above captions"].contains(p)) { out[k] = .str(p) }
        case "background" where kind == "image":
            if ["none", "no"].contains(plain(v.text)) || empty { out[k] = .str("") } else if !colourOf(colourSaid(v)).isEmpty { out[k] = .str(colourSaid(v)) }
        case "font": if let l = cleanLetter(v.text) { out[k] = .str(l) }
        case "scale": if let n = leading(v), n > 0 { out[k] = .num((n.within(0.3, 4) * 100).rounded() / 100) } else { out[k] = .str("") }
        case "seen", "fit", "panel", "italic", "uppercase", "shadow": out[k] = .bool(v.flag || ["true", "yes"].contains(v.s ?? ""))
        case "times": if let n = cleanTimes(v) { out[k] = .num(n) } else if empty { out[k] = .str("") }
        case "duration": if let n = leading(v), n > 0 { out[k] = .num((n.within(kind == "transition" ? 0.2 : 0.3, 4) * 10).rounded() / 10) } else if empty { out[k] = .str("") }
        case "outline":
            let p = plain(v.text)
            out[k] = .str(p == "no" || p == "none" || empty || v == .bool(false) ? "none" : !colourOf(colourSaid(v)).isEmpty ? colourSaid(v) : kind == "text" || kind == "captions" ? "black" : "white")
        case "color", "background":
            if k == "background", plain(v.text) == "none" { out["panel"] = .bool(false) } else if !colourOf(colourSaid(v)).isEmpty { out[k] = .str(colourSaid(v)) }
        case "image": if let s = v.s, pics[s] != nil { out[k] = v }
        case "text":
            let t = v.text.trimmed.sub("[^\\S\\n]+", " ").sub(" ?\\n[\\s]*", "\n")
            if !t.isEmpty { out[k] = .str(t.count > TEXT_MOST ? t.upTo(TEXT_MOST).sub("\\s+\\S*$", "") + "…" : t) }
        case "crop": if let r = cleanCrop(v) { out[k] = r }
        case "me": out[k] = .obj(cleanSet("camera", v, pics))
        default:
            if let values = Catalog.names(kind, k) { let x = plain(v.text).replacingOccurrences(of: "_", with: " "), y = values.first { $0 == x || $0 == x.replacingOccurrences(of: " ", with: "") }; if let y { out[k] = .str(y) } else if empty { out[k] = fresh[k] ?? .str("") } }
        }
    }
    if kind == "background", out.has("color"), !out.has("type") { out["type"] = .str("color") }
    return out
}
/// What's said of a piece, over what it had: a crop changes only in what's said of it
func mix(_ was: Obj, _ set: Obj) -> Obj {
    var o = was.with(set)
    if let r = set["crop"]?.o { o["crop"] = mixCrop(was["crop"]?.o ?? Obj(), r) }
    return o
}
/// For how long, when they say it in seconds
func cleanSecs(_ v: J?) -> Double? { guard let v, let n = leading(v), n > 0 else { return nil }; return ((n * 10).rounded() / 10).within(0.5, 600) }
func isWord(_ j: J?, _ n: Int) -> Int? {
    guard let j, !j.isNull, j != .str(""), let x = j.int, x >= 0, x < n else { return nil }
    return x
}
private func edge(_ s: String?) -> Bool { s == "start" || s == "end" }
/// One more thing said of a piece, in the layout given. n: how many words there are
func putChange(_ m: inout Montage, _ o: J, pics: [String: Pic], lists: [PointList], _ n: Int) throws {
    let id = o["piece"]?.text ?? "", kind = kindOf(id)
    if kind == "image", pics[id] == nil { throw Fail("unclear: which piece") }
    if kind == "list", Int(id.dropFirst(5)).map({ lists.indices.contains($0) }) != true { throw Fail("unclear: which list") }
    var set = cleanSet(kind, o["set"], pics)
    if set.isEmpty { throw Fail("unclear: what to set") }
    let when = isWord(o["at"], n), until = isWord(o["until"], n), secs = cleanSecs(o["seconds"])
    func link(_ j: J?) -> String? { guard let x = j?.s, !x.isEmpty, kindOf(x) != "image" || pics[x] != nil || edge(x), x != id else { return nil }; return x }
    if kind == "zoom" {
        if let when { m.zooms[when] = (m.zooms[when] ?? Obj()).with(set); return }
        m.base["zoom"] = .obj(m.of("zoom").with(set))
        if set.has("times") { for k in m.zooms.keys { m.zooms[k]!["times"] = nil } }   // all of them the same
        return
    }
    // A list is as it is from its first point to its last; its moments are those of its points
    if kind == "list", set["seen"] != .bool(false) {
        var was = m.of(id)
        if set.on("seen") { was["seen"] = nil }
        m.base[id] = .obj(was.with(set.without("seen"))); return
    }
    // So many seconds and no moment: the first ones of the video
    let after = link(o["after"]), with = link(o["with"]) ?? (when == nil && after == nil && secs != nil && set["seen"] != .bool(false) ? "start" : nil)
    if kind == "transition", when == nil, with == nil, after == nil { throw Fail("unclear: where the transition goes") }
    // A piece that's put somewhere is meant to be seen
    if kind == "image" || kind == "text", !set.has("seen"), !m.changes.contains(where: { $0.piece == id }) { set["seen"] = .bool(true) }
    if when == nil, with == nil, after == nil {
        if let a = o["at"]?.n, a >= 0, o["at"] != .null { throw Fail("outside the take") }
        m.base[id] = .obj(mix(m.of(id), set))
        // The captions, all along: what was said of them from a word on no longer counts
        if id == "captions" {
            for i in m.changes.indices where m.changes[i].piece == id { for k in set.keys { m.changes[i].props[k] = nil } }
            m.changes.removeAll { $0.piece == id && $0.props.isEmpty }
        }
        return
    }
    let ed = edge(with), copy = o["copy"]?.s.flatMap { ["copy", "original"].contains($0) ? $0 : nil }
    if let i = m.changes.firstIndex(where: { $0.piece == id && (ed ? $0.with == with : when != nil && $0.at == when) }) {
        m.changes[i].props = mix(m.changes[i].props, set)
        if let until { m.changes[i].until = until; m.changes[i].seconds = nil }
        else if let h = o["until"]?.int, h >= n { m.changes[i].until = nil; m.changes[i].seconds = nil }   // past the last word: to the end
        if let secs { m.changes[i].seconds = secs; m.changes[i].until = nil }
        if let copy { m.changes[i].copy = copy }
        return
    }
    m.seq += 1
    m.changes.append(Change(id: "c\(m.seq)", at: ed ? nil : when, piece: id, props: set, until: secs == nil ? until : nil, seconds: secs, with: with, after: after, copy: copy))
}
/// The same with another piece wherever one was named
func swapPiece(_ x: J, _ was: String, _ now: String, key: String = "") -> J {
    switch x {
    case .arr(let a): return .arr(a.map { swapPiece($0, was, now) })
    case .obj(let o): return .obj(Obj(o.map { ($0.0 == was ? now : $0.0, swapPiece($0.1, was, now, key: $0.0)) }))
    case .str(let s) where key != "text" && s.has("^between \\S+ and \\S+$"): return .str(s.split(separator: " ").map { $0 == was ? now : String($0) }.joined(separator: " "))
    case .str(let s) where key != "text": return .str(s == was ? now : s.has("^(below|above|to the left of|to the right of|beside) ") && s.hasSuffix(" \(was)") ? String(s.dropLast(was.count)) + now : s)
    default: return x
    }
}
func swapPiece(_ m: Montage, _ was: String, _ now: String) -> Montage { Montage(j: swapPiece(m.j, was, now)) }

// MARK: in time

func wordTime(_ edit: Edit, _ n: Int) -> Double? { edit.words.first { $0.n == n }.map { max(0, $0.s - 0.1) } }
/// Where something falls: its word, or the next one that stays
func landing(_ at: Int, _ order: [Int]) -> Int? { order.contains(at) ? at : order.filter { $0 > at }.min() }
func landing(_ f: Effect, _ order: [Int]) -> Int? { !order.contains(f.at) && f.firm == true && f.kind == "zoom" ? nil : landing(f.at, order) }

struct Timed { var c: Change; var i: Int; var t: Double; var e: Double; var o: Int }
/// When each change is seen, in the result; what was cut takes its change to the next word that stays
func changeTimes(_ edit: Edit, _ plan: Plan, _ lists: [ListTime]) -> [Timed] {
    let m = plan.layout, order = edit.words.map(\.no), inf = Double.infinity
    var out: [Timed] = [], starts: [String: Double] = [:], ends: [String: Double] = [:]
    func early(_ t: Double) -> Double { t < 0.15 ? 0 : t }
    func lasts(_ c: Change, _ t: Double, _ e: Double) -> Double {
        guard let s = c.seconds else { return e }
        let x = min(e, t + s)
        return x >= edit.out - 0.05 ? inf : x
    }
    func until(_ c: Change) -> Double? { c.until.flatMap { landing($0, order) }.flatMap { wordTime(edit, $0) } }
    for l in lists { starts[l.piece] = max(0, l.s - MOVE); ends[l.piece] = l.e }
    for (i, c) in m.changes.enumerated() {
        guard let at = c.at, let n = landing(at, order) else { continue }
        // A word seen twice (a repeated part): what's on it comes in each time, and the copy takes it away with it
        let times = edit.words.filter { $0.n == n }.map { max(0, $0.s - 0.1) }, copy = c.copy == nil ? nil : copyOf(edit, plan, n)
        var k = -1
        for (j, w) in times.enumerated() {
            // Only in the copy, or only where it was said
            if let copy, (c.copy == "copy") != (j == copy) { continue }
            k += 1
            // Until that same word ("when I say Madrid"), or an earlier one: as long as it takes to see it
            let t = early(w), cut = times.count > 1 ? edit.words.first { $0.s > w + 0.15 && $0.j == true }.map { $0.s - 0.1 } : nil
            var end = c.until.flatMap { landing($0, order) }.flatMap { h in edit.words.first { $0.n == h && $0.s - 0.1 >= t - 0.001 } }.map { max(0, $0.s - 0.1) } ?? (k == 0 ? until(c) : nil) ?? inf
            if let cut, cut < end { end = cut }
            let e = lasts(c, t, end > t ? end : t + SEEN_LEAST)
            out.append(Timed(c: c, i: i, t: t, e: e, o: order.firstIndex(of: n) ?? 0))
            if k > 0 { continue }
            if c.props["seen"] != .bool(false), starts[c.piece] == nil { starts[c.piece] = t }
            if c.props["seen"] == .bool(false) { ends[c.piece] = t } else if e < inf { ends[c.piece] = e }
        }
    }
    for _ in 0..<3 {
        for (i, c) in m.changes.enumerated() where c.at == nil && !out.contains(where: { $0.i == i }) {
            var at: Double?
            if c.with == "start" { at = 0 } else if c.with == "end" { at = max(0, edit.out - (c.seconds ?? 4)) }
            else if let k = c.with { at = starts[k] } else if let k = c.after { at = ends[k] ?? starts[k].map { $0 + 1.2 } }
            guard let t = at else { continue }
            let with = c.with.flatMap { ends[$0] }.flatMap { $0 > t ? $0 : nil }
            let e = lasts(c, t, c.until.flatMap { landing($0, order) } == nil ? with ?? inf : until(c) ?? inf)
            if e <= t { continue }
            out.append(Timed(c: c, i: i, t: early(t), e: e, o: order.count))
            if starts[c.piece] == nil { starts[c.piece] = t }
            if e < inf { ends[c.piece] = e }
        }
    }
    return out.sorted { ($0.t, $0.o, $0.i) < ($1.t, $1.o, $1.i) }
}
/// Of the times a word is heard in the result, which is the copy (said once, seen twice); nil: it isn't in one
func copyOf(_ edit: Edit, _ plan: Plan, _ n: Int) -> Int? {
    guard let c = plan.copies.first(where: { $0.a <= n && n <= $0.b }) else { return nil }
    let at = edit.words.indices.filter { edit.words[$0].n == n }
    if at.count < 2 { return nil }
    if c.at == -1 { return 0 }
    if c.at == -2 { return at.count - 1 }
    // Before a word: the time right after whose copied words that word comes
    return at.indices.first { k in edit.words[(at[k] + 1)...].first { $0.no < c.a || $0.no > c.b }?.no == c.at }
}
/// A piece as it is at a moment
final class Item {
    let id: String, kind: String; var p: Obj; var t = 0.0; var list: ListTime?; var alpha = false
    init(_ id: String, _ kind: String, _ p: Obj, t: Double = 0, list: ListTime? = nil) { self.id = id; self.kind = kind; self.p = p; self.t = t; self.list = list }
    var placeName: String { p.s("place") }
    var sizeName: String { p.s("size") }
    var shape: String { p.s("shape") }
    var above: Bool { p.on("above") }
    var place: Place { placeOf(placeName) }
    var size: Int { ORD[sizeName] ?? -1 }
}
struct Moment { var cam: Obj; var imgs: [Item]; var texts: [Item]; var lists: [Item]; var caps: Obj; var back: Obj; var camT: Double?; var face: R? = nil; var noCaps = false; var zoomed = false }
/// How every piece is at a moment
/// One piece as it is at t: as it's always been, their way, all along, and what's changed by then
func pieceAt(_ plan: Plan, _ changes: [Timed], _ id: String, _ t: Double) -> Obj {
    let m = plan.layout, kind = kindOf(id)
    var s = m.of(id)
    for c in changes where c.c.piece == id && c.t <= t + 0.001 && t + 0.001 < c.e { s = mix(s, c.c.props) }
    return dressed(kind, s, m)
}
/// How a title starts when nobody said (not they, not Claude, not what Roger learned): in a box, in a bold letter
/// A title, unless said otherwise: the captions' letter, a little bigger, each line on its own background (white, black letter)
let TITLE: Obj = Obj([("chips", .bool(true)), ("scale", .num(0.75))])
/// Whether a text is a title: said so, or short
func titled(_ said: Obj) -> Bool { said.s("role").isEmpty ? said.s("text").count <= 70 : said.s("role") == "title" }
/// What was said of a piece, over their way (what Roger learned, "title" for titles), over how it is when nobody says
func dressed(_ kind: String, _ said: Obj, _ m: Montage) -> Obj {
    var base = (FACTORY[kind] ?? Obj())
    if kind == "text", titled(said) { base = base.with(TITLE).with(m.way("text")).with(m.way("title").without("place")) } else { base = base.with(m.way(kind)) }
    return mix(base, said)
}
/// What a transition is, as it's always been and as they asked
func transitionOf(_ plan: Plan, _ c: Change) -> Obj { (FACTORY["transition"] ?? Obj()).with(plan.layout.way("transition")).with(c.props) }
func stateAt(_ plan: Plan, _ changes: [Timed], _ t: Double, _ up: [ListTime]) -> Moment {
    let m = plan.layout, now = changes.filter { $0.t <= t + 0.001 && t + 0.001 < $0.e }
    var since: [String: Double] = [:], place: [String: Double] = [:]
    func of(_ id: String) -> Obj {
        let kind = kindOf(id)
        var s = m.of(id)
        for c in now where c.c.piece == id {
            if c.c.props.on("seen"), !s.on("seen") { since[id] = c.t }
            if c.c.props.has("place") || c.c.props.on("seen") { place[id] = c.t }
            s = mix(s, c.c.props)
        }
        return dressed(kind, s, m)
    }
    let caps = of("captions")
    // Over the captions: right on top of them, or under them when they're at the top
    func settle(_ s: Obj) -> Obj { s.s("place") == "above captions" ? s.with(Obj([("place", .str(["top", "high", "center"].contains(caps.s("place")) ? "top" : "bottom")), ("above", .bool(true))])) : s }
    var ids: [String] = []
    for id in m.base.keys + now.map(\.c.piece) where !ids.contains(id) { ids.append(id) }
    var cam = of("camera"), imgs: [Item] = [], texts: [Item] = []
    for id in ids {
        let kind = kindOf(id)
        if kind == "image", plan.pics[id] != nil { let s = settle(of(id)); if s.on("seen") { imgs.append(Item(id, kind, s, t: place[id] ?? 0)) } }
        if kind == "text" { let s = settle(of(id)); if s.on("seen"), !s.s("text").isEmpty { texts.append(Item(id, kind, s, t: since[id] ?? 0)) } }
    }
    let seen = imgs.enumerated().sorted { ($0.element.t, $0.offset) < ($1.element.t, $1.offset) }.map(\.element)
    let lists = up.map { Item($0.piece, "list", settle(of($0.piece)), list: $0) }.filter { $0.p.on("seen") }
    let lead = lists.first { $0.p["me"]?.o?.isEmpty == false }?.p["me"]?.o
    cam.merge(lead)
    if placeOf(cam.s("place")).corner {
        var said = m.of("camera"); for c in now where c.c.piece == "camera" { said.merge(c.c.props) }
        let at = cam["place"]
        cam.merge(m.way("corner").without("place")); cam.merge(said); cam.merge(lead); cam["place"] = at
    }
    return Moment(cam: cam, imgs: seen, texts: texts, lists: lists, caps: caps, back: of("background"), camT: place["camera"])
}

// MARK: zooms: how close the camera is, and when

struct CloseUp { var n: Nearer; var how: Obj }
func stayedAt(_ stays: [Stay], _ t: Double) -> Double {
    guard let s = stays.last(where: { $0.t <= t }) else { return 1 }
    let x = min(1, (t - s.t) / 0.6)
    return s.from + (s.z - s.from) * x * x * (3 - 2 * x)
}
func closeUps(_ edit: Edit, _ plan: Plan) -> ([CloseUp], [Stay]) {
    let m = plan.layout
    var out: [CloseUp] = [], stays: [Stay] = [], heldBefore: Double? = nil
    for w in edit.words where w.zoom || w.x != nil {
        let how = m.way("zoom").with(m.of("zoom")).with(m.zooms[w.no]), style = ZoomStyle(rawValue: how.s("style")) ?? .normal
        // How long each kind stays: a slow push, the whole sentence; a shake, a moment
        let sentence = edit.words.first { $0.s >= w.s && $0.text.has("[.?!…]$") }.map { $0.e - w.e } ?? 2
        let held = how["duration"]?.n ?? style.held(sentence), a = max(0, w.s - 0.06), b = w.e + (held ?? 1.1)
        if let x = w.x {
            let near = out.last.map { $0.n.a < a && a < $0.n.b + 0.1 } ?? false, now = stayedAt(stays, a), goal = stays.last?.z ?? 1
            if x == "return" { if near { out[out.count - 1].n.b = a }; if goal > 1 { stays.append(Stay(t: a, z: 1, from: now)) } }
            else {
                // Only what's said of this word: a zoom comes back, this one stays
                let said = m.zooms[w.no]?["times"]?.n, more = stays.last?.x == true ? min(TIMES_MOST, stays.last!.z * 1.2) : nil
                if let z = said ?? more { stays.append(Stay(t: a, z: z, from: now, x: true)) }
                else { stays.append(Stay(t: a, z: ((near ? max(1.5, goal) : goal) * 1.2).within(1.3, 2.2), from: now)) }
            }
        }
        guard w.zoom else { continue }
        let h = m.way("zoom").with(m.of("zoom")).with(m.zooms[w.no]), power = w.k ?? 0
        let z = h["times"]?.n.map { min(TIMES_MOST, $0 * pow(1.2, Double(min(2, power)))) }, again = out.last.map { a < $0.n.b + (held != nil || heldBefore != nil ? 0.15 : 0.45 + 0.3) } ?? false
        // Said again before it's back: it just stays
        if again, out.last!.n.z == z, out.last!.n.style == style.said { out[out.count - 1].n.b = b; out[out.count - 1].n.power = max(out.last!.n.power, power); continue }
        let f = SPEED[h.s("speed")] ?? 1, own = !h.s("place").isEmpty || !h.s("size").isEmpty, far = z.map { max(1, log2($0)) } ?? 1   // the further it goes, the longer it takes
        var into = max(own ? 0.5 : 0, 0.22 * far) / f, back = max(own ? 0.6 : 0, 0.45 * far) / f, slow = own || f != 1 || far > 1 || style != .normal
        // Each kind its own pace: soft and slow, firm, fast and past it, at once, all along the sentence, a shake
        if let pace = style.pace(f, b - a) { (into, back) = pace }
        // From one closeness to another, with no going back in between
        if again { out[out.count - 1].n.b = max(out.last!.n.b, a + into) }
        out.append(CloseUp(n: Nearer(a: a, b: b, power: power, in: slow ? into : nil, out: slow ? back : nil, z: z, on: again ? true : nil, style: style.said), how: h))
        heldBefore = held
    }
    return (out, stays)
}

/// Each kind of zoom its own pace: how long it stays (nil: as always) and how long it takes in and back (nil: as always)
extension ZoomStyle {
    var said: String? { self == .normal ? nil : rawValue }
    /// sentence: how long until the sentence ends
    func held(_ sentence: Double) -> Double? {
        switch self {
        case .normal, .strong: return nil
        case .gentle: return 1.6
        case .push: return max(1.5, min(8, sentence))
        case .shake: return 0.25
        case .punch: return 0.9
        case .dramatic: return 1.2
        }
    }
    /// f: how fast they asked; whole: from the word to where it starts back
    func pace(_ f: Double, _ whole: Double) -> (Double, Double)? {
        switch self {
        case .normal: return nil
        case .gentle: return (0.8 / f, 1.0 / f)
        case .strong: return (0.25 / f, 0.45 / f)
        case .dramatic: return (0.2 / f, 0.8 / f)
        case .punch: return (1 / 30, 1 / 30)
        case .push: return (whole, 0.7 / f)
        case .shake: return (0.04, 0.3)
        }
    }
}
