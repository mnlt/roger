import AppKit
import CoreText

// How titles, paragraphs and captions are set: the letter, its weight, how the lines break and how it's drawn.
// The same on screen and in the export.

// MARK: fonts

/// A letter at a size: family as the Mac knows it ("" the Mac's own, "rounded", "serif", "mono")
struct Face: Equatable { var family = ""; var weight = 400; var italic = false; var air = 0.0 }
struct TypeSet: Equatable { var face: Face; var line: Double; var align: String }

private final class Box { let f: CTFont; init(_ f: CTFont) { self.f = f } }
private let fonts = NSCache<NSString, Box>(), widths = NSCache<NSString, NSNumber>()
private func nsWeight(_ w: Int) -> NSFont.Weight { w <= 300 ? .light : w <= 400 ? .regular : w <= 500 ? .medium : w <= 600 ? .semibold : w <= 700 ? .bold : w <= 800 ? .heavy : .black }
func font(_ f: Face, _ size: Double) -> CTFont {
    let key = "\(f.family)|\(f.weight)|\(f.italic)|\(size)" as NSString
    if let b = fonts.object(forKey: key) { return b.f }
    var out: NSFont
    let system = NSFont.systemFont(ofSize: size, weight: nsWeight(f.weight))
    // Exactly that weight, as a page asks for it: the Mac's named ones fall a little off
    func exact(_ n: NSFont) -> NSFont { NSFont(descriptor: n.fontDescriptor.addingAttributes([.variation: [0x77676874: f.weight]]), size: size) ?? n }
    func design(_ d: NSFontDescriptor.SystemDesign) -> NSFont { exact(system.fontDescriptor.withDesign(d).flatMap { NSFont(descriptor: $0, size: size) } ?? system) }
    switch f.family {
    case "": out = [400, 700].contains(f.weight) ? system : exact(system)
    case "rounded": out = design(.rounded)
    case "serif": out = design(.serif)
    case "mono": out = design(.monospaced)
    default:
        // The weight closest to the one asked for, as a page picks it: lighter first up to 500, bolder first from there
        let steps = [1: 100, 2: 200, 3: 300, 4: 350, 5: 400, 6: 500, 7: 600, 8: 600, 9: 700, 10: 800, 11: 900, 12: 900, 13: 950, 14: 950]
        let all = (NSFontManager.shared.availableMembers(ofFontFamily: f.family) ?? []).compactMap { m -> (String, Int, Bool, Bool)? in
            guard let name = m[0] as? String, let w = m[2] as? Int, let t = m[3] as? UInt else { return nil }
            return (name, steps[w] ?? 400, t & NSFontTraitMask.italicFontMask.rawValue != 0, t & NSFontTraitMask.condensedFontMask.rawValue != 0)
        }
        let upright = all.filter { $0.2 == f.italic }, wide = upright.filter { !$0.3 }, list = !wide.isEmpty ? wide : !upright.isEmpty ? upright : all
        func far(_ w: Int) -> Int { w == f.weight ? 0 : (f.weight >= 600) == (w > f.weight) ? abs(w - f.weight) : 1000 + abs(w - f.weight) }
        out = list.min { far($0.1) < far($1.1) }.flatMap { NSFont(name: $0.0, size: size) } ?? system
    }
    if f.italic, !out.fontDescriptor.symbolicTraits.contains(.italic) {
        let d = out.fontDescriptor.withSymbolicTraits(out.fontDescriptor.symbolicTraits.union(.italic)), it = NSFont(descriptor: d, size: size)
        if let it, it.fontDescriptor.symbolicTraits.contains(.italic) { out = it }
        else { out = NSFont(descriptor: out.fontDescriptor, textTransform: AffineTransform(m11: size, m12: 0, m21: size * tan(14 * .pi / 180), m22: size, tX: 0, tY: 0)) ?? out }
    }
    fonts.setObject(Box(out as CTFont), forKey: key)
    return out as CTFont
}
func lineOf(_ t: String, _ f: Face, _ size: Double, _ color: CGColor? = nil) -> CTLine {
    var a: [NSAttributedString.Key: Any] = [.init(kCTFontAttributeName as String): font(f, size)]
    if f.air != 0 { a[.init(kCTKernAttributeName as String)] = tenth(f.air * size, 2); a[.init(kCTLigatureAttributeName as String)] = 0 }
    if let color { a[.init(kCTForegroundColorAttributeName as String)] = color } else { a[.init(kCTForegroundColorFromContextAttributeName as String)] = true }
    return CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: a))
}
/// How wide a text is, as a page measures it; the air after the last letter included
func widthOf(_ t: String, _ f: Face, _ size: Double) -> Double {
    let key = "\(f.family)|\(f.weight)|\(f.italic)|\(f.air)|\(size)|\(t)" as NSString
    if let w = widths.object(forKey: key) { return w.doubleValue }
    let w = CTLineGetTypographicBounds(lineOf(t, f, size), nil, nil, nil)
    widths.setObject(NSNumber(value: w), forKey: key)
    return w
}

