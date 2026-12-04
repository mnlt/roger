import Foundation

// A video's journey, from the moment its recording starts until it's first exported: where each second went.
// Every second is exactly one of:
//   record  the camera and mic are on (the person's work, whatever the keyboard does)
//   wait    Roger is working (polishing, answering an order, exporting, making the making of): whether or not
//           anyone touches anything, as the app's state says, never input (a long render isn't "away")
//   active  Roger isn't working, the app is in front and there was input in the last 2 minutes
//   idle    the rest. A sleeping Mac isn't counted at all (SuspendingClock stops while it sleeps)
// 2 minutes: time trackers use 2–15 (RescueTime 5, WakaTime 15); active5 (5 minutes) is kept beside it, to see
// how much the threshold decides.

let ACTIVE_AFTER = 120.0, ACTIVE5_AFTER = 300.0

/// What Roger is doing, as the app knows it
enum Waiting: String, Codable, CaseIterable { case polish, asks, export, making }

/// The seconds of one video, kept beside it (journey.json) so a quit or a crash loses nothing
struct Journey: Codable, Equatable {
    var record = 0.0, active = 0.0, active5 = 0.0, idle = 0.0
    var wait: [String: Double] = [:]
    /// Orders given after recording, and whether it has been told (once: at its first export)
    var asksAfter = 0, sent = false
    var waited: Double { wait.values.reduce(0, +) }

    /// dt seconds just went by like this
    mutating func add(_ dt: Double, recording: Bool, waiting: Waiting?, front: Bool, sinceInput: Double) {
        guard dt > 0, !sent else { return }
        if recording { record += dt; return }
        if let w = waiting { wait[w.rawValue, default: 0] += dt; return }
        if front && sinceInput < ACTIVE_AFTER { active += dt } else { idle += dt }
        if front && sinceInput < ACTIVE5_AFTER { active5 += dt }
    }

    static func of(_ dir: URL) -> Journey { (try? Data(contentsOf: dir.appendingPathComponent("journey.json"))).flatMap { try? JSONDecoder().decode(Journey.self, from: $0) } ?? Journey() }
    func save(_ dir: URL) { if let d = try? JSONEncoder().encode(self) { try? d.write(to: dir.appendingPathComponent("journey.json"), options: .atomic) } }
}
