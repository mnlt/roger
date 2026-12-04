import Foundation
// A shortcut is set up once and put the same each time: what it saved, as it saved it, wherever it's asked for
@main struct Shortcuts {
    static func main() {
        var bad: [String] = []
        let logo = Shortcut(id: "s1", say: "my logo", does: "Logo bottom right", puts: #"[{"kind":"image","what":"i9","zone":"bottom right","size":"small","seconds":4,"style":{"opacity":"medium"}}]"#)
        let word = Shortcut(id: "s2", say: "broccoli", does: "Zoom", puts: #"[{"kind":"zoom","what":"strong x2"}]"#, cut: true)
        // Put twice, at two words: the same pieces both times, only the moment changes
        let a = J.obj(Obj([("items", .arr([
            .obj(Obj([("kind", .str("shortcut")), ("what", .str("s1")), ("from_word", .num(3))])),
            .obj(Obj([("kind", .str("shortcut")), ("what", .str("my logo")), ("from_word", .num(12))])),
            .obj(Obj([("kind", .str("shortcut")), ("what", .str("Broccoli")), ("from_word", .num(7))]))]))]))
        let mine = [Picture(id: "i9", name: "logo", w: 100, h: 100)]
        let out = withShortcuts(a, [logo, word], 20, mine), items = out["items"]?.a ?? []
        if items.count != 3 { bad.append("3 shortcuts put: got \(items.count) items") }
        else {
            for (i, at) in [(0, 3), (1, 12)] {
                var x = items[i].o ?? Obj(); let f = x["from_word"]; x["from_word"] = nil; x["order_words"] = nil; x["asked"] = nil
                if f != .num(Double(at)) { bad.append("logo \(i): from \(String(describing: f)), not \(at)") }
                if J.obj(x) != logo.items[0] { bad.append("logo \(i): not as saved: \(J.obj(x).json)") }
            }
            if items[2]["kind"]?.s != "zoom" || items[2]["what"]?.s != "strong x2" { bad.append("broccoli: \(items[2].json)") }
        }
        if out["cuts"]?.a.first.map({ $0["from"] == .num(7) && $0["to"] == .num(7) }) != true { bad.append("broccoli is cut: \(out["cuts"]?.json ?? "no cuts")") }
        // Its image taken out of their images: said, and never looked for by its id
        let gone = withShortcuts(.obj(Obj([("items", .arr([.obj(Obj([("kind", .str("shortcut")), ("what", .str("s1")), ("from_word", .num(3))]))]))])), [logo], 20, [])
        if !(gone["items"]?.a.isEmpty ?? true) || gone["doubts"]?.a.first?["why"]?.s?.contains("no longer") != true { bad.append("image gone: \(gone.json)") }
        // Made in this same answer, with an image from the internet not looked for yet: put, not taken for gone
        let fresh = withShortcuts(.obj(Obj([("items", .arr([.obj(Obj([("kind", .str("shortcut")), ("what", .str("broccoli")), ("from_word", .num(4))]))])),
            ("shortcuts", .obj(Obj([("add", .arr([.obj(Obj([("say", .str("broccoli")), ("does", .str("Broccoli")), ("puts", .arr([.obj(Obj([("kind", .str("image")), ("what", .str("internet: broccoli")), ("seconds", .num(2))]))]))]))]))])))])), [], 20, [])
        if fresh["items"]?.a.first?["what"]?.s != "internet: broccoli" || fresh["items"]?.a.first?["from_word"] != .num(4) || !(fresh["doubts"]?.a.isEmpty ?? true) { bad.append("made now: \(fresh.json)") }
        // Unknown: said, not dropped
        let none = withShortcuts(.obj(Obj([("items", .arr([.obj(Obj([("kind", .str("shortcut")), ("what", .str("none"))]))]))])), [logo], 20)
        if none["doubts"]?.a.isEmpty != false { bad.append("an unknown shortcut isn't said") }
        // Changing it: the same name, everything anew, in its place
        let changed = reshortcuts([logo, word], .obj(Obj([("add", .arr([.obj(Obj([("say", .str("my logo")), ("does", .str("Logo top left")), ("puts", .arr([.obj(Obj([("kind", .str("image")), ("what", .str("i9")), ("zone", .str("top left")), ("from_word", .num(5))]))]))]))]))])))
        if changed.count != 2 || changed.last?.items.first?["zone"]?.s != "top left" || changed.last?.items.first?["from_word"] != nil { bad.append("changed: \(changed.map(\.puts))") }
        // Saved before 29 Nov, as orders: the same, as items
        let old = try! JSONDecoder().decode(Shortcut.self, from: Data(#"{"id":"s0","say":"topejo","does":"Zoom","ops":"[{\"op\":\"zoom\",\"times\":3}]","cut":false}"#.utf8))
        if old.items.first?["kind"]?.s != "zoom" || old.items.first?["what"]?.s?.contains("x3") != true { bad.append("old zoom: \(old.puts)") }
        print(bad.isEmpty ? "shortcuts: ok" : bad.joined(separator: "\n") + "\nshortcuts: FAILED")
        exit(bad.isEmpty ? 0 : 1)
    }
}