/// By what they look like, never by their name: family, weight of a title, weight of a paragraph, air between letters
private let LETTERS: [String: (String, Int, Int, Double)] = [
    "modern": ("", 700, 500, -0.02), "neutral": ("Helvetica Neue", 700, 400, -0.02), "geometric": ("Avenir Next", 700, 500, -0.01), "futuristic": ("Futura", 700, 500, 0),
    "rounded": ("rounded", 700, 500, -0.01), "humanist": ("Optima", 700, 400, 0), "classic": ("serif", 700, 400, -0.01), "book": ("Baskerville", 600, 400, 0),
    "elegant": ("Didot", 400, 400, 0), "fashion": ("Bodoni 72", 700, 400, -0.01), "sturdy": ("Rockwell", 700, 400, 0), "condensed": ("Avenir Next Condensed", 700, 500, 0),
    "industrial": ("DIN Condensed", 700, 700, 0.01), "poster": ("Impact", 400, 400, 0.005), "solid": ("Arial Black", 400, 400, -0.03), "typewriter": ("American Typewriter", 600, 400, 0),
    "code": ("mono", 700, 400, -0.02), "handwritten": ("Bradley Hand", 700, 700, 0), "calligraphy": ("Snell Roundhand", 700, 700, 0), "marker": ("Marker Felt", 400, 400, 0),
    "comic": ("Chalkboard SE", 700, 400, 0), "engraved": ("Copperplate", 700, 400, 0.02), "retro": ("Phosphate", 400, 400, 0.03),
]
/// The letter of the captions: as bold as a title in it
func captionFace(_ named: String) -> Face {
    if named.isEmpty { return BOLD }
    let l = LETTERS[named] ?? (familyNamed(named) ?? "", 700, 400, 0)
    return Face(family: l.0, weight: l.1, air: min(0, l.3 / 2))
}
/// Whether the app knows a letter by that name
func knownLetter(_ named: String) -> Bool { LETTERS[named] != nil }
private let WEIGHTS = ["thin": 300, "normal": 400, "medium": 500, "bold": 700, "heavy": 900]
private func familyNamed(_ t: String) -> String? { NSFontManager.shared.availableFontFamilies.first { $0.caseInsensitiveCompare(t) == .orderedSame } }
/// nil: there's no such letter
func cleanLetter(_ v: String) -> String? {
    let p = plain(v), own = v.sub("[^\\p{L}\\p{N} .-]", "").trimmed.upTo(40)
    if p.isEmpty { return "" }
    if LETTERS[p] != nil { return p }
    return own.isEmpty ? nil : familyNamed(own)
}
/// Each line on its own background, as a caption (no box around them all)
func chipsOf(_ x: Item) -> Bool { x.p.on("chips") && !x.p.on("panel") }
func isTitle(_ x: Item) -> Bool { let r = x.p.s("role"); return r.isEmpty ? x.p.s("text").count <= 70 : r == "title" }
private func typeOf(_ x: Item) -> TypeSet {
    let named = x.p.s("font"), l = LETTERS[named] ?? (named.isEmpty ? "" : familyNamed(named) ?? "", 700, 400, 0), big = isTitle(x), p = x.place
    let air = ["tight": -0.05, "wide": 0.12][x.p.s("letter_spacing")] ?? (big ? l.3 : min(0, l.3 / 2))
    let al = x.p.s("align")
    return TypeSet(face: Face(family: l.0, weight: WEIGHTS[x.p.s("weight")] ?? (big ? l.1 : l.2), italic: x.p.on("italic"), air: air),
                   line: (chipsOf(x) ? 1 + 2 * CAP.padY / CAP.size + 0.1 : big ? 1.12 : 1.36) * (["tight": 0.88, "wide": 1.25][x.p.s("line_spacing")] ?? 1),
                   align: !al.isEmpty ? al : !p.rel.isEmpty ? "center" : p.l ? "left" : p.r ? "right" : "center")
}
/// What's seen: the air after the last letter isn't
private func rowWidth(_ f: Face, _ size: Double, _ t: String) -> Double { widthOf(t, f, size) - f.air * size }
/// Lines as even as they can be, in as few as fit; their own line breaks stay. nil: a word doesn't fit
private func setLines(_ text: String, _ f: Face, _ size: Double, _ width: Double) -> ([String], Double)? {
    func w(_ t: String) -> Double { rowWidth(f, size, t) }
    func greedy(_ words: [String], _ most: Double) -> [String] {
        var rows: [String] = []
        for x in words { if let l = rows.last, w("\(l) \(x)") <= most { rows[rows.count - 1] += " \(x)" } else { rows.append(x) } }
        return rows
    }
    var out: [String] = []
    for part in text.components(separatedBy: "\n") {
        // A sign goes with what it's said of ("500 €", "20 %")
        var words: [String] = []
        for x in part.words { if let l = words.last, !x.contains(where: { $0.isLetter || $0.isNumber }) { words[words.count - 1] = l + " " + x } else { words.append(x) } }
        if words.isEmpty { continue }
        if words.contains(where: { w($0) > width }) { return nil }
        var best = greedy(words, width), lo = words.map(w).max()!, hi = width
        let n = best.count
        while n > 1, hi - lo > 4 { let mid = (lo + hi) / 2, r = greedy(words, mid); if r.count <= n { best = r; hi = mid } else { lo = mid } }
        out += best
    }
    return out.isEmpty ? nil : (out, out.map(w).max()!)
}

