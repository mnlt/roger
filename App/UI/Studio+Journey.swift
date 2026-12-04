import AppKit
import CoreGraphics

// A video's journey: where each second went from the start of its recording to its first export (App/Core/Journey.swift
// has the rules). Counted a second at a time with a clock that stops while the Mac
// sleeps; kept beside the video as it goes; told once, at its first export (the "journey" event)
extension Studio {
    /// The video the seconds go to now: the one being recorded, polished, or open
    var journeyId: String? {
        if state == .recording, let s = session { return s.onto?.id ?? s.id }
        if state == .working || state == .result { return polishing ?? take?.id }
        return nil
    }
    /// What Roger is doing now that the person waits for (nothing done behind, from the menu, counts)
    var waitingFor: Waiting? {
        if state == .working { return .polish }
        if exporting { return .export }
        if let b = busy, !b.quiet { return .asks }
        if makingOpen, case .working = making { return .making }
        return nil
    }

    func startJourneys() {
        Task { @MainActor in
            let clock = SuspendingClock()
            var last = clock.now
            while true {
                try? await clock.sleep(for: .seconds(1))
                let now = clock.now, d = now - last; last = now
                tickJourney(Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18)
            }
        }
    }
    private func tickJourney(_ dt: Double) {
        guard let id = journeyId else { return }
        if journeyNow?.id != id { journeyNow.map { $0.j.save(Take.dir($0.id)) }; journeyNow = (id, Journey.of(Take.dir(id))) }
        // Only how long since the last key or click: never which
        let since = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        // Talking to Roger is work, whatever the keyboard does
        journeyNow?.j.add(dt, recording: state == .recording && session?.paused != true, waiting: waitingFor, front: NSApp.isActive, sinceInput: holding != nil ? 0 : since)
        journeyTicks += 1
        if journeyTicks % 10 == 0, let n = journeyNow, FM.fileExists(atPath: Take.dir(n.id).path) { n.j.save(Take.dir(n.id)) }
    }
    /// An order given after recording: one more for its video
    func journeyAsked(_ take: String?, _ when: String) {
        guard when != "recording", let id = take ?? journeyId else { return }
        if journeyNow?.id == id { journeyNow?.j.asksAfter += 1 } else { var j = Journey.of(Take.dir(id)); j.asksAfter += 1; j.save(Take.dir(id)) }
    }
    /// Its first export: its journey, told once. Its number among this Mac's videos, so the server can see if the
    /// person gets faster with each one
    func journeyExported(_ t: Take) {
        var j = journeyNow?.id == t.id ? journeyNow!.j : Journey.of(t.dir)
        guard !j.sent else { return }
        let nth = Measure.nextJourney()
        func s(_ x: Double) -> Int { max(0, min(604_800, Int(x.rounded()))) }
        Measure.track("journey", ["take_id": Measure.id(t.id), "nth": nth, "s_record": s(j.record), "s_active": s(j.active), "s_active5": s(j.active5), "s_idle": s(j.idle),
            "s_wait": s(j.waited), "s_wait_polish": s(j.wait["polish"] ?? 0), "s_wait_asks": s(j.wait["asks"] ?? 0), "s_wait_export": s(j.wait["export"] ?? 0), "s_wait_making": s(j.wait["making"] ?? 0),
            "s_final": s(t.edit.out), "asks_recording": max(0, min(10_000, t.plan?.asides ?? 0)), "asks_after": max(0, min(10_000, j.asksAfter)), "undone": max(0, min(10_000, Done.of(t.dir).undone))])
        j.sent = true; j.save(t.dir)
        if journeyNow?.id == t.id { journeyNow?.j = j }
    }
}
