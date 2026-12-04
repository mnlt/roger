import AVFoundation
import CoreImage
import Foundation
import NaturalLanguage
import Speech
import Vision

// MARK: hearing

/// The Mac's name for a language: Spain's Spanish and America's English for these two, as it says for the others
func localeOf(_ lang: String) -> String { lang.contains("_") ? lang : ["es": "es_ES", "en": "en_US"][lang] ?? lang }

func transcribe(_ wav: URL, _ lang: String) async throws -> [Word] {
    let want = Locale(identifier: localeOf(lang))
    guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: want) else { throw Fail("language") }
    let t = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [],
                              attributeOptions: [.audioTimeRange, .transcriptionConfidence])
    if let request = try await AssetInventory.assetInstallationRequest(supporting: [t]) { try await request.downloadAndInstall() }
    let analyzer = SpeechAnalyzer(modules: [t])
    await expect(analyzer)
    let collect = Task { () throws -> [Word] in
        var words = [Word]()
        for try await r in t.results where r.isFinal {
            for run in r.text.runs {
                guard let range = run.audioTimeRange else { continue }
                let parts = String(r.text[run.range].characters).split(whereSeparator: { $0.isWhitespace })
                if parts.isEmpty { continue }
                let total = Double(parts.reduce(0) { $0 + $1.count })
                var at = range.start.seconds
                for p in parts {
                    let d = range.duration.seconds * Double(p.count) / total
                    if p.contains(where: { $0.isLetter || $0.isNumber }) {
                        words.append(Word(text: String(p), s: at, e: at + d, c: run.transcriptionConfidence ?? 0.5))
                    } else if !words.isEmpty { words[words.count - 1].text += String(p) }
                    at += d
                }
            }
        }
        return words
    }
    let file = try AVAudioFile(forReading: wav)
    if let last = try await analyzer.analyzeSequence(from: file) { try await analyzer.finalizeAndFinish(through: last) }
    else { await analyzer.cancelAndFinishNow() }
    return try await collect.value.sorted { $0.s < $1.s }
}

func dictate(_ wav: URL, _ lang: String) async throws -> [Word] {
    guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: lang)) else { throw Fail("language") }
    let t = DictationTranscriber(locale: locale, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [], attributeOptions: [.audioTimeRange, .transcriptionConfidence])
    if let request = try await AssetInventory.assetInstallationRequest(supporting: [t]) { try await request.downloadAndInstall() }
    let analyzer = SpeechAnalyzer(modules: [t])
    await expect(analyzer)
    let collect = Task { () throws -> [Word] in
        var words = [Word]()
        for try await r in t.results where r.isFinal {
            for run in r.text.runs {
                guard let range = run.audioTimeRange else { continue }
                let p = String(r.text[run.range].characters).trimmingCharacters(in: .whitespaces)
                if !p.contains(where: { $0.isLetter || $0.isNumber }) { if !words.isEmpty { words[words.count - 1].text += p }; continue }
                if range.start.seconds.isFinite && range.end.seconds.isFinite { words.append(Word(text: p, s: range.start.seconds, e: range.end.seconds, c: run.transcriptionConfidence ?? 0.5)) }
            }
        }
        return words
    }
    let file = try AVAudioFile(forReading: wav)
    if let last = try await analyzer.analyzeSequence(from: file) { try await analyzer.finalizeAndFinish(through: last) }
    else { await analyzer.cancelAndFinishNow() }
    return try await collect.value
}

func writeWav(_ pcm: [Float]) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("studio-\(UUID().uuidString).wav")
    let f = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    let file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000,
        AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false])
    let buf = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(max(1, pcm.count)))!
    buf.frameLength = AVAudioFrameCount(pcm.count)
    pcm.withUnsafeBufferPointer { p in if let b = p.baseAddress { buf.floatChannelData![0].update(from: b, count: pcm.count) } }
    try file.write(from: buf)
    return url
}