// MARK: what's drawn

struct ArtItem: Equatable { var rows: [String]; var x = 0.0; var tx = 0.0; var cx = 0.0; var y = 0.0 }
/// A text or a list once measured: its letter, its lines and the box it's drawn in
struct Art: Equatable {
    var size: Double; var line: Double; var w: Double; var h: Double
    var rows: [String] = []; var type: TypeSet? = nil
    var ball = 0.0; var marks = ""; var across = false; var one = false; var items: [ArtItem] = []
    /// A list's points each on their own background, as the captions are (no box around them all)
    var chips = false
    var ink: R = [0, 0, 0, 0]; var box: R = [0, 0, 1, 1]; var panel = false; var z = 10.0; var sig = ""; var solid = ""
}
struct Style: Equatable { var text: String; var back: String; var shade: Bool; var edge = "" }

let LETTER: [String: Double] = ["mini": 0.6, "small": 0.8, "large": 1.5, "huge": 2.1, "full": 2.6]
/// The biggest letter it fits with, up to the one it should have
func fitText(_ F: Format, _ x: Item, _ a: R, card: Double = 0, limit: Double = 999) -> Art? {
    let type = typeOf(x), big = isTitle(x), raw = x.p.s("text"), text = x.p.on("uppercase") ? raw.uppercased() : raw, n = text.utf16.count, side = F.wide
    let base: Double
    if card > 0 { base = (big ? (n <= 18 ? 128 : n <= 40 ? 104 : 84) : n <= 220 ? 50 : 44) * (side ? 1.15 : 1) * card }
    else { base = big ? (side ? 104 : 84) : side ? 52 : 44 }
    let top = min(limit, (base * (LETTER[x.sizeName] ?? 1) * (x.p["scale"]?.n ?? 1)).rounded()), least = min(top, big ? (side ? 44 : 38) : side ? 36 : 30), most = big ? (card > 0 ? 6 : 4) : card > 0 ? 16 : 9
    let parts = text.components(separatedBy: "\n").count
    // A paragraph is read in short lines
    let width = big ? a[2] : min(a[2], max(top * (side ? 25 : 19), a[2] * 0.6))
    for size in stride(from: top, through: least, by: -2) {
        let line = size * type.line
        let room = chipsOf(x) ? width - 2 * chipPads(size).0 : width
        guard let (rows, w) = setLines(text, type.face, size, room), rows.count <= max(most, parts), Double(rows.count) * line <= a[3] else { continue }
        // A short title in one line, if it only takes a slightly smaller letter
        if big, rows.count == 2, n <= 26, parts == 1 {
            for s in stride(from: size, through: max(least, size * 0.8), by: -2) {
                if let (one, w1) = setLines(text, type.face, s, chipsOf(x) ? width - 2 * chipPads(s).0 : width), one.count == 1 { return Art(size: s, line: s * type.line, w: w1, h: s * type.line, rows: one, type: type) }
            }
        }
        return Art(size: size, line: line, w: w, h: Double(rows.count) * line, rows: rows, type: type)
    }
    return nil
}
/// Its place once measured: the box it's drawn in, with room for what comes out of the letters
func artAt(_ x: Item, _ art: Art, _ ink: R, _ panel: Bool) -> Art {
    let chips = !panel && x.kind == "text" && chipsOf(x)
    let edge = panel ? 32 : chips ? chipPads(art.size).0 + 8 : max(AIR, (art.size * 0.4).rounded())
    var o = art
    if x.kind == "text" { o.chips = chips }
    o.ink = ink; o.panel = panel; o.box = [ink[0] - edge, ink[1] - edge, ink[2] + 2 * edge, ink[3] + 2 * edge].map { ($0 + 0.5).rounded(.down) }
    o.sig = ["text", "color", "background", "panel", "chips", "opacity", "outline", "shadow"].map { x.p[$0]?.json ?? "" }.joined(separator: "|") + art.rows.joined(separator: "/") + (art.type.map { "\($0)" } ?? "")
    return o
}

