import AppKit
import AVFoundation

// Where nobody said: Claude looks before it places. Roger draws each moment as it'll be,
// without the piece and with the zones marked, and asks in the video's own conversation; all of them in one question.
// What the person placed isn't asked. Without Claude, or if it can't answer, the app places them by their kind.

extension Studio {
    func placeFree(_ t: Take, _ edit: Edit, _ plan: Plan?, _ l: Look) async -> Plan? {
        guard let plan, AI.ready, edit.speech else { return plan }
        let (pieces, without) = unplaced(edit, plan, formatOf(l))
        if pieces.isEmpty { return plan }
        let scene = Scene(edit, without, l)
        var shots: [AI.Shot] = [], shown: [(n: Int, x: Unplaced)] = []
        for (n, x) in pieces.enumerated() {
            guard let i = await still(t, scene, edit, lookAt(x), zones: true), let s = AI.Shot(i) else { continue }
            shots.append(s); shown.append((n, x))
        }
        if shots.isEmpty { return plan }
        do {
            let text = try await AI.ask(placingAsk(shown, liked: likedLine(standard)), stage: "place", system: prompt("assembler") + Measure.lacksText, effort: "low", images: shots, seconds: 90, talk: AI.Talk(t.dir))
            guard let a = AI.read(text) else { throw Fail("unreadable answer") }
            #if DEBUG
            note("placed: \(a.json.upTo(600))")
            #endif
            return placed(plan, pieces, a)
        } catch is CancellationError { return plan } catch { Measure.problem("place", error); note("place: \(error.localizedDescription): the app places them"); return plan }
    }

    /// A moment of the result as it'll be seen, for Claude to look at. zones: the nine zones of the safe part marked
    func still(_ t: Take, _ s: Scene, _ edit: Edit, _ at: Double, zones: Bool) async -> CGImage? {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: t.file("original.mp4"))); gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 1280, height: 1280)
        guard let cam = try? await gen.image(at: CMTime(seconds: sourceTime(edit, at), preferredTimescale: 600)).image else { return nil }
        return drawnMoment(s, at, cam: cam, zones: zones) { id in
            let u = there(t.file("pic-\(id).png")) ? t.file("pic-\(id).png") : Home.picture(id)
            return NSImage(contentsOf: u)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
    }
}
