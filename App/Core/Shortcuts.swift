import AppKit

/// Something they set up once and use again, the same each time: by a name ("my logo") or by a word they say ("broccoli").
/// What it puts is saved with every value decided (where, how big, how long, how it looks), in the assembler's items
/// without a when: the app puts it as it is wherever it's asked for. Claude only says where it's asked for, never redoes it
struct Shortcut: Codable, Equatable, Identifiable {
    var id: String; var say: String; var does: String
    /// The items it puts, as JSON: [{"kind":"image","what":"i123","zone":"bottom right","size":"small","seconds":3}]
    var puts = "[]"
    /// The word doesn't stay in the video
    var cut = false
    /// Only the hook: a task, for Claude each time, because it depends on what's said
    var asks = ""
    static let hook = Shortcut(id: "s-hook", say: "hook", does: "Opens with your best moment, as a teaser", asks: "Make a hook at the start that clearly feels like a teaser, only with what they say, inventing nothing: 1) Find their strongest moment (a result, a number, something surprising, a question, a conflict): a whole idea, 5 to 10 seconds long, that makes sense on its own. 2) Repeat it at the start as a teaser (copies), without taking it from its place. 3) During the teaser: a title at the top with the video’s promise, 3 to 6 words, in their language, taken from what they say (size large, only in the copy), the teaser in black and white (filter from the start, and none from where the video starts) and a zoom on its key word. 4) When the teaser ends, a dip to black (transition black) right where the video starts. 5) From the start of the video, out with greetings, introductions and \"in this video…\" if they add nothing.")
    static let first = [hook]
    init(id: String, say: String, does: String, puts: String = "[]", cut: Bool = false, asks: String = "") { self.id = id; self.say = say; self.does = does; self.puts = puts; self.cut = cut; self.asks = asks }
    var items: [J] { (try? J.parse(puts))?.a ?? [] }
    private enum K: String, CodingKey { case id, say, does, puts, cut, asks, ops }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        id = try c.decode(String.self, forKey: .id); say = try c.decode(String.self, forKey: .say); does = try c.decode(String.self, forKey: .does)
        cut = (try c.decodeIfPresent(Bool.self, forKey: .cut)) ?? false; asks = (try c.decodeIfPresent(String.self, forKey: .asks)) ?? ""
        // Saved before 29 Nov as orders ("ops"): the same, as items
        puts = (try c.decodeIfPresent(String.self, forKey: .puts)) ?? J.arr(((try? J.parse((try c.decodeIfPresent(String.self, forKey: .ops)) ?? "[]"))?.a ?? []).compactMap(asItem)).json
    }
    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: K.self)
        try c.encode(id, forKey: .id); try c.encode(say, forKey: .say); try c.encode(does, forKey: .does); try c.encode(puts, forKey: .puts); try c.encode(cut, forKey: .cut); try c.encode(asks, forKey: .asks)
    }
    /// Their one-word names, for the Mac to hear them right ("topejo~": no dictionary has it, so it's known however it's written)
    @MainActor static func cues(_ all: [Shortcut]) -> String {
        all.filter { !$0.say.trimmed.contains(" ") }.map { s in
            let w = s.say.lowercased(), odd = ["es", "en"].allSatisfy { NSSpellChecker.shared.checkSpelling(of: w, startingAt: 0, language: $0, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location != NSNotFound }
            return w + (odd ? "~" : "")
        }.joined(separator: "|")
    }
}
/// An order saved before 29 Nov, as an item
private func asItem(_ o: J) -> J? {
    let name = o["op"]?.s ?? ""
    if ["zoom", "close"].contains(name) { return .obj(Obj([("kind", .str("zoom")), ("what", .str("normal" + (o["times"]?.n.map { " x\($0)" } ?? "")))])) }
    guard name == "set", let id = o["piece"]?.s, var set = o["set"]?.o else { return nil }
    let kind = ["image": "image", "text": "text", "camera": "camera", "captions": "captions", "background": "background", "filter": "filter"][kindOf(id)]
    guard let kind else { return nil }
    var x = Obj([("kind", .str(kind))])
    if kind == "image" { x["what"] = .str(id) }
    if kind == "text" { x["what"] = set["text"] ?? .str(""); set["text"] = nil }
    set["seen"] = nil
    if !set.isEmpty { x["style"] = .obj(set) }
    if let s = o["seconds"] { x["seconds"] = s }
    return .obj(x)
}
/// Their shortcuts, for the assembler: each with its id, its name and what it puts, as it's saved
func shortcutsLine(_ all: [Shortcut]) -> String {
    all.isEmpty ? "Their shortcuts: none.\n\n" : "Their shortcuts:\(all.map { s in "\n- \(s.id) «\(s.say)»: " + (s.asks.isEmpty ? "puts \(s.puts)\(s.cut ? ", the word is removed" : "")" : "task: \(s.asks)") }.joined())\n\n"
}
/// What may be saved of an item: what it is and how, never when (that's wherever it's asked for), save at the start or end
private func savable(_ it: J) -> J? {
    guard var o = it.o, ["emoji", "image", "text", "zoom", "camera", "filter", "transition", "captions", "background"].contains(o["kind"]?.s ?? "") else { return nil }
    if ["emoji", "image", "text"].contains(o["kind"]?.s ?? ""), (o["what"]?.text ?? "").trimmed.isEmpty { return nil }
    o = Obj(o.filter { ["kind", "what", "seconds", "zone", "size", "effect", "style", "at"].contains($0.0) && !$0.1.isNull })
    if let at = o["at"]?.s, !["start", "end"].contains(at) { o["at"] = nil }
    return .obj(o)
}
/// What the assembler said of their shortcuts, done: new ones, changed ones (the same name: the new one takes its place), gone ones (by id or name)
func reshortcuts(_ all: [Shortcut], _ j: J?) -> [Shortcut] {
    guard let j else { return all }
    let gone = Set((j["remove"]?.a ?? []).map(\.text))
    let made = (j["add"]?.a ?? []).compactMap { o -> Shortcut? in
        let say = (o["say"]?.text ?? "").trimmed.sub("^[\"“«]+|[\"”».,]+$", "").upTo(40), does = (o["does"]?.text ?? "").trimmed.upTo(48)
        let puts = (o["puts"]?.a ?? []).compactMap(savable)
        return plain(say).isEmpty || puts.isEmpty ? nil : Shortcut(id: "", say: say, does: does.isEmpty ? "Does something" : does.capitalFirst, puts: J.arr(puts).json, cut: o["cut"]?.flag ?? false)
    }
    let names = Set(made.map { plain($0.say) })
    var out = all.filter { !gone.contains($0.id) && !gone.contains($0.say) && !names.contains(plain($0.say)) }
    for (i, s) in made.enumerated() { var x = s; x.id = "s\(Int(Date().timeIntervalSince1970 * 1000))\(i)"; out.append(x) }
    return out
}
/// The assembler's answer with each shortcut it put ({"kind":"shortcut","what":id or name,"from_word":n}) as what that
/// shortcut saved: the same items, from that word. Nothing in them is decided again
func withShortcuts(_ a: J, _ all: [Shortcut], _ n: Int, _ images: [Picture] = []) -> J {
    guard var o = a.o, let items = o["items"]?.a, items.contains(where: { $0["kind"]?.s == "shortcut" }) else { return a }
    // One made or changed in this same answer counts as it is now
    let made = (a["shortcuts"]?["add"]?.a ?? []).compactMap { j in reshortcuts([], .obj(Obj([("add", .arr([j]))]))).first }, now = made + all
    var cuts = o["cuts"]?.a ?? [], out: [J] = [], doubts = o["doubts"]?.a ?? []
    for it in items {
        guard it["kind"]?.s == "shortcut" else { out.append(it); continue }
        let w = (it["what"]?.text ?? "").trimmed
        guard let s = now.first(where: { $0.id == w }) ?? now.first(where: { plain($0.say) == plain(w) }) else {
            doubts.append(.obj(Obj([("words", it["order_words"] ?? .arr([])), ("why", .str("I don’t have that shortcut"))]))); continue
        }
        if s.items.isEmpty { continue }   // the hook: a task Claude does itself
        // An image of theirs it saved that's no longer in their images: said, never looked for by its id
        // (one made in this answer has its images looked for just after: not gone, not there yet)
        let gone = !made.contains { $0.say == s.say } && s.items.contains { p in
            let what = (p["what"]?.text ?? "").trimmed
            return ["image", "emoji"].contains(p["kind"]?.s ?? "") && !images.contains { $0.id == what } && !what.unicodeScalars.contains { $0.properties.isEmojiPresentation }
        }
        if gone { doubts.append(.obj(Obj([("words", it["order_words"] ?? .arr([])), ("why", .str("The image of “\(s.say)” is no longer in your images"))]))); continue }
        for (i, p) in s.items.enumerated() {
            guard var x = p.o else { continue }
            if x["at"] == nil { x["from_word"] = it["from_word"] }
            x["order_words"] = i == 0 ? it["order_words"] ?? .arr([]) : .arr([])
            x["asked"] = .str("user")
            out.append(.obj(x))
        }
        if s.cut, let f = isWord(it["from_word"], n) {
            let to = min(n - 1, f + max(0, s.say.split(separator: " ").count - 1))
            cuts.append(.obj(Obj([("from", .num(Double(f))), ("to", .num(Double(to))), ("why", .str("to_roger"))])))
        }
    }
    o["items"] = .arr(out); o["cuts"] = .arr(cuts); o["doubts"] = .arr(doubts)
    return .obj(o)
}
/// Where their titles went in the last video they exported, for Claude: theirs, kept unless a place is clearly better
func likedLine(_ std: Obj) -> String {
    guard let at = std["title"]?["place"]?.s, !at.isEmpty else { return "" }
    return "Their titles: in the last video they exported they went «\(at)». A title with no place said goes there; only if at that moment there’s a clearly better place (and there isn’t one if the face fills the screen), put it elsewhere and say so in why.\n\n"
}