func light(_ hex: String) -> Double {
    let v = Array(hex.dropFirst()).map(String.init)
    guard v.count >= 6 else { return 0 }
    func c(_ i: Int) -> Double { let x = Double(Int(v[i] + v[i + 1], radix: 16) ?? 0) / 255; return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
    return 0.2126 * c(0) + 0.7152 * c(2) + 0.0722 * c(4)
}
func contrast(_ a: String, _ b: String) -> Double { let x = light(a), y = light(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
func rgb(_ hex: String, _ alpha: Double = 1) -> CGColor {
    let n = Int(hex.dropFirst().prefix(6), radix: 16) ?? 0
    return CGColor(srgbRed: Double(n >> 16 & 255) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255, alpha: alpha)
}
func mixed(_ a: String, _ b: String, _ k: Double) -> CGColor {
    let x = rgb(a).components!, y = rgb(b).components!
    return CGColor(srgbRed: x[0] * k + y[0] * (1 - k), green: x[1] * k + y[1] * (1 - k), blue: x[2] * k + y[2] * (1 - k), alpha: 1)
}
/// Whether one colour reads on the other: the line for large text (WCAG 3:1), and every text in Roger is large
func reads(_ a: String, _ b: String) -> Bool { contrast(a, b) >= 3 }
/// The black or the white that reads best on a colour: for a colour nobody said, never for one somebody did
func readsOn(_ c: String, back: Bool = false) -> String { contrast("#ffffff", c) >= contrast("#141416", c) ? "#ffffff" : back ? "#121214" : "#141416" }
/// The captions' two colours after a change: what was said is as said; only the one still as it came (nobody chose it, now or before) is filled in, so it reads
func readable(_ all: Look, _ asked: LookPatch) -> Look {
    var l = all
    let free = Look(), textFree = asked.text == nil && l.text == free.text, backFree = asked.back == nil && l.back == free.back
    if l.back != "none", !reads(l.text, l.back) { if backFree { l.back = readsOn(l.text, back: true) } else if textFree { l.text = readsOn(l.back) } }
    return l
}
/// When the colour not asked for gave way, said
func gaveWay(_ all: Look, _ asked: LookPatch) -> String? {
    let l = readable(all.with(asked), asked), was = all.with(asked)
    func name(_ c: String) -> String { COLOR_NAMES[c]?.lowercased() ?? "changed" }
    if l.back != was.back { return "Background \(name(l.back)) so the text reads" }
    if l.text != was.text { return "Text \(name(l.text)) so it reads" }
    return nil
}

// MARK: ink. Every drawing has its zero at the top left, y going down

extension CGContext {
    /// A text with its baseline at y
    func put(_ t: String, _ f: Face, _ size: Double, _ x: Double, _ y: Double, _ color: CGColor, stroke: Double = 0) {
        saveGState()
        textMatrix = .identity
        translateBy(x: x, y: y); scaleBy(x: 1, y: -1)
        textPosition = .zero
        if stroke > 0 { setTextDrawingMode(.stroke); setLineWidth(stroke); setLineJoin(.round); setStrokeColor(color) } else { setTextDrawingMode(.fill); setFillColor(color) }
        CTLineDraw(lineOf(t, f, size), self)
        restoreGState()
    }
    /// Not affected by how big it's drawn, as a page's shadow isn't
    func shade(_ color: CGColor, blur: Double, down: Double) { setShadow(offset: CGSize(width: 0, height: -down), blur: blur, color: color) }
    func noShade() { setShadow(offset: .zero, blur: 0, color: nil) }
    func round(_ r: CGRect, _ radius: Double) { let k = min(radius, r.width / 2, r.height / 2); addPath(CGPath(roundedRect: r, cornerWidth: k, cornerHeight: k, transform: nil)); fillPath() }
}
private func shadeOf(_ c: CGContext, _ size: Double) { c.shade(CGColor(gray: 0, alpha: 0.42), blur: size * 0.18, down: size * 0.035) }
/// A point's background, as a caption's (31 and 15 around a letter of 54, rounded 27), for its letter
func chipPads(_ size: Double) -> (Double, Double) { ((size * CAP.padX / CAP.size).rounded(), (size * CAP.padY / CAP.size).rounded()) }
func chipRadius(_ size: Double) -> Double { (size * CAP.radius / CAP.size).rounded() }
func drawPanel(_ c: CGContext, _ w: Double, _ h: Double, _ s: Style, _ radius: Double) { c.setFillColor(rgb(s.back, 0.9)); c.round(CGRect(x: 0, y: 0, width: w, height: h), radius) }
func drawText(_ c: CGContext, _ art: Art, _ s: Style, _ ox: Double, _ oy: Double) {
    guard let type = art.type else { return }
    let f = type.face, size = art.size, cap = CTFontGetCapHeight(font(f, size)) / 2
    c.saveGState(); c.translateBy(x: ox, y: oy)
    // The capitals in the middle of their line, whatever the letter
    let rows = art.rows.enumerated().map { i, t -> (String, Double, Double) in
        let w = rowWidth(f, size, t)
        return (t, type.align == "left" ? 0 : type.align == "right" ? art.ink[2] - w : (art.ink[2] - w) / 2, art.line * (Double(i) + 0.5) + cap)
    }
    // Each line on its own background, as a caption's: its margins and roundness for this letter
    if art.chips, s.back != "none" {
        let (px, py) = chipPads(size)
        for (i, r) in rows.enumerated() {
            let w = rowWidth(f, size, r.0), mid = art.line * (Double(i) + 0.5), h = size + 2 * py
            let box = CGRect(x: r.1 - px, y: mid - h / 2, width: w + 2 * px, height: h)
            c.setFillColor(rgb(s.back, 0.95)); c.round(box, min(chipRadius(size), h / 2))
        }
    }
    if s.shade { c.saveGState(); shadeOf(c, size); for r in rows { c.put(r.0, f, size, r.1, r.2, rgb(s.text)) }; c.restoreGState() }
    if !s.edge.isEmpty { for r in rows { c.put(r.0, f, size, r.1, r.2, rgb(s.edge), stroke: max(4, size * 0.09)) } }
    for r in rows { c.put(r.0, f, size, r.1, r.2, rgb(s.text)) }
    c.restoreGState()
}
let BOLD = Face(weight: 700)
func drawItem(_ c: CGContext, _ a: Art, _ i: Int, _ s: Style, _ ox: Double, _ oy: Double) {
    guard a.items.indices.contains(i) else { return }
    let it = a.items[i], bare = s.back == "none", r = a.ball / 2, mid = a.across ? r : it.y + a.line / 2, cx = a.across ? it.cx : it.x + r
    func soft(_ f: () -> Void) { c.saveGState(); if bare, s.shade { shadeOf(c, a.size) }; f(); c.restoreGState() }
    c.saveGState(); c.translateBy(x: ox, y: oy)
    // Its own background, as a caption's: the caption's colour, its margins and roundness for this letter
    if a.chips, !bare {
        let (px, py) = chipPads(a.size), wide = it.rows.map { widthOf($0, BOLD, a.size) }.max() ?? 0, rows = Double(it.rows.count) * a.line
        let r = a.across ? CGRect(x: it.cx - wide / 2 - px, y: it.y - py, width: wide + 2 * px, height: rows + 2 * py)
                         : CGRect(x: it.x - px, y: it.y - py, width: it.tx - it.x + wide + 2 * px, height: rows + 2 * py)
        c.setFillColor(rgb(s.back, 0.9)); c.round(r, min(chipRadius(a.size), r.height / 2))
    }
    if a.marks != "none" {
        let q = a.marks == "dots" ? r * 0.68 : r
        soft { c.setFillColor(rgb(s.text)); c.fillEllipse(in: CGRect(x: cx - q, y: mid - q, width: 2 * q, height: 2 * q)) }
    }
    if a.marks == "numbers" {
        let small = (a.size * (i >= 9 ? 0.62 : 0.72)).rounded(), t = String(i + 1)
        c.put(t, BOLD, small, cx - widthOf(t, BOLD, small) / 2, mid + small * 0.355, rgb(bare ? (light(s.text) > 0.3 ? "#141416" : "#ffffff") : s.back))
    }
    for (k, t) in it.rows.enumerated() {
        let x = a.across ? it.cx - widthOf(t, BOLD, a.size) / 2 : it.tx, y = it.y + a.line * (Double(k) + 0.5) + a.size * 0.355
        soft { c.put(t, BOLD, a.size, x, y, rgb(s.text)) }
    }
    c.restoreGState()
}

// MARK: captions

enum CAP { static let size = 54.0, line = 69.0, padX = 31.0, padY = 15.0, radius = 27.0, max = 640.0, one = 600.0, widest = 780.0, dim = 0.55 }
enum BAND { static let h = 320.0, foot = 40.0 }
func capWidth(_ t: String, _ f: Face = BOLD) -> Double { widthOf(t, f, CAP.size) }
struct CapWord { var text: String; var raw: String; var s: Double; var e: Double; var j: Bool }
final class CapGroup { let words: [CapWord], lines: [[Int]]; init(_ w: [CapWord], _ l: [[Int]]) { words = w; lines = l } }
struct CapShot { var s: Double; var e: Double; var group: CapGroup; var word: Int; var face = BOLD; var edge = ""; var solid = ""; var k = 1.0; var off = false; var cx = 0.0; var most = 0.0; var foot = 0.0 }
/// Which words go on each line, the two as even as they can be; nil: they don't fit
private func capLines(_ words: [String], _ f: Face) -> [[Int]]? {
    let all = Array(words.indices)
    func w(_ a: Int, _ b: Int) -> Double { capWidth(words[a..<b].joined(separator: " "), f) }
    if words.count == 1 || w(0, words.count) <= CAP.one { return [all] }
    var best = 1, v = Double.infinity
    for k in 1..<words.count { let m = max(w(0, k), w(k, words.count)); if m < v { v = m; best = k } }
    if v > CAP.max, words.count > 2 { return nil }
    return [Array(all[..<best]), Array(all[best...])]
}
/// A few words at a time, up to two lines, cut where the voice does; one shot for each lit word
func captionShots(_ words: [Word], _ breaks: Set<Int>, _ face: Face = BOLD) -> [CapShot] {
    var groups: [[CapWord]] = [], g: [CapWord] = []
    func close() { if !g.isEmpty { groups.append(g) }; g = [] }
    for w in words {
        let text = w.text.sub("^[\"“”«(]+|[\"“”»).,;:…]+$", "")
        if text.isEmpty { continue }
        let j = (w.j ?? false) || breaks.contains(w.no)
        if let l = g.last, j || w.s - l.e > 0.5 || g.count >= 6 || l.raw.has("[.?!…]$") || (g.count >= 4 && l.raw.has("[,;:]$")) || capLines(g.map(\.text) + [text], face) == nil { close() }
        g.append(CapWord(text: text, raw: w.text, s: w.s, e: w.e, j: j))
    }
    close()
    // No word left on its own: it takes one from before
    if groups.count > 1 { for n in 1..<groups.count {
        let a = groups[n - 1], b = groups[n], last = a.last!
        if b.count == 1, !b[0].j, a.count >= 4, !last.raw.has("[.?!…]$"), b[0].s - last.e <= 0.5 { groups[n].insert(groups[n - 1].removeLast(), at: 0) }
    } }
    let made = groups.map { CapGroup($0, capLines($0.map(\.text), face) ?? [Array($0.indices)]) }
    var shots: [CapShot] = []
    for (n, g) in made.enumerated() {
        var end = g.words.last!.e + 0.35
        if n + 1 < made.count, made[n + 1].words[0].s < end + 0.15 { end = made[n + 1].words[0].s }
        for (i, w) in g.words.enumerated() {
            let e = i + 1 < g.words.count ? g.words[i + 1].s : max(end, w.s + 0.05)
            if e > w.s { shots.append(CapShot(s: w.s, e: e, group: g, word: i, face: face)) }
        }
    }
    return shots
}
/// cx: their middle; foot: where they end
func drawCaption(_ c: CGContext, _ q: CapShot, _ l: Look, _ cx: Double, _ foot: Double) {
    // An edge they asked for outlines the letters, on their background if they have one
    let words = q.group.words, F = q.face, bare = l.back == "none", space = capWidth(" ", F) + (bare ? 9 : 0)
    let rows = q.group.lines.map { r in (r, r.reduce(0) { $0 + capWidth(words[$1].text, F) } + space * Double(r.count - 1)) }, wide = rows.map(\.1).max() ?? 0
    // A very long word shrinks to fit
    let k = min(q.k * min(1, (CAP.widest - CAP.padX * 2) / wide), q.most > 0 ? q.most / (wide + CAP.padX * 2) : .infinity)
    c.saveGState(); c.translateBy(x: cx, y: foot); c.scaleBy(x: k, y: k)
    let h = Double(rows.count) * CAP.line + CAP.padY * 2, top = -h
    if !bare { c.setFillColor(rgb(l.back, 0.9)); c.round(CGRect(x: -wide / 2 - CAP.padX, y: top, width: wide + CAP.padX * 2, height: h), CAP.radius) }
    for (n, r) in rows.enumerated() {
        var x = -r.1 / 2
        let y = top + CAP.padY + CAP.line * Double(n) + CAP.line * 0.5 + CAP.size * 0.355
        for i in r.0 {
            let t = words[i].text, lit = i == q.word
            if bare, !q.solid.isEmpty, q.edge.isEmpty {
                // Over a plain colour nothing else is needed; the factory white gives way to one that reads on it, a colour they chose doesn't
                c.put(t, F, CAP.size, x, y, rgb(l.text != Look().text || reads(l.text, q.solid) ? l.text : readsOn(q.solid), lit ? 1 : CAP.dim))
            } else if bare {
                // No background: an edge that keeps it readable over anything, a white T-shirt too
                let pale = light(l.text) > 0.3, edge = !q.edge.isEmpty ? q.edge : pale ? "#141416" : "#ffffff"
                c.saveGState(); c.shade(CGColor(gray: light(edge) < 0.3 ? 0 : 1, alpha: 0.55), blur: 16, down: 2); c.put(t, F, CAP.size, x, y, rgb(edge), stroke: q.edge.isEmpty ? 7 : 9); c.restoreGState()
                // Solid, so the edge under it doesn't show through
                c.put(t, F, CAP.size, x, y, lit ? rgb(l.text) : mixed(l.text, edge, 0.7))
            } else {
                if !q.edge.isEmpty { c.put(t, F, CAP.size, x, y, rgb(q.edge, lit ? 1 : CAP.dim), stroke: 9) }
                c.put(t, F, CAP.size, x, y, rgb(l.text, lit ? 1 : CAP.dim))
            }
            x += capWidth(t, F) + space
        }
    }
    c.restoreGState()
}

// MARK: a picture to draw on

func canvas(_ w: Double, _ h: Double, _ draw: (CGContext) -> Void) -> CGImage? {
    let W = max(1, Int(w)), H = max(1, Int(h))
    guard let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    c.translateBy(x: 0, y: Double(H)); c.scaleBy(x: 1, y: -1)
    c.setShouldSmoothFonts(false); c.interpolationQuality = .high
    draw(c)
    return c.makeImage()
}
func pngData(_ i: CGImage) -> Data? { NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:]) }
