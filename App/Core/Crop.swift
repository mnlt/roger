import Foundation

// The part of an image that's seen. What's said of it, and what that measures.

private let SIDES = ["top", "bottom", "left", "right"]
private let RATIOS: [String: Double] = ["square": 1, "vertical": 4.0 / 5, "very vertical": 9.0 / 16, "horizontal": 16.0 / 9, "very horizontal": 21.0 / 9]
func isBox(_ b: R?) -> Bool { guard let b, b.count == 4, b.allSatisfy(\.isFinite) else { return false }; return b[2] > 0.004 && b[3] > 0.004 && b[0] >= -0.001 && b[1] >= -0.001 && b[0] + b[2] <= 1.001 && b[1] + b[3] <= 1.001 }
private func num(_ j: J?) -> Double? { guard let j else { return nil }; return Double(j.text.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "%", with: "").trimmed) }
/// nil: nothing that makes sense; "": all of it
func cleanCrop(_ v: J) -> J? {
    if v == .str("") || v == .bool(false) || (v.s.map { plain($0).has("^(no|none|whole)$") } ?? false) { return .str("") }
    guard let o = v.o else { return nil }
    var out = Obj()
    if let q = o["what"]?.s { out["what"] = .str(q.trimmed.upTo(100)) }
    if let b = boxOf(o["box"]), isBox(b) { out["box"] = boxJ(b.map { tenth($0, 4) }) }
    if let q = o["remove"] {
        if q.isNull { out["remove"] = .obj(Obj()) }
        else if q.isObject { var t = Obj(); for s in SIDES { if let n = num(q[s]), n >= 0 { t[s] = .num(n.within(0, 90)) } }; out["remove"] = .obj(t) }
    }
    if let b = o["edges"] { out["edges"] = .bool(b.flag || b.s == "true") }
    if let p = o["ratio"] {
        let s = p.text.trimmed, n = plain(s)
        if let m = s.match("^(\\d+(?:[.,]\\d+)?)\\s*[:x/]\\s*(\\d+(?:[.,]\\d+)?)$") {
            let a = num(.str(m[1]!))!, b = num(.str(m[2]!))!
            if b > 0, (0.2...5).contains(a / b) { out["ratio"] = .str("\(J.num(a).text):\(J.num(b).text)") }
        } else if RATIOS[n] != nil || ["gap", "video", "no", "none"].contains(n) || s.isEmpty { out["ratio"] = .str(["no", "none"].contains(n) ? "" : n) }
    }
    if let n = num(o["closer"]), n > 0 { out["closer"] = .num(n.within(0.25, 8)) }
    if let a = o["magnify"] { out["magnify"] = .num((num(a) ?? 0) > 1 ? num(a)!.within(1.2, 8) : 0) }
    if let g = o["move"], g.isObject { out["move"] = .obj(Obj([("x", .num((num(g["x"]) ?? 0).within(-300, 300))), ("y", .num((num(g["y"]) ?? 0).within(-300, 300)))])) }
    return out.isEmpty ? nil : .obj(out)
}
/// Something else to be seen is a new crop, with the shape it had
func mixCrop(_ was: Obj, _ now: Obj) -> J {
    if let q = now["what"], q != was["what"] {
        var o = Obj(); if !was.s("ratio").isEmpty { o["ratio"] = was["ratio"] }
        return .obj(o.with(now))
    }
    return .obj(was.with(now))
}
/// What of a crop belongs to one image, gone: for another one in its place
func cropFor(_ props: Obj) -> Obj {
    guard let r = props["crop"], r != .str("") else { return props }
    var kept = Obj(), out = props
    if let p = r["ratio"], p != .str("") { kept["ratio"] = p }
    if r["edges"]?.flag == true { kept["edges"] = .bool(true) }
    out["crop"] = kept.isEmpty ? .str("") : .obj(kept)
    return out
}
/// The image as it's seen, in its own pixels; room: the shape of the place it has, frame: that of the video
func cropped(_ pic: Pic, _ x: Item, _ room: Double, _ frame: Double) -> Pic {
    let circle = x.shape == "circle"
    guard let c = x.p["crop"]?.o ?? (circle ? Obj() : nil) else { return pic }   // in a circle it's never squeezed
    let W = pic.w, H = pic.h
    func px(_ b: R) -> R { [b[0] * W, b[1] * H, b[2] * W, b[3] * H] }
    let clean = c.on("edges") && isBox(pic.clean) ? px(pic.clean!) : [0, 0, W, H], box = boxOf(c["box"]), own = isBox(box)
    var base = clean
    if own {   // a little air around what was found
        let b = px(box!), air = min(b[2], b[3]) * 0.06, l = max(clean[0], b[0] - air), t = max(clean[1], b[1] - air)
        let r = min(clean[0] + clean[2], b[0] + b[2] + air), d = min(clean[1] + clean[3], b[1] + b[3] + air)
        if r - l > 2, d - t > 2 { base = [l, t, r - l, d - t] }
    }
    func take(_ a: String, _ b: String) -> (Double, Double) { let p = c["remove"]?[a]?.n ?? 0, q = c["remove"]?[b]?.n ?? 0, k = p + q > 92 ? 92 / (p + q) : 1; return (p * k / 100, q * k / 100) }
    let (ql, qr) = take("left", "right"), (qt, qb) = take("top", "bottom")
    base = [base[0] + base[2] * ql, base[1] + base[3] * qt, base[2] * (1 - ql - qr), base[3] * (1 - qt - qb)]
    let limit = own ? clean : base, prop = c.s("ratio")   // what they cut off doesn't come back
    var shape = circle ? 1 : prop == "gap" ? room : prop == "video" ? frame : RATIOS[prop] ?? 0
    if shape == 0, prop.contains(":") { let p = prop.split(separator: ":").compactMap { Double($0) }; if p.count == 2 { shape = p[0] / p[1] } }
    // Around what was named, or what draws the eye
    let eye = own ? base : isBox(pic.focus) ? px(pic.focus!) : base, cx = (eye[0] + eye[2] / 2).within(base[0], base[0] + base[2]), cy = (eye[1] + eye[3] / 2).within(base[1], base[1] + base[3])
    var w = base[2], h = base[3]
    let grow = c["magnify"]?.n ?? 0
    func fit() { let k = min(1, limit[2] / w, limit[3] / h); w *= k; h *= k }
    if grow > 0 { w = limit[2] / grow; h = limit[3] / grow }
    if shape > 0 {
        w = own && grow == 0 ? max(w, h * shape) : min(w, h * shape); h = w / shape
        fit()
    }
    let z = c["closer"]?.n ?? 1
    w /= z; h /= z
    if shape > 0 { fit() } else { w = min(w, limit[2]); h = min(h, limit[3]) }
    let free = shape == 0 && z == 1 && grow == 0 && !c.has("move"), mx = free ? base[0] + base[2] / 2 : cx, my = free ? base[1] + base[3] / 2 : cy
    let gx = c["move"]?["x"]?.n ?? 0, gy = c["move"]?["y"]?.n ?? 0
    // Moved away on purpose, it may show what's beyond what was named, never what they cut off
    let l = (mx - w / 2 + w * gx / 100).within(limit[0], limit[0] + limit[2] - w), t = (my - h / 2 + h * gy / 100).within(limit[1], limit[1] + limit[3] - h)
    if w > W - 0.5, h > H - 0.5 { return pic }
    var o = pic; o.w = w; o.h = h; o.crop = [l / W, t / H, w / W, h / H].map { tenth($0, 5) }
    return o
}
