import Foundation

// What Claude answers, made into a plan; and what it's told.

struct Note: Codable, Equatable { var id: String; var text: String; var all = false }
/// A picture that isn't theirs: what's said of it, so it can be looked for
struct Wanted { var id: String; var what: String; var search: String; var type: String; var name: String; var other = "" }
func cleanWanted(_ o: J?) -> Wanted? {
    func t(_ k: String, _ n: Int) -> String { (o?[k]?.text ?? "").trimmed.upTo(n) }
    let what = t("what", 120), search = t("search", 80).isEmpty ? what : t("search", 80)
    if search.isEmpty { return nil }
    let name = t("name", 40).isEmpty ? search.upTo(40) : t("name", 40), type = t("type", 20)
    return Wanted(id: t("id", 20), what: what.isEmpty ? search : what, search: search, type: ["meme", "logo", "person", "photo", "emoji"].contains(type) ? type : "photo", name: name.capitalFirst, other: t("other", 20))
}
/// The same orders, with the images that came where Claude only had a name for them
func withIds(_ ops: [J], _ ids: [String: String]) -> [J] { ids.reduce(J.arr(ops)) { swapPiece($0, $1.key, $1.value) }.a }

func prompt(_ name: String) -> String {
    let b = Bundle.main, url = b.url(forResource: name, withExtension: "txt", subdirectory: "prompts") ?? b.url(forResource: name, withExtension: "txt")
        ?? ProcessInfo.processInfo.environment["ROGER_PROMPTS"].map { URL(fileURLWithPath: $0).appendingPathComponent(name + ".txt") }
    let raw = url.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    // The lists come from the catalog ({{values KEY}}, {{styles}}, {{palette}})
    return expanded(raw)
}
private func expanded(_ text: String) -> String {
    var out = text
    if out.contains("{{styles}}") { out = out.replacingOccurrences(of: "{{styles}}", with: stylesLine()) }
    if out.contains("{{palette}}") { out = out.replacingOccurrences(of: "{{palette}}", with: PALETTE.map(\.name).joined(separator: ", ")) }
    while let r = out.range(of: "\\{\\{values [\\w.]+\\}\\}", options: .regularExpression) {
        out.replaceSubrange(r, with: Catalog.line(String(out[r].dropFirst(9).dropLast(2))))
    }
    return out
}
/// What each kind of piece can be told about how it looks, from the catalog: the names Claude uses in "style"
func stylesLine() -> String {
    let kinds = [("camera", "the camera (corner: when it’s small)"), ("image", "emoji and image"), ("text", "text"), ("list", "list"), ("captions", "captions"), ("background", "background"), ("zoom", "zoom"), ("filter", "filter"), ("transition", "transition")]
    let skip: Set = ["seen", "place", "size", "enter", "text", "me", "style"]
    return kinds.map { k, about in
        let props = (CAN[k] ?? []).filter { !skip.contains($0) || (k != "image" && k != "text" && $0 == "style") }.map { p -> String in
            if p == "crop" { return "crop ({\"what\":\"what's seen\"} or {\"ratio\":\"1:1|9:16|gap\"}; \"\" whole)" }
            if p == "font" { return "font (" + Catalog.letters.map(\.name).joined(separator: "|") + ")" }
            if ["color", "background", "outline"].contains(p) { return "\(p) (a colour)" }
            if let n = Catalog.names(k, p) { return "\(p) (\(n.joined(separator: "|")))" }
            return p
        }
        return "- \(about): " + props.joined(separator: ", ")
    }.joined(separator: "\n")
}
func picsLine(_ images: [Picture]) -> String {
    images.enumerated().map { i, x in x.video != nil ? "- \(i + 1). \(x.id): «\(x.name)», a VIDEO of \(Int(x.video!.rounded())) s (it’s pasted: paste)\(x.words.map { w in w.isEmpty ? "" : ". It says: " + w.enumerated().map { "\($0.offset):\($0.element.t)" }.joined(separator: " ").upTo(3000) } ?? ". Without its words: only whole")" : "- \(i + 1). \(x.id): «\(x.name)»\(x.about.isEmpty ? "" : ". \(x.about)")\(!x.file.isEmpty && plain(x.file) != plain(x.name) ? " (file: \(x.file))" : "")\(x.text.isEmpty ? "" : ". It reads: \(x.text.upTo(160))")" }.joined(separator: "\n")
}
/// What the assembler (assembler.txt) reads of a take: the words, numbered, and what's theirs. Only data: how to edit is in the prompt
/// The words said holding Space while recording: by the middle of each word
func heldWords(_ edit: Edit, _ told: [Span]) -> Set<Int> {
    Set(edit.heard.indices.filter { i in let m = (edit.heard[i].s + edit.heard[i].e) / 2; return told.contains { m >= $0.s && m <= $0.e } })
}
/// What was said holding Space, one request per stretch (R1, R2…): its words
func requests(_ edit: Edit, _ told: [Span]) -> [[Int]] {
    var runs: [[Int]] = []
    for i in heldWords(edit, told).sorted() { if let l = runs.last?.last, l + 1 == i { runs[runs.count - 1].append(i) } else { runs.append([i]) } }
    return runs
}
/// Claude names requests by their number (and the words of a doubt); Roger reads them as words: the request's words are
/// what asked for it (they're cut, and they're the order the making of shows)
func asWords(_ a: J, _ asks: [[Int]]) -> J {
    var o = a.o ?? Obj()
    func words(_ x: J) -> J? { guard let r = x["request"]?.int, r >= 1, r <= asks.count else { return nil }; return .arr(asks[r - 1].map { .num(Double($0)) }) }
    o["items"] = .arr((a["items"]?.a ?? []).map { it in var x = it.o ?? Obj(); x["order_words"] = words(it) ?? .arr([]); return .obj(x) })
    o["doubts"] = .arr((a["doubts"]?.a ?? []).map { d in guard let w = words(d) else { return d }; var x = d.o ?? Obj(); x["words"] = w; return .obj(x) })
    // What's cut as said to Roger is only what was said holding Space
    o["cuts"] = .arr((a["cuts"]?.a ?? []).filter { $0["why"]?.s != "to_roger" })
    return .obj(o)
}
func assemblerAsk(_ edit: Edit, _ images: [Picture], _ asked: [Note], before: String, shortcuts: [Shortcut] = [], liked: String = "", told: [Span] = []) -> String {
    let w = edit.heard, asks = requests(edit, told)
    var lines: [String] = [], r = 0
    for (i, x) in w.enumerated() {
        if let k = asks.firstIndex(where: { $0.contains(i) }) {
            if asks[k].first == i { r = k + 1; lines.append("⟦R\(r): “\(asks[k].map { w[$0].text }.joined(separator: " "))”⟧") }
            continue
        }
        let gap = i > 0 ? x.s - w[i - 1].e : 0
        lines.append("\(gap > 0.3 ? String(format: "(%.1f) ", gap) : "")\(i):\(x.text)\(x.f == true || x.c < 0.4 ? "?" : "")")
    }
    let said = lines.joined(separator: " ")
    return "Language: \(edit.language). \(w.count) words, from 0 to \(w.count - 1). In brackets, silences longer than 0.3 s; with ?, the words the Mac misheard or wasn’t sure of.\(asks.isEmpty ? " No requests: everything is for the audience." : " \(asks.count) request\(asks.count == 1 ? "" : "s") said holding Space, ⟦R…⟧, where they said them (the numbers of the words skip them).")\(before.isEmpty ? "" : "\n\nThis continues a video already edited, which ended like this (context only: neither edited nor numbered):\n<before>\n\(before)\n</before>")\n\n<transcript>\n\(said)\n</transcript>\n\nTheir images: \(images.isEmpty ? "none" : "\n\(picsLine(images))")\n\n\(shortcutsLine(shortcuts))\(liked)\(asked.isEmpty ? "" : "Requests for this video:\n\(asked.map { "- " + $0.text }.joined(separator: "\n"))\n\n")Answer only with the JSON."
}
/// The editor's answer, checked. told: there were requests before recording; whole: it's the second time it's asked
/// The take as the fixer reads it
func shown(_ edit: Edit, _ plan: Plan, _ said: String, _ here: Int?, _ all: Bool, _ images: [Picture]) -> String {
    let w = edit.heard, order = Set(edit.words.map(\.no)), z = Set(edit.words.filter(\.zoom).map(\.no))
    var moves: [Int: String] = [:]
    for x in edit.words { if let m = x.x { moves[x.no] = m == "return" ? "v" : "c" } }
    var see = Set(w.indices)
    if !all, w.count > 220 {
        see = []
        func open(_ a: Int, _ b: Int) { let lo = max(0, a), hi = min(w.count - 1, b); if lo <= hi { see.formUnion(lo...hi) } }
        open(0, 25); open(w.count - 40, w.count - 1)
        if let here { open(here - 15, here + 15) }
        let want = Set(plain(said).split(separator: " ").map(String.init).filter { $0.count > 3 || $0.has("\\d") }.map(token))
        for (i, x) in w.enumerated() where want.contains(token(x.text)) { open(i - 25, i + 25) }
        if plain(said).has("zoom|close|camera") { for i in z { open(i - 3, i + 3) }; for i in moves.keys { open(i - 3, i + 3) } }
    }
    // How much of the take is gone between a word that stays and the one before
    func mid(_ i: Int) -> Double { i < 0 ? 0 : i >= w.count ? edit.duration : (w[i].s + w[i].e) / 2 }
    func lost(_ i: Int) -> Double {
        if (i > 0 && !order.contains(i - 1)) || (i < w.count && !order.contains(i)) { return 0 }
        let a = mid(i - 1), b = mid(i)
        return b - a - edit.segments.reduce(0) { $0 + max(0, min(b, $1.e) - max(a, $1.s)) }
    }
    var out = "", hole = false
    for (i, x) in w.enumerated() {
        if !see.contains(i) { if !hole { out += "… " }; hole = true; continue }
        hole = false
        let gap = lost(i)
        out += "\(gap > 0.15 ? String(format: "(%.1f) ", gap) : "")\(order.contains(i) ? "" : "~")\(z.contains(i) ? "z" : "")\(moves[i] ?? "")\(i):\(plan.fixes[i] ?? x.text) "
    }
    if see.contains(w.count - 1), lost(w.count) > 0.15 { out += String(format: "(%.1f) %d:END", lost(w.count), w.count) }
    out = out.trimmed
    if zip(plan.order, plan.order.dropFirst()).contains(where: { $1 < $0 }) {
        var r: [(Int, Int)] = []
        for k in plan.order { if let l = r.last, k > l.1, k - l.1 < 30 { r[r.count - 1].1 = k } else { r.append((k, k)) } }
        out += "\n\nIn the video they go in another order: \(r.map { "\($0.0)-\($0.1)" }.joined(separator: ", "))"
    }
    for l in listTimes(edit, plan) { out += "\n\nList \(l.id): \(l.items.enumerated().map { "point \($0 + 1) (id \($1.id)) «\($1.text)»" }.joined(separator: ", "))" }
    if !images.isEmpty { out += "\n\nTheir images:\n\(picsLine(images))" }
    return out + montageLine(edit, plan, here)
}
/// The layout there is, as the editor reads it
private func montageLine(_ edit: Edit, _ plan: Plan, _ here: Int?) -> String {
    let m = plan.layout, lists = listTimes(edit, plan), changes = changeTimes(edit, plan, lists)
    var lines: [String] = []
    if !m.std.isEmpty { lines.append("Their standard look: \(J.obj(m.std).json)") }
    for (id, props) in m.base { lines.append("- in the whole video, \(id): \(props.json)") }
    for c in plan.copies { lines.append("- words \(c.a) to \(c.b) are seen again \(c.at == -1 ? "at the start" : c.at == -2 ? "at the end" : "before word \(c.at)") (repeat)") }
    for x in m.pastes { lines.append("- their video \(x.video) pasted\(x.from.map { " (its words \($0) to \(x.to.map(String.init) ?? "the end"))" } ?? " whole") \(x.place == "start" ? "at the start" : x.place == "end" ? "at the end" : "before word \(x.before ?? 0)")") }
    for k in m.zooms.keys.sorted() { lines.append("- the zoom on word \(k): \(J.obj(m.zooms[k]!).json)") }
    for c in m.changes {
        let when = c.at.map { "from word \($0)" } ?? (c.with == "start" ? "from the start of the video" : c.with == "end" ? "in the last seconds" : c.with.map { "together with \($0)" } ?? "after \(c.after ?? "")")
        lines.append("- \(c.id): \(when)\(c.seconds.map { " for \(J.num($0).text) seconds" } ?? "")\(c.until.map { " until word \($0)" } ?? ""), \(c.piece)\(plan.pics[c.piece].map { " «\($0.name)»" } ?? ""): \(J.obj(c.props).json)\(changes.contains { $0.c.id == c.id } ? "" : " (not seen)")")
    }
    if let here {
        let t = (wordTime(edit, here) ?? 0) + 0.12, S = stateAt(plan, changes, t, lists.filter { t >= $0.s - MOVE && t < $0.e })
        func short(_ o: Obj) -> String { J.obj(Obj(o.filter { $0.1 != .str("") && $0.1 != .null && $0.1 != .bool(false) && $0.1 != .str("none") })).json }
        lines.append("Where the video was, it shows: camera \(short(S.cam))\((S.imgs + S.texts + S.lists).map { "; \($0.id) \(short($0.p))" }.joined())")
    }
    return lines.isEmpty ? "" : "\n\nThe edit there is:\n\(lines.joined(separator: "\n"))"
}
/// A correction, as the assembler reads it in the video's conversation: what the video is now, and what they ask
func correctionAsk(_ said: String, _ edit: Edit, _ plan: Plan, _ here: Int?, _ images: [Picture], _ look: Look, fresh: Bool, tried: (ops: [J], why: String)? = nil, shortcuts: [Shortcut] = [], liked: String = "") -> String {
    (fresh ? "This video was already edited before this conversation. Its words, with their number; before each one there may be: ~ it’s cut, z it has a zoom, c the camera moves in and stays, v back to the normal framing; (n) the seconds taken out there.\n\n" : "") + shortcutsLine(shortcuts) + liked
    + "<now>\n\(shown(edit, plan, said, here, fresh, images))\n</now>\n"
    + (here.map { "\nThe video was at word \($0) when they started talking.\n" } ?? "")
    + "\nThey ask: \(J.quoted(said))"
    + (tried.map { "\n\nI tried it and the app sees this wrong:\n\($0.why)\nAnswer again everything that changes, corrected (what came before hasn’t been applied). The images you looked for are already among theirs: use their id." } ?? "")
}
/// What the assembler answered to a correction, translated to ops (correction()): what the app does
func fixed(_ a: J, _ plan: Plan, standard: Obj) -> Ask {
    var out = Ask(), look = LookPatch()
    for o0 in a["ops"]?.a ?? [] {
        var o = o0
        // The captions' colour or background put on the captions piece: what "text"/"back" do (it has no colour of its
        // own, and it was dropped without a word: yellow captions asked, and only their edge came)
        if ["set", "adjust"].contains(o["op"]?.s ?? ""), o["piece"]?.s == "captions", var props = o["set"]?.o {
            if let c = captionColour(props.s("color"), back: false) { look.text = c }
            if let c = captionColour(props.s("background"), back: true) { look.back = c }
            props["color"] = nil; props["background"] = nil; o["set"] = .obj(props)
            if props.keys.isEmpty { continue }
        }
        switch o["op"]?.s ?? "" {
        case "text": if let c = captionColour(o["color"]?.text ?? "", back: false) { look.text = c }
        case "back": if let c = captionColour(o["color"]?.text ?? "", back: true) { look.back = c }
        case "captions": look.off = !(o["on"]?.flag ?? false)
        case "format": if let to = o["to"]?.s, FORMATS[to] != nil { look.net = to }
        case "always": out.always = (o["text"]?.text ?? "").trimmed
        case "default": out.std = withStandard(out.std ?? standard, o, plan.pics)
        case "normal": out.std = Obj()
        case "search": if let w = cleanWanted(o) { out.seek.append(w) }
        case "save": out.keep = (o["name"]?.text ?? "").trimmed.upTo(40)
        case "shortcuts": out.shortcuts = o["change"]
        case "export": out.export = true
        case "app": let w = o["what"]?.s ?? ""; if isApp(w) { out.app = w }
        default: out.ops.append(o)
        }
    }
    if out.ops.isEmpty, look.isEmpty, out.always.isEmpty, out.std == nil, out.seek.isEmpty, out.keep == nil, out.shortcuts == nil, !out.export, out.app.isEmpty { let no = (a["no"]?.text ?? "").trimmed; var x = Ask.no(no.isEmpty ? "I didn’t understand you" : no); x.reuse = a["reuse"]?.s; return x }
    if !look.isEmpty { out.look = look }
    let first = out.ops.first?["op"]?.s ?? ""
    out.ops = inOrder(out.ops)
    // A piece put, changed or taken away is measured by what piece it is: a filter, a transition, the captions…
    let piece = ["filter": "filter", "transition": "transition", "captions": "captions", "zoom": "zoom"][kindOf(out.ops.first?["piece"]?.s ?? "")]
    out.kind = !out.seek.isEmpty ? "search" : !out.ops.isEmpty ? ["change": "scene", "unmove": "unzoom", "return": "close", "ungap": "gap", "unitem": "item", "unlist": "item", "additem": "item", "until": "item", "list": "list", "set": piece ?? "scene", "adjust": piece ?? "scene", "remove": piece ?? "scene", "repeat": "repeat", "unrepeat": "repeat"][first] ?? first : look.isEmpty ? "always" : look.net != nil ? "format" : "color"
    let doing = (a["doing"]?.text ?? "").trimmed, done = (a["done"]?.text ?? "").trimmed.sub("\\.$", "")
    out.doing = doing.isEmpty ? "Changing it…" : doing; out.done = done.isEmpty ? "Changed" : done
    out.reuse = a["reuse"]?.s
    return out
}
/// What they asked before recording
/// What can be asked of the app, not the video (prompts/assembler.txt, "app"): the same before, while and after recording
let APP = ["undo", "record", "new", "continue", "original", "videos", "shortcuts", "gallery", "usage", "help", "tips_on", "tips_off"]
/// One of those, or which language they speak, or another microphone or camera
func isApp(_ w: String) -> Bool { APP.contains(w) || w.has("^language:([a-z]{2}|auto)$") || w.has("^(mic|camera):.+$") }
struct Noted { var app = ""; var reuse: String? = nil; var unused: [String] = []; var no: String? = nil; var notes: [(text: String, all: Bool)] = []; var forget: [String] = []; var look: LookPatch? = nil; var all = false; var lang = ""; var std: Obj? = nil; var net = false; var seek: [Wanted] = []; var shortcuts: J? = nil; var doing = ""; var done = "" }
func beforeAsk(_ said: String, _ items: [Note], _ images: [Picture], shortcuts: [Shortcut] = []) -> String {
    let list = J.arr(items.map { .obj(Obj([("id", .str($0.id)), ("text", .str($0.text)), ("all", .bool($0.all))])) }).json
    return "BEFORE RECORDING (no video yet).\n\n\(shortcutsLine(shortcuts))Requests there are: \(list)\n\nTheir images: \(images.isEmpty ? "none" : "\n\(picsLine(images))")\n\nThey say: \(J.quoted(said))\n\nWrite doing, done and no in English, even if they speak another language."
}
func planned(_ a: J, _ items: [Note], standard: Obj, pics: [String: Pic], images: [Picture] = []) -> Noted {
    var out = Noted(), look = LookPatch()
    out.notes = (a["notes"]?.a ?? []).compactMap { let t = ($0["text"]?.text ?? "").trimmed; return t.isEmpty ? nil : (t, $0["all"]?.flag ?? false) }
    look.text = captionColour(a["look"]?["text"]?.text ?? "", back: false); look.back = captionColour(a["look"]?["back"]?.text ?? "", back: true)
    if case .bool(let on)? = a["look"]?["captions"] { look.off = !on }
    out.forget = (a["forget"]?.a ?? []).map(\.text).filter { id in items.contains { $0.id == id } }
    out.lang = (a["lang"]?.s ?? "").has("^([a-z]{2}|auto)$") ? a["lang"]!.s! : ""
    // Nothing about the captions' look was asked: what it filled in by habit doesn't count
    let any = !look.isEmpty, habit = any && look == LookPatch(off: false) && !out.notes.isEmpty, net = a["net"]?.s.flatMap { FORMATS[$0] == nil ? nil : $0 }
    if a["from_now_on"]?.s == "normal" { out.std = Obj() }
    else if let p = a["from_now_on"]?["piece"] {
        let o = J.obj(Obj([("op", .str("default")), ("piece", p), ("set", .obj(styled(a["from_now_on"]!)))]))
        out.std = withStandard(standard, o, pics); out.unused = unused(o, Plan())
    }
    out.seek = (a["search"]?.a ?? []).compactMap { cleanWanted($0) }
    if let s = a["shortcuts"]?.o { var seek: [J] = []; out.shortcuts = .obj(savedImages(s, images, &seek)); out.seek += seek.compactMap { cleanWanted($0) } }
    if let r = a["reuse"]?.text.trimmed, !r.isEmpty { out.reuse = r.upTo(30) }
    if let w = a["app"]?.s, isApp(w) { out.app = w }
    if out.notes.isEmpty, out.forget.isEmpty, !any, out.lang.isEmpty, net == nil, out.std == nil, out.seek.isEmpty, out.shortcuts == nil, out.app.isEmpty {
        // Nothing new: already as they want it, if it says so
        let no = (a["no"]?.text ?? "").trimmed, done = (a["done"]?.text ?? "").trimmed
        if no.isEmpty, !done.isEmpty { return Noted(done: done.sub("\\.$", "")) }
        return Noted(no: no.isEmpty ? "I didn’t understand you" : no)
    }
    var wants = habit ? LookPatch() : look
    wants.net = net
    out.look = wants.isEmpty ? nil : wants
    out.net = net != nil && out.notes.isEmpty && !any; out.all = a["look"]?["all"]?.flag ?? false
    let doing = (a["doing"]?.text ?? "").trimmed, done = (a["done"]?.text ?? "").trimmed.sub("\\.$", "")
    out.doing = doing.isEmpty ? "Noting it…" : doing; out.done = ([done.isEmpty ? "Noted" : done] + out.unused).joined(separator: " · ")
    return out
}
