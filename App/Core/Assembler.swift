import Foundation

// Claude's layout (prompts/assembler.txt) in the words the rest of Roger already speaks: what choices() reads after
// recording, and the ops applyOps() does after a correction. A translation, nothing decided here; what can't be
// translated is said, never dropped.

/// What an assembler item becomes: changes to pieces, camera moves, images to look for, and what it couldn't be
struct Pieces { var montage: [J] = []; var effects: [J] = []; var seek: [J] = []; var doubts: [(words: [Int], why: String)] = [] }

/// The pieces of the assembler's items. texts: how many text:N there already are; found: what was already looked for in this answer
func pieces(_ items: [J], _ n: Int, _ images: [Picture], texts: Int = 0) -> Pieces {
    var out = Pieces(), found: [String: String] = [:], texts = texts
    func word(_ j: J?) -> Int? { isWord(j, n) }
    for it in items {
        let kind = it["kind"]?.s ?? "", what = (it["what"]?.text ?? "").trimmed, at = word(it["from_word"])
        let orderWords = (it["order_words"]?.a ?? []).compactMap { word($0) }
        var props = styled(it)
        // At the very start or end of the video, instead of from a word
        let edge = it["at"]?.s.flatMap { ["start", "end"].contains($0) ? $0 : nil }
        func put(_ piece: String, _ p: Obj, at: Int?) {
            var o = Obj([("piece", .str(piece)), ("at", .num(Double(at ?? -1))), ("set", .obj(p))])
            if let edge { o["with"] = .str(edge); o["at"] = .num(-1) }
            if let u = word(it["until_word"]) { o["until"] = .num(Double(u)) }
            if let s = it["seconds"]?.n, s > 0, piece != "transition" { o["seconds"] = .num(s) }
            if let c = copyOf(it) { o["copy"] = .str(c) }
            out.montage.append(.obj(o))
        }
        switch kind {
        case "emoji", "image":
            guard let id = image(kind, what, images, &found, &out.seek) else { out.doubts.append((orderWords, "I didn’t get which image")); continue }
            props["seen"] = .bool(true); put(id, props, at: at)
        case "text":
            if what.isEmpty { out.doubts.append((orderWords, "I didn’t get what the text says")); continue }
            texts += 1; props["text"] = .str(what); props["seen"] = .bool(true)
            if let r = it["role"]?.s, ["title", "text"].contains(r) { props["role"] = .str(r == "title" ? "title" : "paragraph") }
            put("text:\(texts)", props, at: at)
        case "list":
            guard let k = Int(what.sub("\\D", "")) else { out.doubts.append((orderWords, "I didn’t get which list")); continue }
            props["seen"] = .bool(true); put("list:\(k)", props, at: -1)
        case "camera":
            switch what {
            case "off": props = Obj([("seen", .bool(false))])
            case "full": props["seen"] = .bool(true); props["place"] = .str("full"); props["size"] = .str("")
            default: props["seen"] = .bool(true); props["enter"] = nil; if what == "half", props["place"] == nil { props["place"] = .str("bottom half") }
            }
            put("camera", props, at: at)
        case "zoom":
            guard let at else { out.doubts.append((orderWords, "I didn’t get where the zoom goes")); continue }
            let style = what.sub("\\s*x\\s*[\\d.,]+", "", i: true).trimmed, times = what.match("x\\s*([\\d.,]+)", i: true)?[1]
            // It comes back by itself; with where it comes back, it stays until then
            let stays = word(it["until_word"]).flatMap { $0 > at + 1 ? $0 : nil }
            out.effects.append(.obj(Obj([("at", .num(Double(at))), ("kind", .str(stays != nil ? "close" : "zoom")), ("times", times.map { .str($0) } ?? .num(0))])))
            if let u = stays { out.effects.append(.obj(Obj([("at", .num(Double(u))), ("kind", .str("return"))]))) }
            var p = props.without("place").without("size").without("enter")
            if !style.isEmpty, style != "normal", ZoomStyle(rawValue: style) != nil { p["style"] = .str(style) }
            if !p.isEmpty { out.montage.append(.obj(Obj([("piece", .str("zoom")), ("at", .num(Double(at))), ("set", .obj(p))]))) }
        case "filter":
            var p = props; p["style"] = .str(what); put("filter", p, at: at)
        case "transition":
            if at == nil, edge == nil { out.doubts.append((orderWords, "I didn’t get where the transition goes")); continue }
            // How long a transition lasts is its own: not seconds on screen
            var p = props; p["style"] = .str(what.isEmpty ? "crossfade" : what)
            if p["duration"] == nil, let s = it["seconds"]?.n, s > 0 { p["duration"] = .num(s) }
            put("transition", p, at: at)
        case "captions":
            var p = props
            if let z = it["zone"]?.s, let h = capHeight(z) { p["place"] = .str(h) }
            if !p.isEmpty { out.montage.append(.obj(Obj([("piece", .str("captions")), ("at", .num(-1)), ("set", .obj(p))]))) }
        case "background":
            // An image as any other: one of theirs, or looked for on the internet
            if !props.s("image").isEmpty { guard let id = image("image", props.s("image"), images, &found, &out.seek) else { out.doubts.append((orderWords, "I didn’t get which image")); continue }; props["image"] = .str(id) }
            if !props.isEmpty { put("background", props, at: at) }
        default:
            out.doubts.append((orderWords, "I can’t do that yet"))
        }
    }
    return out
}
/// How an item looks, in the pieces' names: where, how big, how it comes in, and its style
/// On a phrase that's said twice (copies): only in the copy, only where it was said, or (nil) both
private func copyOf(_ it: J) -> String? { ["copy": "copy", "original": "original"][it["in"]?.s ?? ""] }
/// The shortcuts made or changed, with each image they put as the one found now (looked for once, with what else is
/// looked for in this answer), never looked for again in another video
func savedImages(_ s: Obj, _ images: [Picture], _ seek: inout [J]) -> Obj {
    var s = s, out: [J] = []
    for add in s["add"]?.a ?? [] {
        guard var x = add.o else { out.append(add); continue }
        var puts: [J] = []
        for p in add["puts"]?.a ?? [] {
            guard ["image", "emoji"].contains(p["kind"]?.s ?? ""), var q = p.o else { puts.append(p); continue }
            let what = (p["what"]?.text ?? "").trimmed
            if images.contains(where: { $0.id == what }) { puts.append(p); continue }
            if !plain(what).isEmpty, let mine = images.first(where: { plain($0.name) == plain(what) }) { q["what"] = .str(mine.id); puts.append(.obj(q)); continue }
            let k = p["kind"]?.s == "emoji" ? what : what.sub("^internet:\\s*", "", i: true).trimmed
            if k.isEmpty { continue }
            let id = seek.first(where: { $0["what"]?.s == k })?["id"]?.s ?? "shortcut\(seek.count + 1)"
            if !seek.contains(where: { $0["id"]?.s == id }) { seek.append(.obj(Obj([("id", .str(id)), ("what", .str(k)), ("search", .str(k)), ("type", .str(p["kind"]?.s == "emoji" ? "emoji" : "photo")), ("name", .str(k.upTo(40)))]))) }
            q["what"] = .str(id); puts.append(.obj(q))
        }
        x["puts"] = .arr(puts); out.append(.obj(x))
    }
    if s["add"] != nil { s["add"] = .arr(out) }
    return s
}
/// How a piece looks, in the engine's words: zone and size, outside the style or in it
func styled(_ it: J) -> Obj {
    let SIZE = ["small": "small", "medium": "normal", "large": "large", "full": "full"]
    var props = (it["style"]?.o ?? Obj()).without("zone", "size")
    if let z = (it["zone"] ?? it["style"]?["zone"])?.s, !z.isEmpty {
        props["place"] = .str(["center left": "left", "center right": "right"][z] ?? z)
    }
    if let s = (it["size"] ?? it["style"]?["size"])?.s, let t = SIZE[s] ?? SIZE[plain(s)] { props["size"] = .str(t) }
    if let e = it["effect"]?.s, let x = e == "pop" ? "grow" : Catalog.names("image", "enter")!.contains(e) ? e : nil { props["enter"] = .str(x) }
    return props
}
/// One of theirs by id or name; anything else is looked for (an emoji, or "internet: …"), once per answer
private func image(_ kind: String, _ what: String, _ images: [Picture], _ found: inout [String: String], _ seek: inout [J]) -> String? {
    if kind == "image", let p = images.first(where: { $0.id == what }) ?? images.first(where: { plain($0.name) == plain(what) }) { return p.id }
    let q = kind == "emoji" ? what : what.sub("^internet:\\s*", "", i: true).trimmed
    if q.isEmpty { return nil }
    if let f = found[q] { return f }
    let id = "new\(found.count + 1)"; found[q] = id
    seek.append(.obj(Obj([("id", .str(id)), ("what", .str(q)), ("search", .str(q)), ("type", .str(kind == "emoji" ? "emoji" : "photo")), ("name", .str(q.upTo(40)))])))
    return id
}
private func span(_ f: Int, _ t: Int) -> J { .obj(Obj([("from", .num(Double(f))), ("to", .num(Double(t)))])) }

