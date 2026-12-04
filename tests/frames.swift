import Foundation
// The engine's pictures, checked: a take, a few fixed orders (no Claude), and the frame.json and art the app would hand the engine.
// frames <take dir> <out dir> <ops json>
// Also choices.json, what the engine cuts the take by (studio recut): orders that cut need the take cut again first,
// and this run again on the edit that makes (tests/pieces.sh)
@main struct Frames {
    static func main() throws {
        let a = CommandLine.arguments, take = URL(fileURLWithPath: a[1]), out = URL(fileURLWithPath: a[2])
        let edit = try JSONDecoder().decode(Edit.self, from: Data(contentsOf: take.appendingPathComponent("edit.json")))
        let plan0 = Plan(j: try J.parse(String(contentsOf: take.appendingPathComponent("plan.json"), encoding: .utf8)))
        let look = (try? JSONDecoder().decode(Look.self, from: Data(contentsOf: take.appendingPathComponent("look.json")))) ?? Look()
        let plan = try applyOps(plan0, try J.parse(a[3]).a ?? [], edit.heard)
        let s = Scene(edit, plan, look)
        let art = out.appendingPathComponent("art")
        try FileManager.default.createDirectory(at: art, withIntermediateDirectories: true)
        try JSONEncoder().encode(s.spec).write(to: out.appendingPathComponent("frame.json"))
        try JSONEncoder().encode(try decided(edit.heard, plan, same: true)).write(to: out.appendingPathComponent("choices.json"))
        for x in s.under { if let d = x.image.flatMap(pngData) { try d.write(to: art.appendingPathComponent(x.file)) } }
    }
}
