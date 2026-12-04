import CoreGraphics
import Foundation

// A video's montage as it's seen: what's drawn over the picture, and what the engine has to do.
// The same drawing on screen and in the export.

let MOVE = 0.4, FADE = 0.22
func smooth(_ v: Double) -> Double { let x = v.within(0, 1); return x * x * (3 - 2 * x) }

// MARK: motion — the engine has the same one

/// How a drawing comes in, or goes: from where, how big and how clear
private func motion(_ kind: String, _ dir: String, _ b: R, _ F: Format, _ f: Double) -> Motion {
    if kind.hasPrefix("slide") {
        let said = kind.split(separator: " ").dropFirst().first.map(String.init) ?? "", to = !said.isEmpty ? said : !dir.isEmpty ? dir : "left"
        return Motion(d: 0.5 / f, dx: to == "left" ? -(b[0] + b[2]) : to == "right" ? F.w - b[0] : 0, dy: to == "top" || to == "up" ? -(b[1] + b[3]) : to == "bottom" || to == "down" ? F.h - b[1] : 0)
    }
    return kind == "grow" ? Motion(d: 0.35 / f, k: 0.6, a: 0) : kind == "cut" ? Motion(d: 0.001, a: 0) : Motion(d: 0.3 / f, a: 0)
}
/// A drawing and how it moves
struct Sprite {
    var id: String; var z: Double; var box: R; var o: Double; var anim: [Motion]; var what: String; var draw: (CGContext) -> Void
    /// Where it is at a moment; nil: not there
    func pose(_ t: Double) -> (dx: Double, dy: Double, k: Double, a: Double)? {
        var p = (dx: 0.0, dy: 0.0, k: 1.0, a: o)
        for m in anim {
            let v = m.at(t)
            if v <= 0 { return nil }
            p.dx += (1 - v) * m.dx; p.dy += (1 - v) * m.dy; p.k *= m.k + (1 - m.k) * v; p.a *= m.a + (1 - m.a) * v
        }
        return p
    }
    var file: String {
        var h: UInt32 = 5381
        for c in "\(id)\(box)\(what)".utf8 { h = h &* 33 &+ UInt32(c) }
        return "\(id)-\(String(h, radix: 36)).png"
    }
    var spec: SpriteSpec { SpriteSpec(png: file, box: box, z: z, o: o, anim: anim) }
    var image: CGImage? { canvas(max(1, box[2]), max(1, box[3]), draw) }
}

// MARK: lists