// MARK: after recording

/// What couldn't be done of an op, for the person: never only in the log
func couldnt(_ o: J, _ pics: [String: Pic]) -> String {
    let id = o["piece"]?.s ?? o["id"]?.s ?? ""
    if kindOf(id) == "image", o["op"]?.s == "set" { return "Couldn’t put “\(pics[id]?.name ?? "an image")”" }
    let what = ["cut": "a cut", "move": "a move", "repeat": "the repeated part", "zoom": "a zoom", "close": "a zoom", "return": "a zoom", "list": "a list", "caption": "a caption fix", "gap": "a pause", "paste": "the video before or after"][o["op"]?.s ?? ""]
        ?? (kindOf(id) == "image" && pics[id] == nil ? nil : pieceWord(id, pics, "a")) ?? "part of it"
    return "Couldn’t do \(what)"
}
private func pieceWord(_ id: String, _ pics: [String: Pic], _ a: String) -> String? {
    if let n = pics[id]?.name { return "“\(n)”" }
    let k = CAN[id] != nil ? id : kindOf(id)
    return ["text": "\(a) text", "list": "\(a) list", "camera": "the camera", "corner": "the camera", "image": a == "a" ? "an image" : "\(a) image", "transition": "\(a) transition", "filter": "\(a) filter", "zoom": "\(a) zoom", "captions": "the captions", "background": "the background"][k]
}
/// Of how a piece was asked to look, what can't be: said, never dropped. A value that exists nowhere, one beyond what can be (kept to the most),
/// a text too long. The format's safe part isn't this: it's where the zones are
func unused(_ o: J, _ plan: Plan) -> [String] {
    let name = o["op"]?.s ?? ""
    guard ["set", "adjust", "default"].contains(name) else { return [] }
    let id = o["piece"]?.s ?? plan.layout.changes.first { $0.id == o["id"]?.s }?.piece ?? ""
    let kind = CAN[id] != nil ? id : kindOf(id), what = pieceWord(id, plan.pics, "the") ?? "it"
    var out: [String] = []
    if let v = o["seconds"], let n = leading(v), let got = cleanSecs(v), abs(got - n) > 0.05 { out.append("\(what.capitalFirst) lasts \(J.num(got).text) s, the \(got > n ? "least" : "most") it can") }
    guard let props = o["set"]?.o, !props.isEmpty else { return out }
    let kept = cleanSet(kind, .obj(props), plan.pics)
    for (k0, v) in props where !v.isNull && v != .str("") && !(name == "default" && ["seen", "text", "image"].contains(k0)) {
        let k = k0
        guard let got = kept[k] else {
            if k == "background", kept["panel"] != nil { continue }
            out.append("Couldn’t use “\(v.o.map { _ in k } ?? v.text)” for \(what)"); continue
        }
        if let a = leading(v), let b = got.n, abs(a - b) > 0.05 { out.append("\(what.capitalFirst): \(J.num(b).text) instead of \(J.num(a).text), the \(b > a ? "least" : "most") it can") }
        if k == "text", got.text.hasSuffix("…"), !v.text.trimmed.hasSuffix("…") { out.append("The text was too long: shortened") }
    }
    return out
}

