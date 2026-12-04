import Foundation

typealias R = [Double]      // x, y, w, h from the top left

// MARK: what the engine writes (Engine/studio.swift)


// MARK: how the video looks

struct Look: Codable, Equatable {
    var text = "#ffffff"; var back = "#121214"; var off = false; var net = "tiktok"
    func with(_ p: LookPatch) -> Look {
        var l = self
        if let v = p.text { l.text = v }; if let v = p.back { l.back = v }
        if let v = p.off { l.off = v }; if let v = p.net { l.net = v }
        return l
    }
}
struct LookPatch: Codable, Equatable {
    var text: String? = nil; var back: String? = nil; var off: Bool? = nil; var net: String? = nil
    var isEmpty: Bool { self == LookPatch() }
    func over(_ o: LookPatch?) -> LookPatch { LookPatch(text: text ?? o?.text, back: back ?? o?.back, off: off ?? o?.off, net: net ?? o?.net) }
}
/// top: what the network covers at the top; bottom: where the captions end, over its buttons; k: size of the captions
struct Format: Equatable { var name: String; var w: Double; var h: Double; var top: Double; var bottom: Double; var k: Double; var most = 0.0   // the seconds it takes at most (0: not known)
    var wide: Bool { w > h }
    var tall: Bool { h > 1500 }
    var key: String { "\(Int(w))x\(Int(h))" }
}
// top: what TikTok (240), Google (288) and Meta (14%) publish. bottom: theirs (660 to 672) are for ads, with a button; without it, in TikTok's own drawing, 404, and a line more. docs/FORMATS.md
let FORMATS: [String: Format] = [
    "tiktok": .init(name: "TikTok", w: 1080, h: 1920, top: 240, bottom: 480, k: 1, most: 3600),
    "reels": .init(name: "Reels", w: 1080, h: 1920, top: 270, bottom: 480, k: 1, most: 900),
    "stories": .init(name: "Stories", w: 1080, h: 1920, top: 270, bottom: 400, k: 1, most: 60),
    "shorts": .init(name: "Shorts", w: 1080, h: 1920, top: 288, bottom: 480, k: 1, most: 180),
    "pinterest": .init(name: "Pinterest", w: 1080, h: 1920, top: 270, bottom: 480, k: 1, most: 900),
    "whatsapp": .init(name: "WhatsApp", w: 1080, h: 1920, top: 270, bottom: 480, k: 1, most: 90),
    "vertical": .init(name: "Vertical", w: 1080, h: 1920, top: 288, bottom: 480, k: 1),
    "linkedin": .init(name: "LinkedIn", w: 1080, h: 1350, top: 64, bottom: 178, k: 1, most: 900),
    "instagram": .init(name: "Instagram", w: 1080, h: 1350, top: 64, bottom: 178, k: 1, most: 900),
    "facebook": .init(name: "Facebook", w: 1080, h: 1350, top: 64, bottom: 178, k: 1, most: 14400),
    "reddit": .init(name: "Reddit", w: 1080, h: 1350, top: 64, bottom: 178, k: 1, most: 900),
    "portrait": .init(name: "4:5", w: 1080, h: 1350, top: 64, bottom: 178, k: 1),
    "square": .init(name: "Square", w: 1080, h: 1080, top: 64, bottom: 150, k: 1),
    "youtube": .init(name: "YouTube", w: 1920, h: 1080, top: 72, bottom: 190, k: 1.2, most: 900),
    "x": .init(name: "X", w: 1920, h: 1080, top: 72, bottom: 190, k: 1.2, most: 1200),
    "horizontal": .init(name: "Horizontal", w: 1920, h: 1080, top: 72, bottom: 190, k: 1.2),
]
/// The shape a place asks for, when it's none of these
let SHAPES = ["9:16": "vertical", "4:5": "portrait", "1:1": "square", "16:9": "horizontal"]
/// Longer than the place takes
func tooLong(_ seconds: Double, _ net: String) -> String? {
    guard let f = FORMATS[net], f.most > 0, seconds > f.most + 0.5 else { return nil }
    if net == "whatsapp" { return "A status keeps the first 90 s: send it in a chat" }
    if net == "youtube" { return "Over 15 min, YouTube asks you to verify your account" }
    let m = Int(f.most), at = m >= 3600 ? "\(m / 3600) h" : m % 60 == 0 ? "\(m / 60) min" : "\(m) s"
    return "Too long for \(f.name): \(at) at most"
}
func formatOf(_ l: Look) -> Format { FORMATS[l.net] ?? FORMATS["linkedin"]! }

// MARK: the plan: what Claude and the person decided

struct Effect: Codable, Equatable { var at: Int; var kind: String; var firm: Bool? = nil; var more: Bool? = nil }
struct Doubt: Codable, Equatable { var from: Int; var to: Int; var why: String }
struct Point: Codable, Equatable { var from: Int; var to: Int; var text: String; var off: Bool? = nil }
struct PointList: Codable, Equatable { var items: [Point]; var until: Int? = nil }

