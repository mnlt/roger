import CoreGraphics
import Foundation

// A moment of the result drawn plainly: the take's picture where the camera is, the images, the texts, the lists and the captions.
// What Claude looks at before it places something, and what the checks look at.

/// The take's own time at a moment of the result
func sourceTime(_ edit: Edit, _ at: Double) -> Double {
    var gone = 0.0, src = edit.segments.first?.s ?? 0
    for g in edit.segments { let d = g.e - g.s; if at <= gone + d { return g.s + (at - gone) }; gone += d; src = g.e }
    return src
}
/// Half the size of the video. zones: the nine zones of the safe part marked, with their names
func drawnMoment(_ s: Scene, _ at: Double, cam: CGImage, zones: Bool, k: Double = 0.5, picture: (String) -> CGImage?) -> CGImage? {
    let F = s.F, key = s.keys.last { $0.t <= at + 0.001 }, whole: R = [0, 0, F.w, F.h]
    func box(_ r: R) -> CGRect { CGRect(x: r[0], y: r[1], width: r[2], height: r[3]) }
    func fill(_ c: CGContext, _ i: CGImage, _ r: R) {
        let iw = Double(i.width), ih = Double(i.height), q = max(r[2] / iw, r[3] / ih), w = iw * q, h = ih * q
        c.saveGState(); c.clip(to: box(r)); c.drawUp(i, CGRect(x: r[0] + (r[2] - w) / 2, y: r[1] + (r[3] - h) / 2, width: w, height: h)); c.restoreGState()
    }
    func pic(_ c: CGContext, _ p: PicKey) {
        guard var i = picture(p.id) else { return }
        if let r = p.crop, let part = i.cropping(to: CGRect(x: r[0] * Double(i.width), y: r[1] * Double(i.height), width: r[2] * Double(i.width), height: r[3] * Double(i.height))) { i = part }
        c.saveGState(); c.setAlpha(p.o); c.drawUp(i, box(p.at)); c.restoreGState()
    }
    func sprites(_ c: CGContext, _ list: [Sprite]) {
        for x in list {
            guard let p = x.pose(at) else { continue }
            let b = x.box
            c.saveGState(); c.setAlpha(p.a); c.translateBy(x: b[0] + p.dx + b[2] / 2, y: b[1] + p.dy + b[3] / 2); c.scaleBy(x: p.k, y: p.k); c.translateBy(x: -b[2] / 2, y: -b[3] / 2); x.draw(c); c.restoreGState()
        }
    }
    return canvas(F.w * k, F.h * k) { c in
        c.scaleBy(x: k, y: k)
        c.setFillColor(CGColor(gray: 0, alpha: 1)); c.fill(box(whole))
        if let key, key.box > 0 {
            // What's behind them when they're in a box
            if key.back.hasPrefix("#") { c.setFillColor(rgb(key.back)); c.fill(box(whole)) }
            else if key.back.hasPrefix("img:") || key.back.hasPrefix("pic:"), let i = picture(String(key.back.dropFirst(4))) { fill(c, i, whole) }
            else { fill(c, cam, whole); c.setFillColor(CGColor(gray: 0, alpha: 0.55)); c.fill(box(whole)) }
        } else { fill(c, cam, whole) }
        for p in key?.pics ?? [] where p.z < 0 { pic(c, p) }
        sprites(c, s.under)
        if let key, key.box > 0, !key.gone {
            let r = min(key.r, key.cam[2] / 2, key.cam[3] / 2)
            c.saveGState(); c.addPath(CGPath(roundedRect: box(key.cam), cornerWidth: r, cornerHeight: r, transform: nil)); c.clip(); fill(c, cam, key.cam); c.restoreGState()
        }
        for p in (key?.pics ?? []).filter({ $0.z >= 0 }).sorted(by: { $0.z < $1.z }) { pic(c, p) }
        s.draw(c, at)
        if zones {
            let a = safeArea(F), yellow = CGColor(red: 1, green: 0.85, blue: 0, alpha: 0.95)
            let names = [["top left", "top", "top right"], ["center left", "center", "center right"], ["bottom left", "bottom", "bottom right"]]
            c.setStrokeColor(yellow); c.setLineWidth(4)
            for r in 0..<3 { for col in 0..<3 {
                let cell = CGRect(x: a[0] + a[2] * Double(col) / 3, y: a[1] + a[3] * Double(r) / 3, width: a[2] / 3, height: a[3] / 3)
                c.stroke(cell)
                c.put(names[r][col], BOLD, 30, cell.minX + 12, cell.minY + 36, CGColor(gray: 0, alpha: 1), stroke: 8)
                c.put(names[r][col], BOLD, 30, cell.minX + 12, cell.minY + 36, yellow)
            } }
        }
    }
}

extension CGContext {
    /// An image upright, on a canvas whose y goes down
    func drawUp(_ i: CGImage, _ r: CGRect) { saveGState(); translateBy(x: r.minX, y: r.maxY); scaleBy(x: 1, y: -1); draw(i, in: CGRect(origin: .zero, size: r.size)); restoreGState() }
}
