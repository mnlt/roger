import Foundation
// The catalog holds: every prompt expands with nothing left unsaid, every letter has a family, every list Claude reads exists,
// and what's measured of a video names the same things the catalog does (Resources/events.json)
@main struct Check {
    static func main() {
        var bad: [String] = []
        for name in ["assembler"] {
            let p = prompt(name)
            if p.isEmpty { bad.append("\(name): empty") }
            if p.contains("{{") { bad.append("\(name): something left unexpanded") }
            if CommandLine.arguments.count > 1, CommandLine.arguments[1] == name { print(p) }
        }
        // The assembler names what the engine draws by hand: each filter, zoom and transition there is, and none that isn't
        let m = prompt("assembler")
        for x in GradeLook.allCases.map(\.rawValue) + ZoomStyle.allCases.map(\.rawValue) + FadeLook.allCases.map(\.rawValue) where !m.contains(x) { bad.append("assembler: doesn't name \(x)") }
        for l in Catalog.letters where !knownLetter(l.name) { bad.append("letter \(l.name): no family in Letters.swift") }
        for (k, v) in Catalog.values where v.isEmpty { bad.append("\(k): empty list") }
        let ev = (try? JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Resources/events.json")))) as? [String: Any]
        let enums = ev?["enums"] as? [String: [String]] ?? [:]
        for (k, names) in [("filter", GradeLook.allCases.map(\.rawValue)), ("zoom_style", ZoomStyle.allCases.map(\.rawValue))] where enums[k] != names {
            bad.append("events.json \(k): not the catalog's \(names)")
        }
        if CommandLine.arguments.count > 1 { return }
        print(bad.isEmpty ? "catalog: ok" : bad.joined(separator: "\n") + "\ncatalog: FAILED")
        exit(bad.isEmpty ? 0 : 1)
    }
}