/// From a word on (or the start, the end, another piece), a piece is like this
struct Change: Equatable {
    var id: String; var at: Int? = nil; var piece: String; var props: Obj
    var until: Int? = nil; var seconds: Double? = nil; var with: String? = nil; var after: String? = nil
    /// On a word that’s seen twice (a copy): "copy", only in the copy; "original", only where it was said; nil, both
    var copy: String? = nil
}
/// std: their standard way; base: a piece all along the video; zooms: one zoom, by its word
struct Montage: Equatable {
    var std = Obj(); var base = Obj(); var zooms: [Int: Obj] = [:]; var changes: [Change] = []; var seq = 0
    /// Videos of their gallery pasted in, whole or a stretch (Paste.swift)
    var pastes: [Pasted] = []
    init(std: Obj = Obj()) { self.std = std }
    func of(_ id: String) -> Obj { base[id]?.o ?? Obj() }
    func way(_ kind: String) -> Obj { std[kind]?.o ?? Obj() }
}
/// What's known of an image
struct Pic: Equatable { var name: String; var w: Double; var h: Double; var alpha = false; var focus: R? = nil; var clean: R? = nil
    /// The part that's seen, once measured (of 1)
    var crop: R? = nil }

struct Plan: Equatable {
    var kind: [String] = []; var order: [Int] = []; var effects: [Effect] = []; var doubts: [Doubt] = []
    var fixes: [Int: String] = [:]; var keep: [Int] = []; var gaps: [Int] = []; var still: [Int] = []
    var lists: [PointList] = []; var layout = Montage(); var pics: [String: Pic] = [:]
    var net = ""; var missed: [String] = []; var hush = false; var asides = 0; var said: [String] = []; var copies: [Copy] = []
}

// MARK: kept on disk, the same file Betty's tool wrote