func sure(_ w: [Word]) -> Double {
    let d = w.reduce(0) { $0 + Double($1.text.count) }
    return d == 0 ? 0 : w.reduce(0) { $0 + $1.c * Double($1.text.count) } / d
}
func note(_ s: String) { FileHandle.standardError.write((s + "\n").data(using: .utf8)!) }

/// Two ears: the transcriber writes better (and hears the fillers); dictation knows exactly when each word sounds.
func hear(_ pcm: [Float], _ asked: String) async throws -> (String, [Word]) {
    var lang = asked
    // Which languages it may be: what they spoke last time, and the ones this Mac is set to (a French Mac: French). Any the Mac hears
    let hint = lang.hasPrefix("auto:") ? String(lang.dropFirst(5)) : ""
    if lang.hasPrefix("auto:") && hint.isEmpty { lang = "auto" }
    var maybe: [String] = []
    for l in [hint] + Locale.preferredLanguages.map({ String($0.prefix(2)) }) + ["en"] where !l.isEmpty && !maybe.contains(l) { maybe.append(l) }
    maybe = Array(maybe.prefix(3))
    let them = maybe.map { NLLanguage(rawValue: $0) }
    /// How much each one is what was heard, by every ear's writing together
    func pick(_ texts: [String]) -> String {
        var score = [String: Double]()
        for t in texts where !t.isEmpty {
            let r = NLLanguageRecognizer(); r.languageConstraints = them; r.processString(t)
            for (k, v) in r.languageHypotheses(withMaximum: them.count) { score[k.rawValue, default: 0] += v }
        }
        return maybe.max { (score[$0] ?? 0) < (score[$1] ?? 0) } ?? maybe[0]
    }
    func text(_ r: Result<[Word], Error>) -> String { ((try? r.get()) ?? []).filter { !isFiller($0.text) }.map(\.text).joined(separator: " ") }
    // What's heard first, to tell the language by
    let clip = try writeWav(Array(pcm.prefix(16000 * 25)))
    defer { try? FileManager.default.removeItem(at: clip) }
    var said = ""
    // "auto:es": most likely what they spoke last time. Heard in that one first: the others wake up only when it doesn't fit (they take long to wake)
    if !hint.isEmpty {
        let heard = text(await Result { try await transcribe(clip, hint) })
        let r = NLLanguageRecognizer(); r.languageConstraints = them; r.processString(heard)
        let sure = r.languageHypotheses(withMaximum: them.count)[NLLanguage(rawValue: hint)] ?? 0
        note("hint \(hint): \(sure) on \(heard.split(separator: " ").count) words, of \(maybe)")
        if heard.split(separator: " ").count >= 3 && sure >= 0.8 { lang = hint; said = heard } else { lang = "auto" }
    }
    if lang == "auto" {
        // Which language: what each ear writes down about the first seconds, read together
        var heard: [Result<[Word], Error>] = []
        await withTaskGroup(of: (Int, Result<[Word], Error>).self) { g in
            for (i, l) in maybe.enumerated() { g.addTask { (i, await Result { try await transcribe(clip, l) }) } }
            var all = [(Int, Result<[Word], Error>)](); for await x in g { all.append(x) }
            heard = all.sorted { $0.0 < $1.0 }.map(\.1)
        }
        if heard.allSatisfy({ if case .failure = $0 { true } else { false } }) {   // only the older ear on this Mac
            heard = []
            for l in maybe { heard.append(await Result { try await dictate(clip, localeOf(l)) }) }
            if heard.allSatisfy({ if case .failure = $0 { true } else { false } }) { _ = try heard[0].get() }
        }
        let texts = heard.map(text)
        lang = pick(texts); said = texts[maybe.firstIndex(of: lang) ?? 0]
        note("language: \(lang) of \(maybe)")
    }
    // None of those: what was written down still reads as the language it was (French written by the Spanish ear reads French).
    // Heard again in that one, and kept if it reads as itself
    if !said.isEmpty {
        let r = NLLanguageRecognizer(); r.processString(said)
        if let (o, p) = r.languageHypotheses(withMaximum: 1).first, o.rawValue != lang, p > 0.7 {
            let again = text(await Result { try await transcribe(clip, o.rawValue) })
            let rr = NLLanguageRecognizer(); rr.processString(again)
            let q = rr.languageHypotheses(withMaximum: 1)[o] ?? 0
            note("reads as \(o.rawValue) (\(p)); heard in it: \(q)")
            if again.split(separator: " ").count >= 3, q > 0.8 { lang = o.rawValue }
        }
    }
    let wav = try writeWav(pcm)
    defer { try? FileManager.default.removeItem(at: wav) }
    let code = localeOf(lang)
    async let one = Result { try await transcribe(wav, code) }
    async let two = Result { try await dictate(wav, code) }
    let (r1, r2) = await (one, two)
    if case .failure(let e) = r1, case .failure = r2 { throw e }
    let t = (try? r1.get()) ?? []
    var d = (try? r2.get()) ?? []
    for i in d.indices { d[i].p = true }
    note("sure \(sure(t)) \(sure(d))")
    if t.isEmpty { return (lang, d) }
    if d.isEmpty { return (lang, t) }
    if sure(t) < 0.75 && d.count * 2 > t.count { return (lang, d) }
    // Line both up, and give each word its exact moment
    let a = t.map { norm($0.text) }, b = d.map { norm($0.text) }
    var best = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
    func near(_ i: Int, _ j: Int) -> Bool { t[i].s - 1.6 < d[j].e && d[j].s - 1.6 < t[i].e }
    for i in stride(from: a.count - 1, through: 0, by: -1) {
        for j in stride(from: b.count - 1, through: 0, by: -1) {
            best[i][j] = a[i] == b[j] && near(i, j) ? best[i + 1][j + 1] + 1 : max(best[i + 1][j], best[i][j + 1])
        }
    }
    var out = t, i = 0, j = 0
    while i < a.count && j < b.count {
        if a[i] == b[j] && near(i, j) && best[i][j] == best[i + 1][j + 1] + 1 { out[i].s = d[j].s; out[i].e = d[j].e; out[i].p = true; i += 1; j += 1 }
        else if best[i + 1][j] >= best[i][j + 1] { i += 1 } else { j += 1 }
    }
    // The rest stay between their exact neighbours
    for k in out.indices where out[k].p != true {
        let lo = out[..<k].last { $0.p == true }?.e ?? 0, hi = out[(k + 1)...].first { $0.p == true }?.s ?? .infinity
        if hi - lo > 0.04 { out[k].s = min(max(out[k].s, lo), hi - 0.04); out[k].e = max(out[k].s + 0.04, min(out[k].e, hi)) }
        let heard = d.contains { overlap(Span(s: $0.s, e: $0.e), Span(s: out[k].s, e: out[k].e)) > 0.1 }
        if !heard && out[k].c < 0.45 && norm(out[k].text).count <= 3 { out[k].f = true }
    }
    // Written twice, heard once: the one with no sound of its own was never said
    let echo = Set(out.indices.filter { k in
        out[k].p != true && out[k].e - out[k].s < 0.1 && [k - 1, k + 1].contains { out.indices.contains($0) && out[$0].p == true && norm(out[$0].text) == norm(out[k].text) }
    })
    var all = out.indices.filter { !echo.contains($0) }.map { out[$0] }
    // Written broken ("Soy.osal"): what dictation heard there ("soy colosal")
    for k in all.indices.reversed() {
        let bits = all[k].text.split(whereSeparator: { ".,;:".contains($0) }).map { $0.lowercased() }
        if bits.count < 2 || bits.contains(where: { $0.contains(where: \.isNumber) || ["com", "es", "net", "org", "io", "app", "dev", "ai", "www"].contains($0) }) { continue }
        let me = Span(s: all[k].s, e: all[k].e), there = d.filter { overlap(Span(s: $0.s, e: $0.e), me) > ($0.e - $0.s) * 0.5 }
        if there.isEmpty || there.map({ norm($0.text) }).joined() == norm(all[k].text) { continue }
        let end = all[k].text.reversed().prefix { ".,;:?!…".contains($0) }.reversed(), big = all[k].text.first!.isUppercase
        var new = there
        if big { new[0].text = new[0].text.prefix(1).uppercased() + new[0].text.dropFirst() }
        if let l = new.last, !".,;:?!…".contains(l.text.last!) { new[new.count - 1].text += String(end) }
        all.replaceSubrange(k...k, with: new)
    }
    // Really said, and only dictation wrote it: the transcriber tidies a stumble away ("hi, good… hi, good afternoon"),
    // and its sound would stay where nobody knows there's a word. Never sure, so it's marked as doubtful
    let L = Loudness(pcm)
    for w in d where w.e - w.s >= 0.12 {
        let long = w.e - w.s, me = Span(s: w.s, e: w.e)
        if all.contains(where: { overlap(Span(s: $0.s, e: $0.e), me) > long * 0.2 }) { continue }
        if L.islands.reduce(0, { $0 + overlap($1, me) }) < long * 0.6 { continue }
        var x = w; x.c = min(w.c, 0.39)
        all.insert(x, at: all.firstIndex { $0.s >= w.s } ?? all.count)
    }
    return (lang, all)
}
extension Result where Failure == Error {
    init(_ body: () async throws -> Success) async { do { self = .success(try await body()) } catch { self = .failure(error) } }
}

