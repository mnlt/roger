import Foundation
// A take's lists as the app would show them: when each point comes and when the list goes, and what's seen at a moment.
// lists <take dir> [seconds… → <take dir>/lists-<t>.png: the screen at t, the lists only, over grey]
@main struct ListsCheck {
    static func main() throws {
        let a = CommandLine.arguments, take = URL(fileURLWithPath: a[1])
        let edit = try JSONDecoder().decode(Edit.self, from: Data(contentsOf: take.appendingPathComponent("edit.json")))
        let plan = Plan(j: try J.parse(String(contentsOf: take.appendingPathComponent("plan.json"), encoding: .utf8)))
        let look = (try? JSONDecoder().decode(Look.self, from: Data(contentsOf: take.appendingPathComponent("look.json")))) ?? Look()
        let s = Scene(edit, plan, look)
        for l in s.lists {
            print(String(format: "list %d: %.2f → %.2f%@", l.id, l.s, l.e, l.stays ? " (stays)" : ""))
            for p in l.items { print(String(format: "  %.2f  %@", p.t, p.text)) }
        }
        for t in a.dropFirst(2).compactMap(Double.init) {
            let shown = s.sprites.filter { $0.id.hasPrefix("list") && $0.pose(t) != nil }
            guard let img = canvas(s.F.w, s.F.h, { c in
                c.setFillColor(rgb("#7a8288")); c.fill(CGRect(x: 0, y: 0, width: s.F.w, height: s.F.h))
                for x in shown { if let p = x.pose(t) { c.saveGState(); c.setAlpha(p.a); c.translateBy(x: x.box[0] + p.dx, y: x.box[1] + p.dy); x.draw(c); c.restoreGState() } }
            }), let d = pngData(img) else { continue }
            try d.write(to: take.appendingPathComponent(String(format: "lists-%.1f.png", t)))
        }
    }
}