struct ListPoint { var id: String; var text: String; var t: Double; var e: Double }
struct ListTime { var id: Int; var s: Double; var e: Double; var items: [ListPoint]; var stays = false; var piece: String { "list:\(id)" } }
/// When each point shows, in the result. What was cut is not in it; the numbers follow what's left
/// How long a list stays once its last point is said, if nobody asked it to stay: long enough to read it, then gone.
/// A list kept on screen while the person goes on to something else isn't how videos are made now; who wants it kept asks
let LIST_AFTER = 1.5
/// When each list and each of its points is on screen. A point comes in with the word that names it ("macaroni"),
/// not where the stretch Claude gave it starts; a stretch said twice (a hook's copy) brings the list in where it's
/// told as a list, not in the copy. until: nil, gone LIST_AFTER after its last point; -1, it stays; n, gone at word n
func listTimes(_ edit: Edit, _ plan: Plan?) -> [ListTime] {
    var out: [ListTime] = []
    func token(_ s: String) -> String { plain(s).replacingOccurrences(of: "[^\\p{L}\\p{N}]", with: "", options: .regularExpression) }
    for (id, list) in (plan?.lists ?? []).enumerated() {
        // Each point: every time its naming word is heard in the video (more than once if a stretch is repeated)
        var cands: [(k: Int, x: Point, at: [(t: Double, e: Double)])] = []
        for (k, x) in list.items.enumerated() where x.off != true {
            let mine = edit.words.filter { $0.no >= x.from && $0.no <= x.to }
            if mine.isEmpty { continue }
            let names = Set(x.text.split(separator: " ").map { token(String($0)) }.filter { $0.count > 2 })
            let anchor = mine.map(\.no).sorted().first { n in names.contains(token(edit.words.first { $0.no == n }?.text ?? "")) } ?? mine.map(\.no).min()!
            // Each time its naming word is heard: from it, the point is on screen; the list goes after the last is named
            let at: [(t: Double, e: Double)] = mine.filter { $0.no == anchor }.map { ($0.s, $0.e) }
            cands.append((k, x, at))
        }
        if cands.isEmpty { continue }
        // Where the list is told: each point's time nearest to the points heard only once
        let fixed = cands.filter { $0.at.count == 1 }.map { $0.at[0].t }.sorted()
        let centre = fixed.isEmpty ? (cands.flatMap { $0.at.map(\.t) }.max() ?? 0) : fixed[fixed.count / 2]
        var items: [ListPoint] = cands.map { c in
            let best = c.at.min { abs($0.t - centre) < abs($1.t - centre) }!
            return ListPoint(id: "\(id).\(c.k)", text: c.x.text, t: best.t, e: best.e)
        }
        items.sort { $0.t < $1.t }
        let last = items.last!
        var e: Double
        switch list.until {
        case nil: e = min(edit.out, last.e + LIST_AFTER)
        case let u? where u < 0: e = edit.out
        case let u?: e = (edit.words.first(where: { $0.no == u && $0.s >= last.t }) ?? edit.words.first(where: { $0.no > u && $0.s >= last.e - 0.05 })).map { max($0.s - MOVE, last.t + 0.6) } ?? edit.out   // gone as they start with it
        }
        if e < last.t + 0.5 { e = min(edit.out, last.e + 0.4) }
        out.append(ListTime(id: id, s: items[0].t, e: e, items: items))
    }
    out.sort { $0.s < $1.s }
    // One goes as the next comes, unless they said until when: then both are seen, side by side
    for i in out.indices.dropLast() where plan?.lists[out[i].id].until == nil { out[i].e = min(out[i].e, out[i + 1].s - 2 * MOVE) }
    return out.filter { $0.e > $0.s + 0.3 }.map { var l = $0; l.stays = l.e >= edit.out - 0.05; return l }
}

// MARK: from pieces to what's seen

/// Where the face is in the frame from one moment to another: [x, y, w, h], from the brow to the chin
func faceOf(_ edit: Edit?, _ F: Format, _ a: Double, _ b: Double) -> R {
    let all = edit?.where?[F.key] ?? [], near = all.filter { $0[0] >= a - 0.3 && $0[0] <= max(b, a + 0.5) }, list = near.isEmpty ? all : near
    if list.isEmpty { return [F.w * 0.33, F.h * 0.24, F.w * 0.34, F.wide ? F.h * 0.42 : F.h * 0.3] }
    return (1...4).map { i in let v = list.map { $0[i] }.sorted(); return v[min(v.count - 1, v.count / 2)] }
}
/// The colours of a piece: its own, or those of the captions. solid: the plain colour there's behind it
private func styleOf(_ look: Look, _ x: Item, _ panel: Bool, _ solid: String) -> Style {
    let own = colourOf(x.p.s("color"), text: true), under = colourOf(x.p.s("background"))
    var s = Style(text: own.isEmpty ? look.text : own, back: panel ? !under.isEmpty ? under : x.kind == "text" && isTitle(x) ? "#ffffff" : look.back == "none" ? "#121214" : look.back : "none", shade: false)
    // What was said is as said (pink on blue is theirs to choose); only a colour nobody said for this piece is filled in, so it reads
    if panel, !reads(s.text, s.back) { if !own.isEmpty, under.isEmpty { s.back = readsOn(s.text, back: true) } else if own.isEmpty { s.text = readsOn(s.back) } }
    if !panel, !solid.isEmpty, own.isEmpty, !reads(s.text, solid) { s.text = readsOn(solid) }
    if !panel, solid.isEmpty, own.isEmpty, light(s.text) < 0.3 { s.text = "#ffffff" }
    let shadow = x.p["shadow"], edge = x.p.s("outline")
    s.shade = shadow == .bool(true) || (shadow != .bool(false) && !panel && solid.isEmpty && light(s.text) > 0.2)
    s.edge = edge.isEmpty || edge == "none" ? "" : colourOf(edge)
    return s
}