/// After recording, Claude's layout is a correction made on the raw take (rawPlan): the same ops, in the same order a person's would go.
/// Pieces first, so one on a word that's then cut lands on the next one that stays. What was said to Roger, by what it asked for (measured)
func asksIn(_ a: J, _ n: Int) -> [(from: Int, to: Int, kind: String)] {
    let ORDER = ["emoji": "image", "image": "image", "text": "layout", "list": "list", "camera": "layout", "zoom": "zoom", "filter": "filter", "transition": "transition", "captions": "layout", "background": "layout", "shortcut": "layout"]
    var kinds: [Int: String] = [:]
    for it in a["items"]?.a ?? [] { if let o = ORDER[it["kind"]?.s ?? ""] { for w in (it["order_words"]?.a ?? []).compactMap({ isWord($0, n) }) { kinds[w] = kinds[w] ?? o } } }
    let moved = !(a["moves"]?.a ?? []).isEmpty
    return (a["cuts"]?.a ?? []).compactMap { c in
        guard c["why"]?.s == "to_roger", let f = isWord(c["from"], n), let t = isWord(c["to"], n), t >= f else { return nil }
        return (f, t, (f...t).compactMap { kinds[$0] }.first ?? (moved ? "move" : "other"))
    }
}
/// Said to Roger while recording, never in the video: every word of what was asked (its order_words) is cut, also the ones
/// Claude's cuts left out ("a photo of a monster" left between two cuts of the same order)
/// told: the words said holding Space (always cut, whether Claude saw an order in them or not)
func ordersCut(_ a: J, _ n: Int, told: Set<Int> = []) -> J {
    var cut = Set<Int>()
    for c in a["cuts"]?.a ?? [] { if let f = isWord(c["from"], n), let t = isWord(c["to"], n), t >= f { cut.formUnion(f...t) } }
    let asked = Set((a["items"]?.a ?? []).filter { $0["asked"]?.s == "user" }.flatMap { ($0["order_words"]?.a ?? []).compactMap { isWord($0, n) } }).union(told.filter { $0 < n })
    let left = asked.subtracting(cut).sorted()
    guard !left.isEmpty else { return a }
    var runs: [(Int, Int)] = []
    for w in left { if let l = runs.last, l.1 + 1 == w { runs[runs.count - 1].1 = w } else { runs.append((w, w)) } }
    var o = a.o ?? Obj(), cuts = a["cuts"]?.a ?? []
    for (f, t) in runs { cuts.append(.obj(Obj([("from", .num(Double(f))), ("to", .num(Double(t))), ("why", .str("to_roger"))]))) }
    o["cuts"] = .arr(cuts)
    return .obj(o)
}
/// What Claude doubted, by its words
func doubtsIn(_ a: J, _ n: Int) -> [Doubt] {
    (a["doubts"]?.a ?? []).compactMap { d in
        let w = (d["words"]?.a ?? []).compactMap { isWord($0, n) }, why = (d["why"]?.text ?? "").trimmed
        guard let f = w.min(), let t = w.max(), !why.isEmpty else { return nil }
        return Doubt(from: f, to: t, why: why)
    }
}
/// Lists first (what's said of one needs it there), then the pieces, then the cuts: what lands on a word that goes, goes to the next one
func inOrder(_ ops: [J]) -> [J] {
    func rank(_ o: J) -> Int { let k = o["op"]?.s ?? ""; return k == "list" ? 0 : ["cut", "move", "repeat"].contains(k) ? 2 : 1 }
    return ops.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
}

