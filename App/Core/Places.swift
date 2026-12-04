import Foundation

// From names to measures: each piece in the zone it was given, in a frame of any shape. A translation, with no taste of its own:
// - a named zone is a place in the safe part of each format (inside its margins, clear of the network's buttons); "full" is all of it;
// - sizes go in proportion to that part, and what's too big for it is made smaller to fit;
// - a piece somebody placed (the person or Claude) goes where they said, over whatever is there: how it should look is decided before, not here;
// - only a piece nobody placed (no Claude to ask) is filled in: the zone of its kind, clear of the captions, beside what's already there.
// Nothing moves while it's on screen.

func sized(_ sizeName: String, _ table: [String: Double], _ normal: Double = 1) -> Double { table[sizeName] ?? normal }
let GAP = 40.0, SIDE = 48.0, AIR = 24.0
func capK(_ F: Format, _ caps: Obj) -> Double { F.k * (sized(caps.s("size"), ["mini": 0.75, "small": 0.85, "large": 1.2, "huge": 1.35, "full": 1.35], 1)) }
struct Strip { var up: Bool; var mid = false; var capTop: Double; var top: Double; var foot: Double; var at = 0.0 }
/// Where the captions are at their tallest, and what's left over or under them
func strip(_ F: Format, _ caps: Obj) -> Strip {
    let h = (2 * CAP.line + 2 * CAP.padY) * capK(F, caps)
    if caps.s("place") == "top" { return Strip(up: true, capTop: (F.h - F.bottom).rounded(), top: F.top + h + AIR, foot: F.top + h) }
    // In the middle heights they take nothing from the others: it's them that step aside. at: the middle of where they go
    let high = F.top + h / 2, low = F.h - F.bottom - h / 2, mid = F.h / 2
    if let at = ["high": (high + mid) / 2, "center": mid, "low": (mid + low) / 2][caps.s("place")] {
        return Strip(up: false, mid: true, capTop: (F.h - F.bottom).rounded(), top: F.top, foot: at + h / 2, at: at)
    }
    return Strip(up: false, capTop: (F.h - F.bottom - h + 0.5).rounded(.down), top: F.top, foot: F.h - F.bottom)
}
func meets(_ a: R, _ b: R) -> Bool { a[0] < b[0] + b[2] - 0.5 && b[0] < a[0] + a[2] - 0.5 && a[1] < b[1] + b[3] - 0.5 && b[1] < a[1] + a[3] - 0.5 }
/// The corners of a box
func cornered(_ r: R, _ shape: String, _ auto: Double) -> (rect: R, r: Double) {
    let d = min(r[2], r[3])
    if shape == "circle" { return ([r[0] + (r[2] - d) / 2, r[1] + (r[3] - d) / 2, d, d], d / 2) }
    return (r, shape == "sharp" ? 0 : shape == "round" ? min(96, d / 2) : shape == "soft" ? 44 : auto)
}
private func inner(_ a: R, _ k: Double) -> R { [a[0] + a[2] * (1 - k) / 2, a[1] + a[3] * (1 - k) / 2, a[2] * k, a[3] * k] }

// MARK: zones

/// The safe part of the frame: inside the format's margins, clear of the network's buttons
func safeArea(_ F: Format) -> R { let right = F.tall ? 192.0 : SIDE; return [SIDE, F.top, F.w - SIDE - right, F.h - F.bottom - F.top] }
/// The nine zones by row and column (0 top or left, 1 middle, 2 bottom or right); nil: a whole part, the face, or none
func cellOf(_ placeName: String) -> (row: Int, col: Int)? {
    let p = placeOf(placeName)
    if p.half || p.full || p.face || placeName.isEmpty || !p.rel.isEmpty { return nil }
    if !p.u && !p.d && !p.l && !p.r && placeName != "center" { return nil }
    return (p.u ? 0 : p.d ? 2 : 1, p.l ? 0 : p.r ? 2 : 1)
}
/// Where it goes when nobody said and Claude couldn't look
private func standardZone(_ kind: String) -> String { kind == "list" ? "center" : "top" }
/// The part of the frame a piece goes in: the safe part; for one nobody placed, clear of the captions too
private func room(_ F: Format, _ G: Strip, _ x: Item, _ caps: Bool, _ said: Bool) -> R {
    var a = safeArea(F)
    if !caps || said || G.mid { return a }
    if G.up { let top = G.top; a = [a[0], top, a[2], a[1] + a[3] - top] } else { a[3] = min(a[3], G.capTop - AIR - a[1]) }
    return a
}

