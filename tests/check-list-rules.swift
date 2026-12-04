import Foundation
// A list's rules on a made-up take whose answer is known: the 27 Nov video ("macaroni, spaghetti and broccoli", with the
// sentence about broccoli copied to the start by the hook). Each point with the word that names it, in the order said,
// never in the copy; gone 1.5 s after the last is named unless asked to stay; each point on its own background.
@main struct ListRules {
    static func main() {
        var bad: [String] = []
        // Heard: "the first one is macaroni, the second spaghetti and the third one is broccoli because honestly broccoli is the very tastiest one okay next"
        let said = "the first one is macaroni the second spaghetti and the third one is broccoli because honestly broccoli is the very tastiest one okay next".split(separator: " ").map(String.init)
        let heard = said.enumerated().map { i, t in Word(text: t, s: Double(i) * 0.5 + 2, e: Double(i) * 0.5 + 2.4, c: 1) }
        // Words: 4 macaroni, 7 spaghetti, 13 broccoli (its name), 16…21 "broccoli is the very tastiest one", 23 next.
        // The video: the copy of 16…21 first, then everything
        var words: [Word] = [], at = 0.0
        for i in Array(16...21) + Array(0..<said.count) { var w = heard[i]; w.n = i; w.s = at; w.e = at + 0.4; at += 0.5; words.append(w) }
        let edit = Edit(language: "en", duration: 20, out: at, fillers: 0, silences: 0, repeats: 0, segments: [Span(s: 0, e: at)], words: words, heard: heard, speech: true)
        // As Claude gave it that day: the third point a wide stretch, through the sentence that was copied
        var plan = Plan()
        plan.kind = said.map { _ in "" }
        plan.lists = [PointList(items: [Point(from: 0, to: 4, text: "Macaroni"), Point(from: 5, to: 7, text: "Spaghetti"), Point(from: 8, to: 22, text: "Broccoli")])]
        func time(_ n: Int) -> Double { words.filter { $0.n == n }.map(\.s).max()! }   // its telling, not the copy (the copy comes first)
        let l = listTimes(edit, plan)
        if l.count != 1 { bad.append("one list, got \(l.count)") }
        else {
            let x = l[0]
            if x.items.map(\.text) != ["Macaroni", "Spaghetti", "Broccoli"] { bad.append("order: \(x.items.map(\.text))") }
            if abs(x.items[0].t - time(4)) > 0.01 { bad.append("macaroni at its word (\(time(4))), got \(x.items[0].t)") }
            if abs(x.items[2].t - time(13)) > 0.01 { bad.append("broccoli at its naming word, not the copy nor where its stretch starts (\(time(13))), got \(x.items[2].t)") }
            if x.s < time(4) - 0.01 { bad.append("the list came in before it was said (\(x.s))") }
            let gone = words.first { $0.n == 13 && $0.s == time(13) }!.e + LIST_AFTER
            if abs(x.e - gone) > 0.01 || x.stays { bad.append("gone \(LIST_AFTER) s after the last is named (\(gone)), got \(x.e)") }
        }
        // Asked to stay: to the end
        var kept = plan; kept.lists[0].until = -1
        if let x = listTimes(edit, kept).first, !x.stays { bad.append("asked to stay, it went at \(x.e)") }
        // Asked to go at a word ("until I say next")
        var until = plan; until.lists[0].until = 23
        if let x = listTimes(edit, until).first, abs(x.e - (time(23) - MOVE)) > 0.01 { bad.append("gone at the word asked, got \(x.e)") }
        // Seen: each point on its own background, none touching the next, and no box around them all
        var tall = Look(); tall.net = "tiktok"   // as that video: there is room for them one under another
        let s = Scene(edit, plan, tall)
        let drawn = s.sprites.filter { $0.id.hasPrefix("list") }
        if drawn.isEmpty { bad.append("the list isn't drawn") }
        if drawn.contains(where: { $0.id.hasSuffix("p") || $0.id.contains("p-") }) { bad.append("a box around them all, by default") }
        if let art = s.keys.flatMap({ $0.arts.values }).first(where: { $0.items.count == 3 && !$0.one && !$0.across }) {
            if !art.chips { bad.append("the points without their own background") }
            let (_, py) = chipPads(art.size)
            for i in art.items.indices.dropLast() {
                let bottom = art.items[i].y + Double(art.items[i].rows.count) * art.line + py, top = art.items[i + 1].y - py
                if bottom > top + 0.5 { bad.append("point \(i + 1)'s background overlaps the next") }
            }
        } else { bad.append("no layout with the three points: " + s.keys.flatMap { $0.arts.values }.filter { !$0.items.isEmpty }.map { "\($0.items.count) one \($0.one) across \($0.across) chips \($0.chips)" }.joined(separator: "; ")) }
        print(bad.isEmpty ? "lists: ok" : bad.joined(separator: "\n") + "\nlists: FAILED")
        exit(bad.isEmpty ? 0 : 1)
    }
}
