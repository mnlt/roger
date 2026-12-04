// What each thing really costs: the same prompts Roger sends, to the real Claude, and the tokens it says it used.
//   cost <take folder>… (ROGER_PROMPTS, ROGER_HOME with images)
import AppKit
@main struct Cost {
    static let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["ROGER_HOME"]!)
    static func call(_ name: String, _ text: String, _ system: String, effort: String, images: [AI.Shot] = [], web: Bool = false, model: String = "sonnet") async -> String {
        var args = ["-p", "--tools", web ? "WebSearch,WebFetch" : "", "--output-format", images.isEmpty ? "json" : "stream-json", "--no-session-persistence", "--setting-sources", "", "--model", model, "--effort", effort]
        if web { args += ["--allowedTools", "WebSearch,WebFetch"] }
        args.append("--system-prompt=" + system)
        var input = Data(text.utf8)
        if !images.isEmpty { args += ["--input-format", "stream-json", "--verbose"]; input = try! JSONSerialization.data(withJSONObject: ["type": "user", "message": ["role": "user", "content": images.map(\.j) + [["type": "text", "text": text]]]]) + Data("\n".utf8) }
        var env = ProcessInfo.processInfo.environment; for k in env.keys where k.hasPrefix("CLAUDE") || k.hasPrefix("ANTHROPIC") { env[k] = nil }
        let t = Date()
        guard let out = try? await Run.go(ClaudeCode.path!, args, input: input, seconds: 400, env: env, code: false) else { print("\(name)\tFAILED"); return "" }
        let line = out.components(separatedBy: "\n").last { $0.contains("\"type\":\"result\"") } ?? out
        guard let j = try? J.parse(line) else { print("\(name)\tunreadable \(out.prefix(200))"); return "" }
        let u = j["usage"] ?? .null
        func n(_ k: String) -> Int { u[k]?.int ?? 0 }
        let models = (j["modelUsage"]?.o ?? Obj()).map { "\($0.0):\($0.1["costUSD"]?.text ?? "")" }.joined(separator: ",")
        print("\(name)\tin \(n("input_tokens"))\tcw \(n("cache_creation_input_tokens"))\tcr \(n("cache_read_input_tokens"))\tout \(n("output_tokens"))\t$\(String(format: "%.4f", j["total_cost_usd"]?.n ?? -1))\t\(String(format: "%.1f", -t.timeIntervalSinceNow))s\tws \(u["server_tool_use"]?["web_search_requests"]?.text ?? "0")\t\(models)\(j["is_error"]?.flag == true ? "\tERR \(j["result"]?.text.prefix(120) ?? "")" : "")")
        return j["result"]?.text ?? ""
    }
    static func main() async {
        setvbuf(stdout, nil, _IONBF, 0)
        let dirs = CommandLine.arguments.dropFirst()
        func edit(_ d: String) -> Edit { numbered(try! JSONDecoder().decode(Edit.self, from: Data(contentsOf: URL(fileURLWithPath: d + "/edit.json")))) }
        func plan(_ d: String) -> Plan? { (try? String(contentsOfFile: d + "/plan.json", encoding: .utf8)).flatMap { try? J.parse($0) }.map { Plan(j: $0) } }
        for d in dirs {
            let e = edit(d)
            for r in 1...2 { let a = await call("edit \(Int(e.duration))s \(e.heard.count)w #\(r)", assemblerAsk(e, [], [], before: "", shortcuts: Shortcut.first), prompt("assembler"), effort: "medium"); if let j = AI.read(a), (try? applyOps(rawPlan(e), inOrder(fixed(correction(j, rawPlan(e), e, []), rawPlan(e), standard: Obj()).ops), e.heard)) == nil { print("   (not all of it applies)") } else if AI.read(a) == nil { print("   (not valid)") } }
        }
        // Long ones: their takes one after another
        func long(_ minutes: Double) -> Edit {
            var all = edit(dirs.first!); all.heard = []; var t = 0.0, i = 0
            let es = dirs.map(edit).filter { $0.heard.count > 60 }
            while t < minutes * 60 { let e = es[i % es.count]; all.heard += e.heard.map { var w = $0; w.s += t; w.e += t; w.n = nil; return w }; t += e.duration; i += 1 }
            all.duration = t; return all
        }
        for m in [3.0, 10.0] { let e = long(m); _ = await call("edit \(Int(e.duration))s \(e.heard.count)w", assemblerAsk(e, [], [], before: ""), prompt("assembler"), effort: "medium") }
        let d = dirs.first { plan($0) != nil && edit($0).heard.count > 60 }!, e = edit(d), p = plan(d)!
        for said in ["add a title saying Hello at the top for two seconds", "put me in a circle at the top left when I say news", "the second image bigger and without borders", "remove the part where I talk about the elections", "make it all more serious, with a newspaper font in the title"] { _ = await call("fix", correctionAsk(said, e, p, 20, [], Look(), fresh: true), prompt("assembler"), effort: "medium") }
        let l = long(10); _ = await call("fix on 10 min", correctionAsk("add a title saying Hello at the start", l, planFrom(l), 20, [], Look(), fresh: true), prompt("assembler"), effort: "medium")
                _ = await call("note", beforeAsk("in the next one keep the filler words", [], []), prompt("assembler"), effort: "low")
        _ = await call("shortcut", shortcutsAsk("when I say boom zoom in x3", Shortcut.first, []), prompt("shortcuts") + piecesText(), effort: "low")
        let pics = (try? FileManager.default.contentsOfDirectory(at: home.appendingPathComponent("images"), includingPropertiesForKeys: nil))?.filter { $0.pathExtension == "jpg" } ?? []
        if pics.count > 4 {
            _ = await call("look at an image", "File: \"a.png\". Text that can be read in it: \"\"" + AI.shape(#"{"name":"string","about":"string"}"#), prompt("looker"), effort: "low", images: [AI.Shot(pics[0])!])
            _ = await call("choose among 5", "They ask for: \"a crest\". Name: \"Crest\". Kind: logo.\nThe images, in order:\n1\n2\n3\n4\n5" + AI.shape(#"{"n":"number","about":"string"}"#), prompt("chooser"), effort: "low", images: pics.prefix(5).compactMap { AI.Shot($0) })
            _ = await call("crop (each of 2)", "They ask for: \"the face\"." + AI.shape(#"{"found":"boolean","left":"number","top":"number","right":"number","bottom":"number"}"#), prompt("finder"), effort: "low", images: [AI.Shot(pics[1])!])
        }
        _ = await call("web search", "Search the internet for this image: \"the Villarreal crest\" (\"Villarreal CF crest\"). Give up to 6 public web pages where that image is the main one, and if you know them from what you've read, direct addresses of the image (.jpg, .png, .webp). Without making any up." + AI.shape(#"{"images":["string"],"pages":["string"]}"#), prompt("web"), effort: "low", web: true)
        // The smaller model
        for d in dirs.prefix(3) { let e = edit(d), a = await call("HAIKU edit \(Int(e.duration))s", assemblerAsk(e, [], [], before: ""), prompt("assembler"), effort: "medium", model: "haiku"); if let j = AI.read(a), let q = try? applyOps(rawPlan(e), inOrder(fixed(correction(j, rawPlan(e), e, []), rawPlan(e), standard: Obj()).ops), e.heard) { print("   keeps:", q.order.map { e.heard[$0].text }.joined(separator: " ").prefix(300)) } else { print("   (not valid)") } }
    }
}