// MARK: the camera

func modeOf(_ cam: Obj) -> String {
    if !cam.on("seen") { return "off" }
    let p = placeOf(cam.s("place"))
    return p.half ? "half" : p.corner ? "corner" : p.full && (cam.s("size").isEmpty || (ORD[cam.s("size")] ?? 0) >= 5) ? "whole" : "box"
}
private func cornerBox(_ F: Format, _ p: Place, _ cam: Obj, _ caps: Obj) -> R {
    let w0 = F.wide ? 400.0 : F.tall ? 310 : 330, h0 = F.wide ? 450.0 : F.tall ? 388 : 412, right = F.tall ? 192 : SIDE
    var k = sized(cam.s("size"), ["mini": 0.6, "small": 0.8, "large": 1.3, "huge": 1.6, "full": 1.6], 1)
    k = min(k, (F.w - 2 * SIDE) / w0, F.h * 0.8 / h0)
    var w = w0 * k, h = h0 * k
    if cam.s("shape") == "circle" { w = min(w, h); h = w }
    let top = F.wide ? SIDE : F.top, G = strip(F, caps), low = F.wide ? SIDE : F.tall ? F.bottom - 20 : SIDE
    // So wide that the captions have no room beside it: over them
    let tight = !F.wide && !p.u && F.w - right - SIDE - w - AIR < 480
    return [p.l ? SIDE : F.w - right - w, p.u ? (G.up ? G.top : top) : tight && !G.up ? G.capTop - AIR - h : F.h - low - h, w, h]
}
private func halfBox(_ F: Format, _ p: Place) -> (first: Bool, rect: R) {
    F.wide ? (p.l, [p.l ? 0 : F.w / 2, 0, F.w / 2, F.h]) : (p.u, [0, p.u ? 0 : F.h / 2, F.w, F.h / 2])
}
/// Them alone in a box somewhere that isn't a corner: a part of the whole frame
private func ownBox(_ F: Format, _ cam: Obj) -> R {
    let p = placeOf(cam.s("place")), k = sized(cam.s("size"), ["mini": 0.3, "small": 0.42, "large": 0.74, "huge": 0.86, "full": 1], 0.62)
    var w = F.w * k, h = F.h * k
    if cam.s("shape") == "circle" { w = min(w, h); h = w }
    let edge = F.wide ? SIDE : 32
    return [p.l ? edge : p.r ? F.w - edge - w : (F.w - w) / 2, p.u ? max(edge, F.top - 32) : p.d ? F.h - edge - h : (F.h - h) / 2, w, h]
}
private func ringOf(_ s: String) -> String { s.isEmpty || s == "none" ? "" : colourOf(s) }
private func backOf(_ S: Moment) -> String {
    let t = S.back.s("type"), c = S.back.s("color")
    if t == "color", !c.isEmpty { return colourOf(c) }
    if t == "camera" { return "cam" }
    if t == "image" { let i = S.back.s("image"); if !i.isEmpty { return "pic:" + i }; if let id = S.imgs.first?.id { return "img:" + id } }
    return S.imgs.last.map { "img:" + $0.id } ?? "cam"
}

// MARK: a moment

