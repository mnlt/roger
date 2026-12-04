import AppKit
import Sparkle

/// What we say to them, next to the lifebuoy: one line, one at a time; the whole of it in a card
struct Notice: Equatable, Identifiable { var id: String; var line: String; var title = "", body = "", action = "none", label = "", url = "" }

@MainActor @Observable final class Notices {
    static let shared = Notices()
    private var all: [Notice] = []
    /// A new version, here already: it goes in on quitting, or now
    private(set) var ready: (version: String, install: () -> Void)?
    private var later = false
    private(set) var reading: Notice?
    @ObservationIgnored private var seen = Set<String>()
    @ObservationIgnored private var asked = Date.distantPast
    var now: Notice? {
        if let r = ready, !later { return Notice(id: "update", line: "Roger \(r.version) is ready", action: "update", label: "Update") }
        let closed = Studio.shared.kept.closed ?? []
        return all.first { !closed.contains($0.id) }
    }
    func start() {
        Task { while true { ask(); try? await Task.sleep(for: .seconds(3 * 3600)) } }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { if -self.asked.timeIntervalSinceNow > 3600 { self.ask() } } }
        Updates.shared.start()
    }
    private func ask() {
        asked = Date()
        #if DEBUG
        if let v = ProcessInfo.processInfo.environment["ROGER_UPDATE"], ready == nil { pretend(v) }
        if let f = ProcessInfo.processInfo.environment["ROGER_NOTICES"], let d = try? Data(contentsOf: URL(fileURLWithPath: f)), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { take(j); return }
        #endif
        // Who doesn't share is told only what's for everybody
        var b: [String: Any] = ["app_version": Measure.version]
        if Measure.on { b["install_id"] = Measure.install }
        Measure.post("messages", b) { code, j in if code == 200 { nonisolated(unsafe) let j = j; DispatchQueue.main.async { MainActor.assumeIsolated { self.take(j) } } } }
    }
    private func take(_ j: [String: Any]) {
        all = (j["messages"] as? [[String: Any]] ?? []).compactMap { m in
            func t(_ k: String, _ n: Int) -> String { (m[k] as? String ?? "").trimmed.upTo(n) }
            let n = Notice(id: t("id", 40), line: t("line", 90).sub("\\s+", " "), title: t("title", 80), body: t("body", 2000), action: t("action", 12), label: t("label", 16), url: t("url", 500))
            return n.id.isEmpty || n.line.isEmpty || (n.action == "url" && !n.url.hasPrefix("https://")) ? nil : n
        }
    }
    func shown(_ n: Notice) { if seen.insert(n.id).inserted { tell(n, "shown") } }
    private func tell(_ n: Notice, _ did: String) { n.id == "update" ? (did == "shown" ? Measure.track("update", ["did": "ready"]) : ()) : Measure.track("message", ["id": n.id, "did": did]) }
    /// Clicked: what it has to say, whole, in its card (a line cut short too); a new version with nothing more to say, updated
    func tapped(_ n: Notice) { if n.body.isEmpty, n.title.isEmpty, n.action != "none" { act(n) } else { reading = n; tell(n, "read"); Studio.shared.hush() } }
    /// Read: it's been said
    func endReading() { if let r = reading { reading = nil; close(r, quiet: true); Studio.shared.unhush() } }
    func close(_ n: Notice, quiet: Bool = false) {
        if !quiet { tell(n, "closed") }
        if n.id == "update" { later = true } else { Studio.shared.kept.closed = Array(((Studio.shared.kept.closed ?? []) + [n.id]).suffix(200)) }
    }
    func act(_ n: Notice) {
        tell(n, "acted")
        let s = Studio.shared
        if reading != nil { endReading() }
        if n.action != "update" { close(n, quiet: true) }
        switch n.action {
        case "update": if let r = ready { Measure.track("update", ["did": "now", "to": r.version]); Measure.send(); r.install() } else { Updates.shared.check() }
        case "url": if let u = URL(string: n.url), u.scheme == "https" { NSWorkspace.shared.open(u) }
        case "record": s.again()
        case "shortcuts": s.shortcutsOpen = true
        case "feedback": s.feedback()
        default: break
        }
    }
    fileprivate func new(_ v: String, _ install: @escaping () -> Void) { ready = (v, install); later = false }
    #if DEBUG
    func pretend(_ v: String) { new(v) { print("update asked") } }
    #endif
}
/// New versions, by themselves: looked for, brought and checked (our key's signature and Apple's) behind; put in place when Roger is quit
final class Updates: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    static let shared = Updates()
    private var c: SPUStandardUpdaterController?
    /// Only what others have: a build of ours never takes another's place by itself
    func start() {
        #if DEBUG
        let go = ProcessInfo.processInfo.environment["ROGER_FEED"] != nil   // a check, against a feed of its own
        #else
        let go = Measure.channel == "release" && !Measure.test
        #endif
        guard c == nil, go else { return }
        c = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
    }
    func check() { c?.checkForUpdates(nil) }
    var can: Bool { c != nil }
    #if DEBUG
    func feedURLString(for updater: SPUUpdater) -> String? { ProcessInfo.processInfo.environment["ROGER_FEED"] }
    #endif
    func updater(_ u: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock go: @escaping () -> Void) -> Bool {
        let v = item.displayVersionString
        DispatchQueue.main.async { MainActor.assumeIsolated { Notices.shared.new(v, go) } }
        return true
    }
    func updater(_ u: SPUUpdater, didAbortWithError e: Error) {
        let n = e as NSError
        // 1001: there's none newer. No internet isn't a failure of ours
        if n.code == 1001 || n.domain == NSURLErrorDomain || (n.userInfo[NSUnderlyingErrorKey] as? NSError)?.domain == NSURLErrorDomain { return }
        note("update: \(e.localizedDescription)"); Measure.track("update", ["did": "failed"]); Measure.problem("update", e)
    }
    var supportsGentleScheduledUpdateReminders: Bool { true }
    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool { false }
}
