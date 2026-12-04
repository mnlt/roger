import Foundation

// What nobody placed, and Claude's answer about where it goes. The pictures and the asking are the app's (Studio+Place).

/// A piece with no place: an image or a text from a change, or a list. t, e: when it's on screen in the result
struct Unplaced { var id: String; var change: String?; var t: Double; var e: Double; var what: String }
/// The pieces nobody placed, in the order they come (at most ten), and the montage without them: what Claude is shown
func unplaced(_ edit: Edit, _ plan: Plan, _ F: Format) -> (pieces: [Unplaced], without: Plan) {
    let fitted = plan, lists = listTimes(edit, fitted), changes = changeTimes(edit, fitted, lists)
    var out: [Unplaced] = []
    for c in changes where ["image", "text"].contains(kindOf(c.c.piece)) && c.c.props.on("seen") && !out.contains(where: { $0.change == c.c.id }) {
        let now = pieceAt(fitted, changes, c.c.piece, c.t + 0.01)
        if !now.s("place").isEmpty { continue }
        let what = kindOf(c.c.piece) == "text" ? "text «\(now.s("text").upTo(80))»" : "image «\(plan.pics[c.c.piece]?.name ?? c.c.piece)»"
        out.append(Unplaced(id: c.c.piece, change: c.c.id, t: c.t, e: min(c.e, edit.out), what: what))
    }
    for x in lists where fitted.layout.of(x.piece).s("place").isEmpty {
        out.append(Unplaced(id: x.piece, change: nil, t: x.s, e: x.e, what: "list of \(x.items.count) points: " + x.items.map(\.text).joined(separator: " · ").upTo(120)))
    }
    out = Array(out.sorted { $0.t < $1.t }.prefix(10))
    var without = fitted
    for i in without.layout.changes.indices where out.contains(where: { $0.change == without.layout.changes[i].id }) { without.layout.changes[i].props["seen"] = .bool(false) }
    for x in out where x.change == nil { without.layout.base[x.id] = .obj(without.layout.of(x.id).with(Obj([("seen", .bool(false))]))) }
    return (out, without)
}
/// The moment to look at for each: a little after it comes
func lookAt(_ x: Unplaced) -> Double { min(x.t + 0.25, max(x.t, x.e - 0.05)) }
/// The question: one line per piece, with the number of its picture (shown: the pieces that have one)
func placingAsk(_ shown: [(n: Int, x: Unplaced)], liked: String = "") -> String {
    liked + "Place what nobody placed (I send you one image per piece, in this order):\n" + shown.enumerated().map { i, s in
        "\(s.n + 1). \(s.x.what), from second \(String(format: "%.1f", s.x.t)) to \(String(format: "%.1f", s.x.e)) of the edited video (image \(i + 1))"
    }.joined(separator: "\n")
}
/// Its answer, on the montage: each piece with the zone and size it said; anything it didn't say, as it was (the app places it)
func placed(_ plan0: Plan, _ pieces: [Unplaced], _ a: J) -> Plan {
    var plan = plan0
    let ZONES = Set(["top left", "top", "top right", "center left", "center", "center right", "bottom left", "bottom", "bottom right", "full", "top half", "bottom half", "face"])
    let SIZE = ["small": "small", "medium": "normal", "large": "large", "full": "full"]
    for p in a["placements"]?.a ?? [] {
        guard let n = p["n"]?.int, pieces.indices.contains(n - 1), let z = p["zone"]?.s.map(plainZone), ZONES.contains(z) else { continue }
        let x = pieces[n - 1]
        var set = Obj([("place", .str(["center left": "left", "center right": "right"][z] ?? z))])
        if let s = p["size"]?.s, let k = SIZE[s] ?? SIZE[plain(s)] { set["size"] = .str(k) }
        if let id = x.change, let i = plan.layout.changes.firstIndex(where: { $0.id == id }) { plan.layout.changes[i].props.merge(set) }
        else { plan.layout.base[x.id] = .obj(plan.layout.of(x.id).with(set)) }
    }
    return plan
}
private func plainZone(_ z: String) -> String { plain(z).replacingOccurrences(of: "_", with: " ") }
