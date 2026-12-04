import Foundation
// The rules of a video's journey (App/Core/Journey.swift), on stories whose answer is known
@main struct JourneyCheck {
    static func main() {
        var bad: [String] = []
        func expect(_ name: String, _ j: Journey, record: Double = 0, active: Double = 0, active5: Double = 0, idle: Double = 0, wait: [String: Double] = [:]) {
            let got = [j.record, j.active, j.active5, j.idle], want = [record, active, active5, idle]
            if zip(got, want).contains(where: { abs($0 - $1) > 0.01 }) || j.wait != wait { bad.append("\(name): got record \(j.record) active \(j.active) active5 \(j.active5) idle \(j.idle) wait \(j.wait)") }
        }
        /// A second at a time, as the app's ticker gives them
        func run(_ steps: [(Double, Bool, Waiting?, Bool, Double)]) -> Journey {
            var j = Journey(); for (dt, rec, w, front, since) in steps { j.add(dt, recording: rec, waiting: w, front: front, sinceInput: since) }; return j
        }
        // Recording with the hands still: all of it is the person's
        expect("recording, no keyboard", run(Array(repeating: (1, true, nil, true, 400), count: 60)), record: 60)
        // A long render with nobody at the keyboard: waiting, never away
        expect("long render, no input", run(Array(repeating: (1, false, .export, false, 900), count: 300)), wait: ["export": 300])
        // Working, then gone for 10 minutes: 2 minutes still count as active (the threshold), 8 are away; at 5 minutes, 5 and 5
        var s: [(Double, Bool, Waiting?, Bool, Double)] = Array(repeating: (1, false, nil, true, 0), count: 30)
        for i in 0..<600 { s.append((1, false, nil, true, Double(i))) }
        expect("away 10 min", run(s), active: 30 + 120, active5: 30 + 300, idle: 600 - 120)
        // Another app in front: never the person's work on this video
        expect("app behind", run(Array(repeating: (1, false, nil, false, 0), count: 50)), idle: 50)
        // The Mac slept: the clock that stops while it sleeps hands over nothing for that time
        expect("slept", run([(10, false, nil, true, 0), (0, false, nil, true, 0), (5, false, nil, true, 3)]), active: 15, active5: 15)
        // Each wait in its place
        expect("waits", run([(20, false, .polish, true, 0), (3, false, .asks, true, 0), (7, false, .export, false, 0), (12, false, .making, true, 0)]), wait: ["polish": 20, "asks": 3, "export": 7, "making": 12])
        // Once told, nothing more is added (later exports aren't its journey)
        var told = run([(10, false, nil, true, 0)]); told.sent = true; told.add(30, recording: false, waiting: nil, front: true, sinceInput: 0)
        expect("after it's told", told, active: 10, active5: 10)
        // Kept and read back whole
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("journey-check-\(UUID())")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var k = run([(4, true, nil, true, 0), (6, false, .polish, true, 0)]); k.asksAfter = 2; k.save(dir)
        if Journey.of(dir) != k { bad.append("kept: read back different") }
        try? FileManager.default.removeItem(at: dir)
        print(bad.isEmpty ? "journey: ok" : bad.joined(separator: "\n") + "\njourney: FAILED")
        exit(bad.isEmpty ? 0 : 1)
    }
}