struct Frame {
    var t = 0.0, box = 0.0, cam: R, r = 0.0, a = 1.0, head = 0.0, foot: Double, back = ""
    var pics: [PicKey] = [], arts: [String: Art] = [:], order: [String] = [], notes: [String] = []
    var sh = 1.0, ring = "", o = 1.0, w = 1.0, near = 0.0, gone = false, zoom = false
    init(_ F: Format) { cam = [0, 0, F.w, F.h]; foot = F.h }
    mutating func put(_ id: String, _ art: Art) { if arts[id] == nil { order.append(id) }; arts[id] = art }
    /// Nothing changes from one to the other
    func same(_ k: Frame) -> Bool {
        box == k.box && cam == k.cam && r == k.r && a == k.a && head == k.head && foot == k.foot && back == k.back && pics == k.pics
            && sh == k.sh && ring == k.ring && o == k.o && w == k.w && near == k.near && order == k.order && order.allSatisfy { arts[$0]!.box == k.arts[$0]!.box && arts[$0]!.size == k.arts[$0]!.size && arts[$0]!.sig == k.arts[$0]!.sig }
    }
}
/// Where each piece went when it came, while it stays as it came: nothing moves while it's on screen
struct Placed { var sig: String; var zone: String; var rect: R; var art: Art? }
typealias Memory = [String: Placed]