// MARK: a correction

/// What Claude answered to a correction, as the ops the app does ({"ops":[…],"doing","done","no"}, what fixed() reads)
func correction(_ said: J, _ plan: Plan, _ edit: Edit, _ images: [Picture], shortcuts: [Shortcut] = [], recorded: Bool = false, told: Set<Int> = []) -> J {
    let n = edit.heard.count, s = withShortcuts(said, shortcuts, n, images), a = recorded ? ordersCut(s, n, told: told) : s
    func word(_ j: J?) -> Int? { isWord(j, n) }
    func op(_ name: String, _ kv: [(String, J)]) -> J { .obj(Obj([("op", .str(name))] + kv)) }
    func num(_ x: Int) -> J { .num(Double(x)) }
    var ops: [J] = []
    let KIND = ["filler": "filler", "repetition": "repetition", "false_start": "slip", "to_roger": "order", "other": "slip"]
    for c in a["cuts"]?.a ?? [] { if let f = word(c["from"]), let t = word(c["to"]) { ops.append(op("cut", [("from", num(f)), ("to", num(t)), ("kind", .str(KIND[c["why"]?.s ?? ""] ?? "slip"))])) } }
    for c in a["uncut"]?.a ?? [] { if let f = word(c["from"]), let t = word(c["to"]) { ops.append(op("restore", [("from", num(f)), ("to", num(t))])) } }
    var lost: [String] = []
    for m in a["moves"]?.a ?? [] { if let f = word(m["from"]), let t = word(m["to"]), let b = word(m["before"]) { ops.append(op("move", [("from", num(f)), ("to", num(t)), ("before", num(b))])) } else { lost.append("I didn’t get where to move it") } }
    for c in a["copies"]?.a ?? [] {
        guard let f = word(c["from"]), let t = word(c["to"]) else { lost.append("I didn’t get what to repeat"); continue }
        let b = word(c["before"])
        ops.append(op("repeat", [("from", num(f)), ("to", num(t))] + (b.map { [("before", num($0))] } ?? [("where", .str(c["before"]?.s == "end" ? "end" : "start"))])))
    }
    for u in a["uncopy"]?.a ?? [] { if let w = word(u) { ops.append(op("unrepeat", [("from", num(w))])) } }
    for f in a["fixes"]?.a ?? [] { if let w = word(f["n"]) { ops.append(op("caption", [("n", num(w)), ("text", f["text"] ?? .str(""))])) } }

    // New pieces: as after recording, numbered after the texts there are
    let texts = (plan.layout.changes.map(\.piece) + plan.layout.base.map(\.0)).compactMap { Int($0.match("^text:(\\d+)$")?[1] ?? "") }.max() ?? 0
    var made = pieces(a["items"]?.a ?? [], n, images, texts: texts)
    made.doubts += lost.map { ([], $0) }
    // Changed: only what's said of one that's there
    for c in a["change"]?.a ?? [] {
        // By its own id, or by the piece's (list:0): then each time that piece comes in
        let all = plan.layout.changes, key = c["id"]?.s ?? ""
        let hit = all.filter { $0.id == key }.isEmpty ? all.filter { $0.piece == key } : all.filter { $0.id == key }
        // A piece that's there all along (a list, the captions, the camera): what's said of it, all along
        if hit.isEmpty, plan.layout.base[key] != nil || ["list", "captions", "camera"].contains(kindOf(key)) {
            let props = styled(c)
            if props.isEmpty { made.doubts.append(([], "I didn’t get what to change")) } else { ops.append(op("set", [("piece", .str(key)), ("set", .obj(props))])) }
            continue
        }
        guard let was = hit.first else { made.doubts.append(([], "I didn’t get which one to change")); continue }
        let what = (c["what"]?.text ?? "").trimmed
        for id in hit.map(\.id) {
            // Another image in its place, wherever and however it is
            if !what.isEmpty, id == was.id, kindOf(was.piece) == "image" {
                let theirs = images.contains { $0.id == what || plain($0.name) == plain(what) }
                let k = c["kind"]?.s ?? (theirs || what.hasPrefix("internet:") ? "image" : what.unicodeScalars.contains { $0.properties.isEmojiPresentation } ? "emoji" : "image")
                var seek: [J] = [], found: [String: String] = [:]
                if let to = image(k, theirs || k == "emoji" || what.hasPrefix("internet:") ? what : "internet: " + what, images, &found, &seek) {
                    var target = to
                    if var x = seek.first { target = "change\(ops.count)"; x["id"] = .str(target); made.seek.append(x) }
                    ops.append(op("change", [("from", .str(was.piece)), ("to", .str(target))]))
                }
            }
            var o: [(String, J)] = [("id", .str(id))]
            var props = styled(c)
            // A background's image, as any image: theirs, or looked for on the internet
            if kindOf(was.piece) == "background", !props.s("image").isEmpty {
                var seek: [J] = [], found: [String: String] = [:]
                if let to = image("image", props.s("image"), images, &found, &seek) {
                    var target = to
                    if var x = seek.first { target = "background\(ops.count)"; x["id"] = .str(target); made.seek.append(x) }
                    props["image"] = .str(target)
                }
            }
            if !what.isEmpty, kindOf(was.piece) == "text" { props["text"] = .str(what) }
            if !what.isEmpty, ["filter", "transition"].contains(kindOf(was.piece)) { props["style"] = .str(what) }
            if kindOf(was.piece) == "transition", props["duration"] == nil, let s = c["seconds"]?.n, s > 0 { props["duration"] = .num(s) }
            if !props.isEmpty { o.append(("set", .obj(props))) }
            if let f = word(c["from_word"]) { o.append(("at", num(f))) }
            if let u = c["until_word"], !u.isNull { o.append(("until", u.int.map { $0 >= n ? .num(-1) : num($0) } ?? .num(-1))) }
            if let s = c["seconds"]?.n, s > 0, kindOf(was.piece) != "transition" { o.append(("seconds", .num(s))) }
            if c["in"] != nil { o.append(("copy", .str(copyOf(c) ?? "both"))) }
            if o.count > 1 { ops.append(op("adjust", o)) }
        }
    }
    for r in a["remove"]?.a ?? [] { if let id = r.s { ops.append(op("remove", [("id", .str(id))])) } }
    var shortcutsOp: J? = nil
    if let s = a["shortcuts"]?.o { shortcutsOp = op("shortcuts", [("change", .obj(savedImages(s, images, &made.seek)))]) }
    for s in made.seek { var x = s; x["op"] = .str("search"); ops.append(x) }
    for m in made.montage { var x = m; x["op"] = .str("set"); ops.append(x) }
    for e in made.effects { if let at = e["at"] { ops.append(op(e["kind"]?.s ?? "zoom", [("at", at)] + (e["times"].flatMap { $0 == .num(0) ? nil : [("times", $0)] } ?? []))) } }

    // Lists
    for l in a["lists"]?.a ?? [] {
        let pts = (l["items"]?.a ?? []).compactMap { p -> (Int, J)? in word(p["word"]).map { ($0, p["text"] ?? .str("")) } }.sorted { $0.0 < $1.0 }
        let items: [J] = pts.enumerated().map { i, p in var o = span(p.0, i + 1 < pts.count ? max(p.0, pts[i + 1].0 - 1) : min(n - 1, p.0 + 4)); o["text"] = p.1; return o }
        if !items.isEmpty { ops.append(op("list", [("items", .arr(items))] + (word(l["until_word"]).map { [("until", num($0))] } ?? []))) }
    }
    for c in a["list_change"]?.a ?? [] {
        guard let k = c["list"]?.int else { continue }
        if c["remove"]?.flag == true { ops.append(op("unlist", [("list", num(k))])); continue }
        if let u = c["until_word"]?.int { ops.append(op("until", [("list", num(k)), ("at", .num(Double(u)))])) }
        for p in c["points"]?.a ?? [] { if let id = p["id"]?.s { ops.append(p["text"]?.isNull ?? true ? op("unitem", [("id", .str(id))]) : op("item", [("id", .str(id)), ("text", p["text"]!)])) } }
        for p in c["add"]?.a ?? [] { if let w = word(p["word"]) { ops.append(op("additem", [("list", num(k)), ("from", num(w)), ("to", num(min(n - 1, w + 3))), ("text", p["text"] ?? .str(""))])) } }
    }
    for g in a["pauses"]?.a ?? [] { if let w = g.int, w >= 0, w <= n { ops.append(op("gap", [("n", num(w))])) } }
    if let s = a["silences"]?.s { ops.append(op(s == "keep" ? "hush" : "unhush", [])) }
    // Their videos: whole or the stretch said (its own words, from..to), at the start, the end or before a word of this one
    for p in a["paste"]?.a ?? [] {
        guard let v = p["video"]?.s else { continue }
        let id = images.first { $0.id == v || plain($0.name) == plain(v) }?.id ?? v
        var kv: [(String, J)] = [("video", .str(id))]
        if let b = word(p["before"]) { kv.append(("where", .str("before"))); kv.append(("before", num(b))) }
        else { kv.append(("where", .str(p["where"]?.s == "start" ? "start" : "end"))) }
        if let f = p["from"]?.int, f >= 0 { kv.append(("from", num(f))) }
        if let t = p["to"]?.int, t >= 0 { kv.append(("to", num(t))) }
        ops.append(op("paste", kv))
    }
    if let u = a["unpaste"]?.s { ops.append(op("unpaste", [("where", .str(["start": "start", "end": "end", "all": ""][u] ?? (images.first { plain($0.name) == plain(u) }?.id ?? u)))])) }

    // What the app does, not the video
    if let l = a["look"]?.o {
        if let c = l["text"]?.s { ops.append(op("text", [("color", .str(c))])) }
        if let c = l["back"]?.s { ops.append(op("back", [("color", .str(c))])) }
        if let on = l["captions"], !on.isNull { ops.append(op("captions", [("on", .bool(on.flag))])) }
    }
    if let net = a["net"]?.s, !net.isEmpty { ops.append(op("format", [("to", .str(net))])) }
    if let s = a["from_now_on"] { if s.s == "normal" { ops.append(op("normal", [])) } else if let p = s["piece"]?.s { ops.append(op("default", [("piece", .str(p)), ("set", .obj(styled(s)))])) } }
    if let t = a["always"]?.s, !t.trimmed.isEmpty { ops.append(op("always", [("text", .str(t))])) }
    if let s = a["save"]?.o { ops.append(op("save", [("name", .str((s["name"]?.text ?? "").trimmed))])) }
    if let s = shortcutsOp { ops.append(s) }
    if a["export"]?.flag == true { ops.append(op("export", [])) }
    if let w = a["app"]?.s, !w.isEmpty { ops.append(op("app", [("what", .str(w))])) }

    // Nothing in silence: what couldn't be is said with what was done, or instead of it
    let whys = made.doubts.map(\.why) + (a["doubts"]?.a ?? []).compactMap { ($0["why"]?.text ?? "").trimmed }.filter { !$0.isEmpty }
    var done = (a["done"]?.text ?? "").trimmed, no = (a["no"]?.text ?? "").trimmed
    // All of them: what it couldn't do, and each doubt
    let told = (ops.isEmpty ? whys : ([no] + whys)).filter { !$0.isEmpty }
    if ops.isEmpty { if no.isEmpty { no = told.joined(separator: " · ") } } else if !told.isEmpty { done += (done.isEmpty ? "" : " · ") + told.joined(separator: " · ") }
    var out = Obj([("ops", .arr(ops)), ("doing", a["doing"] ?? .str("")), ("done", .str(done)), ("no", .str(no))])
    if let f = a["missing"] { out["missing"] = f }
    if let r = a["reuse"]?.text.trimmed, !r.isEmpty { out["reuse"] = .str(r.upTo(30)) }
    if let r = a["network"] { out["network"] = r }
    return .obj(out)
}
