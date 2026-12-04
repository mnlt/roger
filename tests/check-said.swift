import Foundation
// What somebody said is drawn as said; only what nobody said is filled in.
// Colours: both said stay, even if they hardly read (pink on blue); one said, the other filled so it reads.
// Places: a piece placed by the person or by Claude goes where they said, over the captions too; one nobody placed keeps clear of them.
@main struct Said {
    static func main() {
        var bad: [String] = []
        let pink = "#ff8ac0", blue = "#0a66c2", white = "#ffffff", yellow = "#ffd640"
        // The captions' colours
        let both = readable(Look().with(LookPatch(text: pink, back: blue)), LookPatch(text: pink, back: blue))
        if both.text != pink || both.back != blue { bad.append("pink on blue, both said: got \(both.text) on \(both.back)") }
        let onWhite = readable(Look().with(LookPatch(back: white)), LookPatch(back: white))
        if onWhite.text == white { bad.append("a white background said, the text nobody said stays white") }
        var before = Look(); before.back = yellow   // chosen in an earlier video
        let now = readable(before.with(LookPatch(text: white)), LookPatch(text: white))
        if now.text != white || now.back != yellow { bad.append("white on the yellow they chose before: got \(now.text) on \(now.back)") }
        // Places: a text at the bottom, with the captions at the bottom
        let F = FORMATS["tiktok"]!, caps = pieceAt(Plan(), [], "captions", 0), capTop = strip(F, caps).capTop
        func placed(_ placeName: String) -> R? {
            var p = pieceAt(Plan(), [], "text:1", 0); p["seen"] = .bool(true); p["text"] = .str("Hello"); p["place"] = .str(placeName)
            let S = Moment(cam: pieceAt(Plan(), [], "camera", 0), imgs: [], texts: [Item("text:1", "text", p)], lists: [], caps: caps, back: Obj(), camT: nil)
            var memory: Memory = [:]
            return measured(F, S, [:], &memory).arts["text:1"]?.box
        }
        if ProcessInfo.processInfo.environment["SHOW"] != nil { print("bottom:", placed("bottom") ?? [], "captions at", capTop) }
        if let r = placed("bottom") { if r[1] + r[3] < capTop + 100 { bad.append("said «bottom»: moved clear of the captions (ends at \(r[1] + r[3]), captions at \(capTop))") } }
        else { bad.append("said «bottom»: not drawn") }
        var free = pieceAt(Plan(), [], "text:1", 0); free["seen"] = .bool(true); free["text"] = .str("Hello")
        let S = Moment(cam: pieceAt(Plan(), [], "camera", 0), imgs: [], texts: [Item("text:1", "text", free)], lists: [], caps: caps, back: Obj(), camT: nil)
        var memory: Memory = [:]
        if let r = measured(F, S, [:], &memory).arts["text:1"]?.box, r[1] + r[3] > capTop { bad.append("nobody placed it: over the captions") }
        print(bad.isEmpty ? "said: ok" : bad.joined(separator: "\n") + "\nsaid: FAILED")
        exit(bad.isEmpty ? 0 : 1)
    }
}