func measured(_ F: Format, _ S: Moment, _ pics: [String: Pic], _ memory: inout Memory) -> Frame {
    for x in S.imgs { x.alpha = pics[x.id]?.alpha ?? false }
    let G = strip(F, S.caps), mode = modeOf(S.cam), c = S.cam, shape = c.s("shape")
    var k = Frame(F)
    // The camera, where it was said
    switch mode {
    case "half":
        let (first, rect) = halfBox(F, placeOf(c.s("place"))), half = F.wide ? F.w / 2 : F.h / 2
        let seam = 0.0
        k.box = 1; k.cam = rect; k.r = cornered(rect, shape, 0).r
        k.head = F.wide ? 0 : first ? min(F.top, 170) / 2 : half + seam - 8; k.foot = F.wide ? F.h : first ? half - seam + 8 : (F.tall ? F.h - F.bottom : F.h)
    case "corner", "box":
        let s = cornered(mode == "corner" ? cornerBox(F, placeOf(c.s("place")), c, S.caps) : ownBox(F, c), shape, 44)
        k.box = 1; k.cam = s.rect; k.r = s.r; k.head = max(0, s.rect[1]); k.foot = min(F.h, s.rect[1] + s.rect[3])
    case "off":
        let s = cornered(cornerBox(F, placeOf("bottom right"), c.without("size"), S.caps), shape, 44)
        k.box = 1; k.gone = true; k.cam = inner(s.rect, 0.8); k.r = s.r; k.a = 0; k.head = k.cam[1]; k.foot = k.cam[1] + k.cam[3]
    default: break
    }
    k.w = SPEED[c.s("speed")] ?? 1
    if k.box > 0 {
        k.sh = c.on("shadow") ? 1 : 0; k.ring = ringOf(c.s("outline")); k.o = SEEN[c.s("opacity")] ?? 1
        k.near = max(S.zoomed ? 1 : 0, ["close": 1, "very close": 2][c.s("closeness")] ?? 0); k.back = backOf(S)
    }
    // Each piece where it went when it came; the new ones beside what's already in their zone (the camera's box counts)
    let here = S.imgs + S.texts + S.lists, ids = Set(here.map(\.id))
    memory = memory.filter { ids.contains($0.key) }
    var taken: [String: [R]] = [:]
    if mode == "corner" || mode == "box", let z = cellOf(c.s("place")).map({ "\($0.row)\($0.col)" }) { taken[z] = [k.cam] }
    for x in here { if let m = memory[x.id], m.sig == sig(x, mode) { taken[m.zone, default: []].append(m.rect) } }
    for x in here.sorted(by: { $0.t < $1.t }) {
        let s = sig(x, mode)
        if memory[x.id]?.sig != s { memory[x.id] = place(F, S, G, x, pics, mode, &taken).map { Placed(sig: s, zone: $0.zone, rect: $0.rect, art: $0.art) } ?? nil }
        guard let m = memory[x.id] else { k.notes.append(x.kind == "image" ? "an image doesn’t fit there" : x.kind == "list" ? "the list doesn’t fit there" : "the text doesn’t fit there"); continue }
        if x.kind == "image" {
            guard let own = pics[x.id] else { continue }
            let pic = cropped(own, x, m.rect[2] / m.rect[3], F.w / F.h), whole = m.zone == "full" || m.zone.hasSuffix("half")
            let r = cornered(m.rect, x.shape, whole ? 0 : 28)
            // A whole part of the frame behind them when they're in a box of their own; anything else over them
            let z: Double = whole && k.box > 0 ? -2 : m.zone == "face" ? 6 : 5
            k.pics.append(drawnPic(x, Drawn(at: r.rect, crop: pic.crop, r: min(r.r, min(r.rect[2], r.rect[3]) / 2), face: m.zone == "face" ? faceK(F, S, x, pic) : nil), z: z))
        } else if let art = m.art { k.put(x.id, art) }
    }
    for id in k.order { let solid = solidUnder(F, k, k.arts[id]!.ink); k.arts[id]!.solid = solid; k.arts[id]!.sig += solid }
    return k
}
/// What it was placed with: if it changes, it's placed again
private func sig(_ x: Item, _ mode: String) -> String {
    "\(x.placeName)|\(x.sizeName)|\(x.shape)|\(x.p.s("text"))|\(x.p.s("font"))|\(x.p.s("scale"))|\(x.p.on("panel"))|\(x.p.s("flow"))|\(x.list?.items.count ?? 0)|\(x.p["crop"]?.json ?? "")|\(mode)"
}
/// Its place, once: a zone, a whole part, or the face. nil: it doesn't fit
private func place(_ F: Format, _ S: Moment, _ G: Strip, _ x: Item, _ pics: [String: Pic], _ mode: String, _ taken: inout [String: [R]]) -> (zone: String, rect: R, art: Art?)? {
    let said = !x.placeName.isEmpty, placeName = x.placeName.isEmpty || (cellOf(x.placeName) == nil && !["full", "face"].contains(x.placeName) && !x.place.half) ? standardZone(x.kind) : x.placeName
    let caps = !S.noCaps
    // The whole frame, or half of it
    if placeName == "full" || placeOf(placeName).half {
        let a = placeName == "full" ? [0, 0, F.w, F.h] : halfBox(F, placeOf(placeName)).rect
        if x.kind == "image" {
            guard let own = pics[x.id] else { return nil }
            let pic = cropped(own, x, a[2] / a[3], F.w / F.h), even = min(pic.w / pic.h / (a[2] / a[3]), a[2] / a[3] / (pic.w / pic.h))
            // It covers it if a quarter of it at most is lost; if not, whole, edge to edge
            let q = even >= 0.75 ? max(a[2] / pic.w, a[3] / pic.h) : min(a[2] / pic.w, a[3] / pic.h)
            return (placeName, [a[0] + (a[2] - pic.w * q) / 2, a[1] + (a[3] - pic.h * q) / 2, pic.w * q, pic.h * q], nil)
        }
        let s = safeArea(F)
        var inside: R = [max(a[0], s[0]), max(a[1], s[1]), min(a[0] + a[2], s[0] + s[2]) - max(a[0], s[0]), min(a[1] + a[3], s[1] + s[3]) - max(a[1], s[1])]
        // Over all the width: in its middle, the same margin both sides
        if placeName == "full" || placeOf(placeName).u || placeOf(placeName).d { let l = inside[0] - a[0], r = a[0] + a[2] - inside[0] - inside[2], m = max(l, r); inside = [a[0] + m, inside[1], a[2] - 2 * m, inside[3]] }
        return art(F, x, inside, 1, 1).map { o in let r = centred(inside, o); return (placeName, r, artAt(x, o, r, x.p.on("panel"))) }
    }
    // On the face, following it
    if placeName == "face" {
        let f = S.face ?? faceOf(nil, F, 0, 0)
        if x.kind == "image" {
            guard let own = pics[x.id] else { return nil }
            let pic = cropped(own, x, 1, F.w / F.h)
            return (placeName, onFace(f, pic.w / pic.h, x).rect, nil)
        }
        let head: R = [max(SIDE, f[0] - f[2] * 0.3), f[1] - f[3] * 0.38, min(F.w - 2 * SIDE, f[2] * 1.6), f[3] * 1.42]
        return art(F, x, head, 1, 1).map { o in let r = centred(head, o); return (placeName, r, artAt(x, o, r, x.p.on("panel"))) }
    }
    // One of the nine zones
    guard let (row, col) = cellOf(placeName) else { return nil }
    let zone = "\(row)\(col)"
    var a = room(F, G, x, caps, said)
    // In the middle column, in the middle of the video (as the captions): the same margin both sides, the wider one
    // (the safe part keeps the buttons' side clear, and centred in it a title sat to the left)
    if col == 1 { let m = max(a[0], F.w - a[0] - a[2]); a = [m, a[1], F.w - 2 * m, a[3]] }
    var w: Double, h: Double, made: Art? = nil
    if x.kind == "image" {
        guard let own = pics[x.id] else { return nil }
        let pic = cropped(own, x, 1, F.w / F.h), side = min(a[2], a[3])
        // A cut-out (an emoji) by its side; a photo by the part of the frame it takes
        let k = x.alpha ? sized(x.sizeName, ["mini": 0.12, "small": 0.18, "large": 0.5, "huge": 0.7, "full": 1], 0.3)
                        : sized(x.sizeName, ["mini": 0.25, "small": 0.4, "large": 0.8, "huge": 0.9, "full": 1], 0.6)
        let q = x.alpha ? min(side * k / pic.w, side * k / pic.h) : min(a[2] * k / pic.w, a[3] * k / pic.h), f = min(1, a[2] / (pic.w * q), a[3] / (pic.h * q))
        w = pic.w * q * f; h = pic.h * q * f
        if x.shape == "circle" { w = min(w, h); h = w }
    } else {
        guard let o = art(F, x, a, col == 1 ? 1 : 0.62, x.kind == "list" ? 0.85 : 0.45) else { return nil }
        made = o; w = o.w; h = o.h
    }
    var rect: R = [a[0] + (a[2] - w) * Double(col) / 2, a[1] + (a[3] - h) * Double(row) / 2, w, h]
    // A text in chips: each line's background goes out of the letters; it's the background that keeps to the margins
    if let o = made, x.kind == "text", chipsOf(x), !x.p.on("panel") {
        let (px, py) = chipPads(o.size)
        rect[0] += col == 0 ? px : col == 2 ? -px : 0; rect[1] += row == 0 ? py : row == 2 ? -py : 0
    }
    // Nobody placed it and something's already there (in its zone, or one that's bigger than its own): beside it, inside the safe part; if there's no room beside, under it (over it at the bottom)
    for _ in 0..<3 where !said {
        let near: (R) -> Bool = { o in let wider: R = [o[0] - AIR / 2, o[1] - AIR / 2, o[2] + AIR, o[3] + AIR]; return meets(rect, wider) }
        guard let last = (taken[zone] ?? []).last(where: near) ?? Array(taken.values.joined()).last(where: near) else { break }
        let right = col == 2 ? last[0] - AIR - w : last[0] + last[2] + AIR
        if right >= a[0], right + w <= a[0] + a[2] { rect[0] = right; rect[1] = last[1] + (last[3] - h) * Double(row) / 2 }
        else { rect[1] = min(max(row == 2 ? last[1] - AIR - h : last[1] + last[3] + AIR, a[1]), a[1] + a[3] - h) }
    }
    taken[zone, default: []].append(rect)
    return (zone, rect, made.map { artAt(x, $0, rect, x.p.on("panel")) })
}
private func centred(_ a: R, _ o: Art) -> R { [a[0] + (a[2] - o.w) / 2, a[1] + (a[3] - o.h) / 2, o.w, o.h] }
/// A text or a list at the biggest letter it fits with, in a part of the zone's room
private func art(_ F: Format, _ x: Item, _ a: R, _ wide: Double, _ tall: Double) -> Art? {
    let pad = x.p.on("panel") ? 32.0 : 0, b: R = [a[0] + pad, a[1] + pad, a[2] * wide - 2 * pad, a[3] * tall - 2 * pad]
    if b[2] < 120 || b[3] < 40 { return nil }
    return x.kind == "text" ? fitText(F, x, b) : fitPoints(F, x, b)
}