struct Scene {
    var F: Format; var look: Look; var lists: [ListTime]; var shots: [CapShot]; var keys: [Frame]; var notes: [String]
    var closes: [CloseUp]; var stays: [Stay]; var capTop: Double; var sprites: [Sprite]
    var grades: [Grade] = []; var fades: [Fade] = []
    var over: [Sprite] { sprites.filter { $0.z >= 0 } }
    var under: [Sprite] { sprites.filter { $0.z < 0 } }

    /// All of it, for one edit and one look
    init(_ edit: Edit, _ plan0: Plan?, _ look: Look) {
        let F = formatOf(look), plan = plan0 ?? Plan(), up = listTimes(edit, plan), changes = changeTimes(edit, plan, up)
        self.F = F; self.look = look
        lists = up.filter { !stateAt(plan, changes, $0.s, [$0]).lists.isEmpty }
        (closes, stays) = closeUps(edit, plan)
        // Closer, all the time they ask
        func near(_ t: Double) -> Double { ["close": 1.35, "very close": 1.7][stateAt(plan, changes, t, []).cam.s("closeness")] ?? 1 }
        var deep = near(0)
        if deep > 1 { stays.append(Stay(t: -1, z: deep, from: deep)) }
        for t in Set(changes.filter { $0.c.piece == "camera" }.flatMap { [$0.t, $0.e] }).filter(\.isFinite).sorted() {
            let z = near(t)
            if z == deep { continue }
            stays.append(Stay(t: t, z: z, from: stayedAt(stays, t))); deep = z; stays.sort { $0.t < $1.t }
        }
        (keys, notes) = Scene.frames(edit, plan, F, changes, lists, closes, look)
        // With nothing to caption (no words, or captions off) the bottom isn't kept for them: the picture reaches it
        capTop = look.off || edit.words.isEmpty ? F.h : strip(F, stateAt(plan, changes, 0, []).caps).capTop
        sprites = Scene.drawings(F, keys, lists, changes, plan, look)
        // As they move, the captions start anew: none is left where the frame goes
        let breaks = Set(keys.filter { !$0.zoom }.compactMap { k in edit.words.first { $0.s >= k.t }?.no })
        let caps0 = stateAt(plan, changes, 0, []).caps
        shots = captionShots(edit.words, breaks, captionFace(caps0.s("font")))
        // The look of the take, from moment to moment
        let FORCE = ["low": 0.5, "medium": 1, "high": 1.5]
        for t in ([0] + changes.filter { $0.c.piece == "filter" }.flatMap { [$0.t, $0.e] }).filter(\.isFinite).sorted() where grades.last.map({ t > $0.t + 0.01 }) ?? true {
            let f = pieceAt(plan, changes, "filter", t), look = GradeLook(rawValue: f.s("style")).map { $0 == .plain ? "" : $0.rawValue } ?? "", g = Grade(t: tenth(t, 3), look: look, k: FORCE[f.s("strength")] ?? 1)
            if grades.last.map({ $0.look != g.look || $0.k != g.k }) ?? true { grades.append(g) }
        }
        if grades.allSatisfy({ $0.look.isEmpty }) { grades = [] }
        // Fades: from black at the start, to black at the end, or one part into the next
        for c in changes where c.c.piece == "transition" {
            let x = transitionOf(plan, c.c), look = FadeLook(rawValue: x.s("style")) ?? .crossfade, mid = c.c.with != "start" && c.c.with != "end" && c.t > 0.2 && c.t < edit.out - 0.3
            let side: FadeSide = mid ? .mid : c.c.with == "end" || c.t >= edit.out - 0.3 ? .out : .in
            // At the start and the end, from and to a colour; between parts, as asked
            let d = x["duration"]?.n ?? (side != .mid ? 0.8 : look.takes)
            fades.append(Fade(t: tenth(side == .in ? 0 : side == .out ? edit.out : c.t, 3), d: d, look: (side == .mid ? look : look == .white ? .white : .black).rawValue, side: side.rawValue))
        }
        for i in shots.indices {
            let a = shots[i].group.words[0].s, b = shots.last { $0.group === shots[i].group }!.e
            let n = keys.lastIndex { $0.t <= a + 0.15 }, k = n.map { keys[$0] }, caps = stateAt(plan, changes, a + 0.15, []).caps, G = strip(F, caps), lines = Double(shots[i].group.lines.count)
            // On a screen of one colour all the time it's up
            let ends = n.map { $0 + 1 < keys.count ? keys[$0 + 1].t : .infinity } ?? .infinity
            if let k, k.gone, k.pics.isEmpty, k.back.hasPrefix("#"), b <= ends + 0.15 { shots[i].solid = k.back }
            // Like any piece: where they asked (one of five heights) and at their size; nothing else moves them
            shots[i].k = capK(F, caps); shots[i].off = !caps.on("seen"); shots[i].edge = ["", "none"].contains(caps.s("outline")) ? "" : colourOf(caps.s("outline")); shots[i].cx = F.w / 2; shots[i].most = 0
            let high = (lines * CAP.line + 2 * CAP.padY) * shots[i].k
            if G.mid { shots[i].foot = (G.at + high / 2 + 0.5).rounded(.down) }
            else if G.up { shots[i].foot = (F.top + high + 0.5).rounded(.down) }
            else { shots[i].foot = F.h - F.bottom }
        }
        shots.removeAll(where: \.off)
    }
    /// Their height, or the nearest place to it with no title or list in it
    /// The moments it changes, measured
    private static func frames(_ edit: Edit, _ plan: Plan, _ F: Format, _ changes: [Timed], _ lists: [ListTime], _ closes: [CloseUp], _ look: Look) -> ([Frame], [String]) {
        let framed = closes.filter { !$0.how.s("place").isEmpty || !$0.how.s("size").isEmpty }
        var marks = Set<Double>(), out: [Frame] = [], notes: [String] = [], memory = Memory()
        for c in changes { marks.insert(c.t); if c.e < .infinity { marks.insert(c.e) } }
        for l in lists { marks.insert(max(0, l.s - MOVE)); if !l.stays { marks.insert(l.e) } }
        for c in framed { marks.insert(c.n.a); marks.insert(c.n.b) }
        if !plan.layout.base.isEmpty || !plan.layout.std.isEmpty { marks.insert(0) }
        let all = marks.sorted()
        for t in all {
            var S = stateAt(plan, changes, t, lists.filter { t >= max(0, $0.s - MOVE) - 0.001 && ($0.stays || t < $0.e - 0.001) })
            // A list's points each on their own background, as the captions (unless asked in one box, or bare)
            for x in S.lists where x.p["panel"] == .null || x.p["panel"] == nil { x.p["panel"] = .bool(false); x.p["chips"] = .bool(look.back != "none") }
            if let z = framed.first(where: { t >= $0.n.a - 0.001 && t < $0.n.b - 0.001 }), modeOf(S.cam) == "whole", S.imgs.isEmpty, S.texts.isEmpty, S.lists.isEmpty {
                S.cam.merge(z.how); S.cam["seen"] = .bool(true); S.zoomed = true
                if z.how.s("place").isEmpty { S.cam["place"] = .str("center") }
                if z.how.s("size").isEmpty { S.cam["size"] = .str("huge") }
            }
            S.noCaps = !S.caps.on("seen") || look.off
            S.face = faceOf(edit, F, t, min(all.first { $0 > t + 0.05 } ?? .infinity, edit.out))
            var key = measured(F, S, plan.pics, &memory)
            key.t = t; key.zoom = S.zoomed
            for n in key.notes where !notes.contains(n) { notes.append(n) }
            // The first one always counts: the captions start anew there
            if (out.isEmpty && !changes.isEmpty) || !key.same(out.last ?? Frame(F)) { out.append(key) }
        }
        return (out, notes)
    }
    /// What's drawn: each thing with its place, its moments and how it moves
    private static func drawings(_ F: Format, _ keys: [Frame], _ lists: [ListTime], _ changes: [Timed], _ plan: Plan, _ look: Look) -> [Sprite] {
        struct Run { var id: String; var art: Art; var s: Double; var e: Double; var after: Bool; var before = false }
        var runs: [Run] = [], out: [Sprite] = []
        for (i, k) in keys.enumerated() {
            let e = i + 1 < keys.count ? keys[i + 1].t : .infinity
            for id in k.order {
                let art = k.arts[id]!, n = runs.firstIndex { $0.id == id && $0.e == k.t }
                if let n {
                    let a = runs[n].art
                    if a.box == art.box, a.size == art.size, a.z == art.z, a.sig == art.sig { runs[n].e = e; continue }
                    runs[n].before = true
                }
                runs.append(Run(id: id, art: art, s: k.t, e: e, after: n != nil))
            }
        }
        for r in runs {
            let art = r.art, kind = kindOf(r.id), l = lists.first { $0.piece == r.id }, S = stateAt(plan, changes, r.s, l.map { [$0] } ?? [])
            guard let x = (kind == "list" ? S.lists : S.texts).first(where: { $0.id == r.id }) else { continue }
            let f = SPEED[x.p.s("speed")] ?? 1, style = styleOf(look, x, art.panel || art.chips, art.solid), box = art.box, p = x.place, dir = p.r ? "right" : p.l ? "left" : p.d ? "bottom" : kind == "list" ? "top" : "left"
            func how(_ k: String) -> Motion { motion(x.p.s(k).isEmpty ? "appear" : x.p.s(k), dir, box, F, f) }
            let come = r.after ? motion("appear", "", box, F, 1) : how("enter"), go = r.before ? motion("appear", "", box, F, 1) : how("exit")
            // Once there's room for it: they're still moving away
            let room = r.after ? 0 : 0.28, first = l != nil && !r.after ? max(r.s + room, l!.items[0].t - 0.15) : r.s + (r.s > 0 ? room : 0)
            let group = (r.s > 0 ? [come.coming(first)] : []) + (r.e < .infinity ? [go.going(r.e)] : [])
            let what = "\(style)\(x.p.s("text"))\(l?.items.map(\.text) ?? [])\(art.size)\(art.marks)\(art.ink)\(art.rows)\(art.type.map { "\($0)" } ?? "")"
            func put(_ n: String, _ anim: [Motion], _ draw: @escaping (CGContext) -> Void) {
                out.append(Sprite(id: "\(r.id.replacingOccurrences(of: ":", with: ""))\(n)-\(out.count)", z: art.z, box: box, o: SEEN[x.p.s("opacity")] ?? 1, anim: anim, what: what, draw: draw))
            }
            let ox = art.ink[0] - box[0], oy = art.ink[1] - box[1]
            if art.panel { put("p", group) { drawPanel($0, box[2], box[3], style, 36) } }
            if kind == "text" { put("", group) { drawText($0, art, style, ox, oy) } }
            else if let l {
                for (i, it) in l.items.enumerated() {
                    var own = Motion(t: it.t - 1.0 / 30, d: FADE / f, dy: 14, a: 0)
                    if art.one, i + 1 < l.items.count { own.e = l.items[i + 1].t - 0.2; own.od = 0.18 }
                    put("-\(i)", group + [own]) { drawItem($0, art, i, style, ox, oy) }
                }
            }
        }
        return out.enumerated().sorted { ($0.element.z, $0.offset) < ($1.element.z, $1.offset) }.map(\.element)
    }
    /// The images and texts that were asked for and are never on screen
    static func unseen(_ s: Scene, _ plan: Plan?) -> [String] {
        let seen = Set(s.keys.flatMap { $0.pics.map(\.id) + $0.order + ($0.back.hasPrefix("img:") || $0.back.hasPrefix("pic:") ? [String($0.back.dropFirst(4))] : []) })
        var out: [String] = []
        for c in plan?.layout.changes ?? [] where ["image", "text"].contains(kindOf(c.piece)) && c.props["seen"] != .bool(false) && !seen.contains(c.piece) {
            let name = "“\(plan?.pics[c.piece]?.name ?? c.props.s("text").upTo(24))” couldn’t be shown"
            if !out.contains(name) { out.append(name) }
        }
        return out
    }
    /// What the engine has to know: the pieces it moves, the room each thing takes, and how close the camera is
    var spec: FrameSpec {
        FrameSpec(w: Int(F.w), h: Int(F.h), capTop: capTop, rooms: [], closes: closes.map(\.n), stays: stays, under: under.map(\.spec),
                  grades: grades.isEmpty ? nil : grades, fades: fades.isEmpty ? nil : fades,
                  stage: keys.map { StageKey(t: tenth($0.t, 3), box: $0.box, cam: $0.cam, r: $0.r, a: $0.a, head: $0.head, foot: $0.foot, back: $0.back, pics: $0.pics, sh: $0.sh, ring: $0.ring, o: $0.o, w: $0.w, near: $0.near) })
    }
    /// The same key, the same picture
    func key(_ t: Double) -> String {
        let n = look.off ? -1 : shots.firstIndex { $0.s <= t && t < $0.e } ?? -1
        return "\(n)|" + over.map { s in s.pose(t).map { String(format: "%.1f,%.1f,%.3f,%.3f", $0.dx, $0.dy, $0.k, $0.a) } ?? "" }.joined(separator: ";")
    }
    func draw(_ c: CGContext, _ t: Double) {
        for s in over {
            guard let p = s.pose(t) else { continue }
            let b = s.box
            c.saveGState()
            c.translateBy(x: b[0] + p.dx + b[2] / 2, y: b[1] + p.dy + b[3] / 2); c.scaleBy(x: p.k, y: p.k); c.translateBy(x: -b[2] / 2, y: -b[3] / 2)
            if p.a < 0.999 { c.setAlpha(p.a); c.beginTransparencyLayer(auxiliaryInfo: nil); s.draw(c); c.endTransparencyLayer() } else { s.draw(c) }
            c.restoreGState()
        }
        if !look.off, let q = shots.first(where: { $0.s <= t && t < $0.e }) { drawCaption(c, q, look, q.cx, q.foot) }
    }
}

typealias StageKey = Key
extension Motion {
    func coming(_ at: Double) -> Motion { var m = self; m.t = at; return m }
    func going(_ at: Double) -> Motion { var m = self; m.t = -1000; m.e = at; m.od = d; return m }
    /// 0 out, 1 in: from t on, for d seconds; and from e on back, for od
    func at(_ now: Double) -> Double { min(smooth((now - t) / d), e.map { 1 - smooth((now - $0) / (od ?? d)) } ?? 1) }
}

extension FadeLook {
    /// How long it takes between two parts, unless they say
    var takes: Double { switch self { case .crossfade: return 0.5; case .black: return 0.7; case .white: return 0.4; case .blur: return 0.6 } }
}
