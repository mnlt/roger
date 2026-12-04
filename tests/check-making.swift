import Foundation
// The making of a take, as the app decides it: making <take dir>
@main struct MakingCheck {
    static func main() throws {
        let take = URL(fileURLWithPath: CommandLine.arguments[1])
        let edit = try JSONDecoder().decode(Edit.self, from: Data(contentsOf: take.appendingPathComponent("edit.json")))
        let plan = Plan(j: try J.parse(String(contentsOf: take.appendingPathComponent("plan.json"), encoding: .utf8)))
        let look = (try? JSONDecoder().decode(Look.self, from: Data(contentsOf: take.appendingPathComponent("look.json")))) ?? Look()
        if CommandLine.arguments.count > 2, CommandLine.arguments[2] == "--asked" {
            // Asked while editing, the first landing later than the next two: told in the order asked, each on the video
            // as it was then, and nothing already put goes away (the video it shows never goes back to an older one)
            let late = edit.words.compactMap(\.n).filter { n in edit.words.first { $0.n == n }!.s > 1.5 }.first ?? 0
            func ask(_ at: Int, _ b: String, _ a: String?) -> EditAsk { EditAsk(voice: "/v\(b).caf", words: [], said: "ask \(b)", at: at, before: b, after: a) }
            guard let p = makingOf(edit, plan, Scene(edit, plan, look).spec, asks: [ask(late, "b0", "b1"), ask(0, "b1", "b2"), ask(0, "b2", nil)]) else { print("making asked: FAILED (nothing)"); exit(1) }
            let rank = ["b0": 0, "b1": 1, "b2": 2], said = p.filter { $0.voice != nil }.map { $0.video ?? "final" }
            let shown = p.map { $0.video.flatMap { rank[$0] } ?? 3 }
            let ok = said == ["b0", "b1", "b2"] && zip(shown, shown.dropFirst()).allSatisfy { $0 <= $1 } && p.last?.video == nil
            print(ok ? "making asked: ok" : "making asked: FAILED \(said) \(shown)"); if !ok { exit(1) }; return
        }
        guard let p = makingOf(edit, plan, Scene(edit, plan, look).spec) else { print("nothing asked"); return }
        if CommandLine.arguments.count > 2 {
            // with a final and a place for it: the spec the engine takes
            let a = CommandLine.arguments
            let spec = MakingSpec(final: a[2], raw: take.appendingPathComponent("original.mp4").path, out: a[3], progress: "", pieces: p)
            try JSONEncoder().encode(spec).write(to: URL(fileURLWithPath: a[3] + ".json")); return
        }
        for x in p { print(x.kind, String(format: "%.2f→%.2f", x.f0, x.f1), x.ring.map { "ring \($0.map { Int($0) })" } ?? "", x.after == true ? "after" : "", (x.words ?? []).map(\.text).joined(separator: " ")) }
    }
}