// MARK: images

struct Drawn { var at: R; var crop: R? = nil; var r: Double; var face: R? = nil }
func most(_ p: Pic) -> Double { p.crop != nil ? 6 : 3 }   // a part of an image is fewer pixels: it may grow more
func drawnPic(_ x: Item, _ g: Drawn, z: Double) -> PicKey {
    let fill = x.p.s("background")
    return PicKey(id: x.id, at: g.at, crop: g.crop, r: x.alpha && x.shape.isEmpty && fill.isEmpty ? 0 : g.r, z: z, o: SEEN[x.p.s("opacity")] ?? 1,
                  sh: x.p.on("shadow") ? 1 : 0, ring: ringOf(x.p.s("outline")), in: x.p.s("enter"), out: x.p.s("exit"), w: SPEED[x.p.s("speed")] ?? 1,
                  cut: x.alpha ? true : nil, fill: x.alpha && !fill.isEmpty ? colourOf(fill) : nil, face: g.face)
}
private func onFace(_ f: R, _ ratio: Double, _ x: Item) -> (face: R, rect: R) {
    let k = 1.6 * (sized(x.sizeName, ["mini": 0.4, "small": 0.7, "large": 1.35, "huge": 1.8, "full": 2.4], 1)), circle = x.shape == "circle"
    let w = circle ? k : k * ratio.squareRoot(), h = circle ? k : k / ratio.squareRoot()
    return ([w, h, -0.1].map { tenth($0, 4) }, [f[0] + f[2] / 2 - w * f[3] / 2, f[1] + f[3] * 0.4 - h * f[3] / 2, w * f[3], h * f[3]])
}
/// The engine moves an image on the face with it: its size by the face's
private func faceK(_ F: Format, _ S: Moment, _ x: Item, _ pic: Pic) -> R { onFace(S.face ?? faceOf(nil, F, 0, 0), pic.w / pic.h, x).face }