// MARK: the word that brings the face closer

/// The words of their shortcuts, told by the app so they're heard right: "topejo~|boom". ~: no dictionary has it, so it's known however it's written
struct Cue { var word: String; var loose: Bool }
let cues: [Cue] = (ProcessInfo.processInfo.environment["ROGER_CUES"] ?? "").split(separator: "|").map { c in Cue(word: norm(c.filter { $0 != "~" }), loose: c.contains("~")) }.filter { $0.word.count > 2 }
/// Let the Mac know they exist
func expect(_ analyzer: SpeechAnalyzer) async {
    if cues.isEmpty { return }
    let c = AnalysisContext(); c.contextualStrings[.general] = cues.flatMap { [$0.word, $0.word.prefix(1).uppercased() + $0.word.dropFirst()] }
    try? await analyzer.setContext(c)
}
func distance(_ a: String, _ b: String) -> Int {
    let x = Array(a), y = Array(b)
    var row = Array(0...y.count)
    for i in 0..<x.count {
        var next = [i + 1]
        for j in 0..<y.count { next.append(min(row[j + 1] + 1, next[j] + 1, row[j] + (x[i] == y[j] ? 0 : 1))) }
        row = next
    }
    return row[y.count]
}
/// Each of them, however it was written: whole ("Topexo") or in pieces ("tope jo", "to pejo")
func cued(_ words: [Word]) -> [Word] {
    var out = [Word](), i = 0
    next: while i < words.count {
        for cue in cues { for n in [1, 2, 3] where i + n <= words.count {
            let bits = words[i..<(i + n)].map { norm($0.text) }, t = bits.joined(), k = cue.word
            let same = t == k || (cue.loose && n == 1 && t.count >= 6 && t.hasPrefix(k.prefix(2)) && distance(t, k) <= 1)
                || (cue.loose && n == 2 && k.count >= 6 && bits[0] == String(k.prefix(4)) && bits[1] == String(k.dropFirst(3)))
            if !same || (n > 1 && zip(words[i..<(i + n - 1)], words[(i + 1)..<(i + n)]).contains { $1.s - $0.e > 0.35 }) { continue }
            var w = words[i]
            if n > 1 || t != k {
                let end = words[i + n - 1].text.reversed().prefix { ".,;:?!…".contains($0) }.reversed()
                w.text = (w.text.first!.isUppercase ? k.prefix(1).uppercased() + k.dropFirst() : k) + String(end)
            }
            w.e = words[i + n - 1].e; w.f = nil
            out.append(w); i += n
            continue next
        } }
        out.append(words[i]); i += 1
    }
    return out
}
