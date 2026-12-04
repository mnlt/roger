import AppKit
import AVFoundation
// What a finished take looks like at some moments, drawn as Claude sees it: moments <take dir> <out.png> <t>…  (side by side)
@main struct Moments {
    static func main() async throws {
        let a = CommandLine.arguments, take = URL(fileURLWithPath: a[1])
        let edit = try JSONDecoder().decode(Edit.self, from: Data(contentsOf: take.appendingPathComponent("edit.json")))
        let plan = Plan(j: try J.parse(String(contentsOf: take.appendingPathComponent("plan.json"), encoding: .utf8)))
        let look = (try? JSONDecoder().decode(Look.self, from: Data(contentsOf: take.appendingPathComponent("look.json")))) ?? Look()
        let s = Scene(edit, plan, look), gen = AVAssetImageGenerator(asset: AVURLAsset(url: take.appendingPathComponent("original.mp4")))
        gen.appliesPreferredTrackTransform = true; gen.maximumSize = CGSize(width: 1280, height: 1280)
        var shots: [CGImage] = []
        // No moments given: just after each thing comes in
        let F = formatOf(look), fp = plan, lists = listTimes(edit, fp)
        var times = a.dropFirst(3).compactMap(Double.init)
        if times.isEmpty {
            let all = (changeTimes(edit, fp, lists).filter { ["image", "text", "camera"].contains(kindOf($0.c.piece)) }.map { $0.t + 0.5 } + lists.map { ($0.s + $0.e) / 2 }).sorted()
            for t in all where !times.contains(where: { abs($0 - t) < 0.8 }) && t < edit.out { times.append(tenth(t, 1)) }
            times = Array(times.prefix(10))
        }
        for x in times {
            let cam = try await gen.image(at: CMTime(seconds: sourceTime(edit, x), preferredTimescale: 600)).image
            if let i = drawnMoment(s, x, cam: cam, zones: false, k: 0.4, picture: { id in NSImage(contentsOf: take.appendingPathComponent("pic-\(id).png"))?.cgImage(forProposedRect: nil, context: nil, hints: nil) }) { shots.append(i) }
        }
        guard let first = shots.first else { return }
        let w = Double(first.width), h = Double(first.height)
        let sheet = canvas((w + 12) * Double(shots.count), h + 40) { c in
            c.setFillColor(CGColor(gray: 0.08, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: (w + 12) * Double(shots.count), height: h + 40))
            for (i, x) in shots.enumerated() {
                c.drawUp(x, CGRect(x: Double(i) * (w + 12), y: 40, width: w, height: h))
                c.put(String(format: "%.1f s", times[i]), BOLD, 26, Double(i) * (w + 12) + 6, 26, CGColor(red: 1, green: 0.85, blue: 0, alpha: 1))
            }
        }
        if let sheet, let d = pngData(sheet) { try d.write(to: URL(fileURLWithPath: a[2])) }
    }
}