// MARK: lists: the biggest letter with which they fit, never one that can't be read on a phone

private func wrap(_ text: String, _ size: Double, _ width: Double) -> [String]? {
    var rows: [String] = []
    for w in text.words {
        if let l = rows.last, widthOf("\(l) \(w)", BOLD, size) <= width { rows[rows.count - 1] += " \(w)" }
        else { if widthOf(w, BOLD, size) > width { return nil }; rows.append(w) }
    }
    return rows
}
private func wrapAll(_ items: [ListPoint], _ size: Double, _ width: Double, _ most: Int) -> [[String]]? {
    var out: [[String]] = []
    for i in items { guard let r = wrap(i.text, size, width), r.count <= most else { return nil }; out.append(r) }
    return out
}
private func fitPoints(_ F: Format, _ x: Item, _ a: R) -> Art? {
    let items = x.list?.items ?? [], n = items.count, marks = x.p.s("marks"), one = x.p.s("flow") == "one", across = x.p.s("flow") == "horizontal"
    // Each point on its own background (the default), unless they're in one box or bare: room for its margins
    let chips = x.p.on("chips") && !x.p.on("panel")
    func done(_ art: Art) -> Art { var o = art; o.chips = chips; return o }
    let top = ((F.wide ? 72 : 58) * (LETTER[x.sizeName] ?? (one ? 1.3 : 1))).rounded()
    for size in stride(from: top, through: F.wide ? 44 : 38, by: -2) {
        let ball = marks == "none" ? 0 : marks == "dots" ? (size * 0.62).rounded() : (size * 1.24).rounded(), tab = ball > 0 ? ball + (size * 0.36).rounded() : 0, line = size * 1.2, gap = size * 0.4
        let (px, py) = chips ? chipPads(size) : (0, 0)
        func width(_ rows: [String]) -> Double { rows.map { widthOf($0, BOLD, size) }.max() ?? 0 }
        if across {
            let between = 32.0, col = (a[2] - between * Double(n - 1)) / Double(n)
            guard let parts = wrapAll(items, size, col - 2 * px, 4) else { continue }
            let headH = ball > 0 ? ball + size * 0.3 : 0, h = headH + Double(parts.map(\.count).max()!) * line + 2 * py
            if h > a[3] { continue }
            return done(Art(size: size, line: line, w: a[2], h: h, ball: ball, marks: marks, across: true, items: parts.enumerated().map { i, r in ArtItem(rows: r, cx: Double(i) * (col + between) + col / 2, y: headH + py) }))
        }
        guard let parts = wrapAll(items, size, a[2] - tab - 2 * px, 3) else { continue }
        let wide = tab + parts.map(width).max()! + 2 * px
        if one {
            let h = Double(parts.map(\.count).max()!) * line + 2 * py
            if h > a[3] { continue }
            return done(Art(size: size, line: line, w: wide, h: h, ball: ball, marks: marks, one: true, items: parts.map { r in let at = (wide - tab - width(r) - 2 * px) / 2 + px; return ArtItem(rows: r, x: at, tx: at + tab, y: (h - Double(r.count) * line) / 2) }))
        }
        let tall = parts.map { Double($0.count) * line + 2 * py }, h = tall.reduce(0, +) + gap * Double(n - 1)
        if h > a[3] {
            // In two columns, while it can be read
            if n < 4 { continue }
            let between = 36.0, col = (a[2] - between) / 2, half = (n + 1) / 2
            guard let two = wrapAll(items, size, col - tab - 2 * px, 3) else { continue }
            let hs: [Double] = (0..<half).map { r in
                let other = half + r < n ? two[half + r].count : 0
                return Double(max(two[r].count, other)) * line + 2 * py
            }
            let h2: Double = hs.reduce(0, +) + gap * Double(half - 1)
            if h2 > a[3] { continue }
            return done(Art(size: size, line: line, w: a[2], h: h2, ball: ball, marks: marks, items: two.enumerated().map { i, rows in
                let r = i % half, c = Double(i / half)
                return ArtItem(rows: rows, x: c * (col + between) + px, tx: c * (col + between) + tab + px, y: hs[..<r].reduce(0, +) + gap * Double(r) + py)
            }))
        }
        return done(Art(size: size, line: line, w: wide, h: h, ball: ball, marks: marks, items: parts.enumerated().map { i, rows in ArtItem(rows: rows, x: px, tx: tab + px, y: tall[..<i].reduce(0, +) + gap * Double(i) + py) }))
    }
    return nil
}
/// The colour there is right behind a piece; "": the camera, an image, or both
private func solidUnder(_ F: Format, _ k: Frame, _ box: R) -> String {
    if k.pics.contains(where: { meets($0.at, box) }) { return "" }
    if k.box > 0 { return k.back.hasPrefix("#") && (k.a == 0 || k.gone || !meets(k.cam, box)) ? k.back : "" }
    return ""
}