extension Montage {
    var j: J {
        var o = Obj([("v", .num(2)), ("std", .obj(std)), ("base", .obj(base)), ("seq", .num(Double(seq)))])
        var z = Obj(); for k in zooms.keys.sorted() { z[String(k)] = .obj(zooms[k]!) }
        o["zooms"] = .obj(z)
        if !pastes.isEmpty { o["paste"] = .arr(pastes.map(\.j)) }
        o["changes"] = .arr(changes.map { c in
            var x = Obj([("id", .str(c.id)), ("piece", .str(c.piece)), ("set", .obj(c.props))])
            if let v = c.at { x["at"] = .num(Double(v)) }
            if let v = c.until { x["until"] = .num(Double(v)) }
            if let v = c.seconds { x["seconds"] = .num(v) }
            if let v = c.with { x["with"] = .str(v) }
            if let v = c.after { x["after"] = .str(v) }
            if let v = c.copy { x["copy"] = .str(v) }
            return .obj(x)
        })
        return .obj(o)
    }
    init(j: J) {
        std = j["std"]?.o ?? Obj(); base = j["base"]?.o ?? Obj(); seq = j["seq"]?.int ?? 0
        // As it was: whole, at the start or the end
        for (k, v) in j["paste"]?.o ?? Obj() where ["start", "end"].contains(k) { if let s = v.s { pastes.append(Pasted(video: s, place: k)) } }
        pastes += (j["paste"]?.a ?? []).compactMap { Pasted(j: $0) }
        for (k, v) in j["zooms"]?.o ?? Obj() { if let n = Int(k), let o = v.o { zooms[n] = o } }
        changes = (j["changes"]?.a ?? []).compactMap { c in
            guard let id = c["id"]?.s, let p = c["piece"]?.s else { return nil }
            return Change(id: id, at: c["at"]?.int, piece: p, props: c["set"]?.o ?? Obj(), until: c["until"]?.int, seconds: c["seconds"]?.n, with: c["with"]?.s, after: c["after"]?.s, copy: c["copy"]?.s)
        }
    }
}
func boxOf(_ j: J?) -> R? { let a = (j?.a ?? []).compactMap(\.n); return a.count == 4 ? a : nil }
func boxJ(_ b: R) -> J { .arr(b.map { .num($0) }) }
extension Plan {
    private static func ints(_ a: [Int]) -> J { .arr(a.map { .num(Double($0)) }) }
    private static func read(_ j: J?) -> [Int] { (j?.a ?? []).compactMap(\.int) }
    var j: J {
        var o = Obj()
        o["kind"] = .arr(kind.map { .str($0) }); o["order"] = Plan.ints(order)
        o["effects"] = .arr(effects.map { f in var x = Obj([("at", .num(Double(f.at))), ("kind", .str(f.kind))]); if f.firm == true { x["firm"] = .bool(true) }; if f.more == true { x["more"] = .bool(true) }; return .obj(x) })
        o["doubts"] = .arr(doubts.map { .obj(Obj([("from", .num(Double($0.from))), ("to", .num(Double($0.to))), ("why", .str($0.why))])) })
        var fx = Obj(); for k in fixes.keys.sorted() { fx[String(k)] = .str(fixes[k]!) }
        o["fixes"] = .obj(fx)
        o["keep"] = Plan.ints(keep); o["gaps"] = Plan.ints(gaps); o["still"] = Plan.ints(still)
        if !copies.isEmpty { o["copies"] = .arr(copies.map { .obj(Obj([("a", .num(Double($0.a))), ("b", .num(Double($0.b))), ("at", .num(Double($0.at)))])) }) }
        o["lists"] = .arr(lists.map { l in
            .obj(Obj([("items", .arr(l.items.map { p in var x = Obj([("from", .num(Double(p.from))), ("to", .num(Double(p.to))), ("text", .str(p.text))]); if p.off == true { x["off"] = .bool(true) }; return .obj(x) })),
                      ("until", l.until.map { .num(Double($0)) } ?? .null)]))
        })
        o["layout"] = layout.j
        var ps = Obj()
        for k in pics.keys.sorted() { let p = pics[k]!; var x = Obj([("name", .str(p.name)), ("w", .num(p.w)), ("h", .num(p.h))]); if p.alpha { x["alpha"] = .bool(true) }; if let f = p.focus { x["focus"] = boxJ(f) }; if let c = p.clean { x["clean"] = boxJ(c) }; ps[k] = .obj(x) }
        o["pics"] = .obj(ps); o["net"] = .str(net); o["missed"] = .arr(missed.map { .str($0) })
        o["hush"] = .bool(hush); o["asides"] = .num(Double(asides)); o["said"] = .arr(said.map { .str($0) })
        return .obj(o)
    }
    init(j: J) {
        kind = (j["kind"]?.a ?? []).map(\.text); order = Plan.read(j["order"])
        effects = (j["effects"]?.a ?? []).compactMap { f in f["at"]?.int.map { Effect(at: $0, kind: f["kind"]?.text ?? "", firm: f["firm"]?.flag, more: f["more"]?.flag) } }
        doubts = (j["doubts"]?.a ?? []).compactMap { d in guard let a = d["from"]?.int, let b = d["to"]?.int else { return nil }; return Doubt(from: a, to: b, why: d["why"]?.text ?? "") }
        for (k, v) in j["fixes"]?.o ?? Obj() { if let n = Int(k) { fixes[n] = v.text } }
        keep = Plan.read(j["keep"]); gaps = Plan.read(j["gaps"]); still = Plan.read(j["still"])
        copies = (j["copies"]?.a ?? []).compactMap { c in guard let a = c["a"]?.int, let b = c["b"]?.int, let at = c["at"]?.int else { return nil }; return Copy(a: a, b: b, at: at) }
        lists = (j["lists"]?.a ?? []).map { l in
            PointList(items: (l["items"]?.a ?? []).compactMap { p in guard let a = p["from"]?.int, let b = p["to"]?.int else { return nil }; return Point(from: a, to: b, text: p["text"]?.text ?? "", off: p["off"]?.flag) }, until: l["until"]?.int)
        }
        layout = Montage(j: j["layout"] ?? .null)
        for (k, v) in j["pics"]?.o ?? Obj() { pics[k] = Pic(name: v["name"]?.text ?? "", w: v["w"]?.n ?? 1, h: v["h"]?.n ?? 1, alpha: v["alpha"]?.flag ?? false, focus: boxOf(v["focus"]), clean: boxOf(v["clean"])) }
        net = j["net"]?.s ?? ""; missed = (j["missed"]?.a ?? []).map(\.text); hush = j["hush"]?.flag ?? false
        asides = j["asides"]?.int ?? 0; said = (j["said"]?.a ?? []).map(\.text)
    }
}

/// One image of theirs
struct Picture: Codable, Identifiable, Equatable {
    var id: String; var name: String; var about = ""; var text = ""; var file = ""; var w: Double; var h: Double
    var alpha = false; var focus: R? = nil; var clean: R? = nil; var from: String? = nil; var not: [String] = []; var renamed = false
    /// A video: how long it lasts. Never a piece over the video: it goes whole, before or after
    var video: Double? = nil
    /// A video's words, in its own time: to paste the stretch that's said
    var words: [ClipWord]? = nil
    var pic: Pic { Pic(name: name, w: w, h: h, alpha: alpha, focus: focus, clean: clean) }
    /// As they were dropped, always: their number is how they're called
    var order: (Int, Int) { (Int(id.dropFirst().prefix(8), radix: 36) ?? 0, Int(id.dropFirst(9)) ?? 0) }
}
