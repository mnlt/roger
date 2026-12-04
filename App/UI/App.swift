import AppKit
import SwiftUI

@main struct RogerApp {
    @MainActor static func main() {
        let app = NSApplication.shared, d = Delegate()
        app.delegate = d
        withExtendedLifetime(d) { app.run() }
    }
}
/// One click is enough, also when it comes from another app
final class Host<V: View>: NSHostingView<V> { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }
/// The video moves the window, and a key held is a key held
final class Window: NSWindow { override var canBecomeKey: Bool { true }; override var canBecomeMain: Bool { true } }

@MainActor final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private var window: Window!
    private let s = Studio.shared
    private var pressed: Date?, held = false, timer: Timer?, ratio = 0.0

    /// roger://bought: back from paying (Lemon Squeezy's button): what the account has now
    func application(_ app: NSApplication, open urls: [URL]) {
        if urls.contains(where: { $0.scheme?.hasPrefix("roger") == true }) { NSApp.activate(); Task { await Access.shared.load(); Access.shared.boughtBack() } }
    }
    /// Back to Roger (from paying, from the browser): what the account has, again
    func applicationDidBecomeActive(_ n: Notification) {
        if AI.brain == .roger { Task { let was = Access.shared.plan; await Access.shared.load(); if was == "free", Access.shared.paid { Access.shared.boughtBack() } } }
    }
    func applicationDidFinishLaunching(_ n: Notification) {
        menus()
        window = Window(contentRect: NSRect(x: 0, y: 0, width: 560, height: 700), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Roger"; window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden; window.isMovableByWindowBackground = false; window.isReleasedWhenClosed = false
        window.backgroundColor = NSColor(srgbRed: 14 / 255, green: 14 / 255, blue: 16 / 255, alpha: 1); window.appearance = NSAppearance(named: .darkAqua); window.collectionBehavior = [.fullScreenNone]; window.delegate = self
        let host = Host(rootView: Root()); host.sizingOptions = []
        window.contentView = host
        window.center()
        s.resized = { [weak self] f in self?.shape(f) }
        s.open()
        #if DEBUG
        // A check isn't theirs: it never takes the front, their clicks nor their keys
        if let f = ProcessInfo.processInfo.environment["ROGER_SCRIPT"] { window.ignoresMouseEvents = true; s.player.isMuted = true; NSApp.setActivationPolicy(.accessory); if ProcessInfo.processInfo.environment["ROGER_CLEAN"] == nil { window.title = "Roger · test"; window.titleVisibility = .visible }; window.orderBack(nil); script(f); return }
        #endif
        window.makeKeyAndOrderFront(nil); NSApp.activate()
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] e in self.map { $0.key(e) ? nil : e } ?? e }
    }
    #if DEBUG
    /// A check: what's in ROGER_SCRIPT, done one line after another as a person would (say …, export, undo, record, stop, menu, tray, shot)
    private func script(_ file: String) {
        Task {
            @MainActor func settle() async { try? await Task.sleep(for: .milliseconds(700)); while s.busy != nil || s.exporting || s.state == .working { try? await Task.sleep(for: .milliseconds(100)) }; try? await Task.sleep(for: .milliseconds(300)) }
            print("window \(window.windowNumber)"); fflush(stdout)
            for l in (try? String(contentsOfFile: file, encoding: .utf8))?.components(separatedBy: "\n") ?? [] where !l.isEmpty {
                await settle()
                let p = l.split(separator: " ", maxSplits: 1).map(String.init), rest = p.count > 1 ? p[1] : "", from = Date()
                switch p[0] {
                case "say": let h = Studio.Holding(s.state, s.take?.id), t = s.here; h.here = s.take?.edit.words.first { $0.s <= t && t < $0.e }?.n ?? s.take?.edit.words.first?.n; s.understand(rest, h)
                case "place": let z = Date(); s.captions(Obj([("place", .str(rest))]), "Captions"); print(String(format: "place %@ after %.1f ms", s.captions.s("place"), -z.timeIntervalSinceNow * 1000))
                case "import": s.importVideo(URL(fileURLWithPath: rest))
                // Which Claude answers, and as whom: brain code|key|roger · key <their key> · device (this Mac's account) · account
                case "brain": AI.forced = rest; await Access.shared.load(); print("brain", AI.brain)
                case "key": AI.key = rest.isEmpty ? nil : rest; print("key", AI.key == nil ? "none" : "set")
                case "device": do { _ = try await Account.ensure(); await Access.shared.load(); print("device", Access.shared.mine?.json ?? "-") } catch { print("device:", error.localizedDescription) }
                // The welcome's way in: access key|start [the key typed]
                case "access": let q = rest.split(separator: " ", maxSplits: 1).map(String.init); let a = Access.shared
                    a.step = q.first == "key" ? .key : q.first == "license" ? .license : .start; if q.count > 1 { a.key = q[1] }
                case "account": do { print("account", try await Account.status().json) } catch { print("account:", error.localizedDescription) }
                case "library": s.libraryOpen.toggle()
                case "open": if let l = s.library, let i = Int(rest), l.indices.contains(i) { s.openTake(l[i]) }
                case "remove": if let l = s.library, let i = Int(rest), l.indices.contains(i) { s.removeTake(l[i]) }
                case "rename": if let l = s.library, let i = Int(rest), l.indices.contains(i) { s.rename(l[i]) }
                case "write": s.draft = rest
                case "click": let q = rest.split(separator: " ").compactMap { Double($0) }
                    for k in [NSEvent.EventType.mouseMoved, .leftMouseDown, .leftMouseUp] { window.sendEvent(NSEvent.mouseEvent(with: k, location: NSPoint(x: q[0], y: window.frame.height - q[1]), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: k == .mouseMoved ? 0 : 1, pressure: 1)!); try? await Task.sleep(for: .milliseconds(80)) }
                case "cmdz": print("cmd-z taken", NSApp.mainMenu?.performKeyEquivalent(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6)!) ?? false)
                case "titles": print(s.library?.map(\.title) ?? [], "renaming", s.renaming ?? "-", "open", s.libraryOpen)
                case "tip": Tips.shared.known[rest]?(); print("tip", Tips.shared.now?.text ?? "-", Tips.shared.now?.frame ?? .zero)
                case "act": s.told?.then?()
                case "shortcuts": s.shortcutsOpen.toggle()
                case "export": s.export()
                case "making": s.openMaking(); print("making", s.makingAvailable)
                case "makingshare": s.shareMaking(NSApp.windows.first { $0.isVisible }?.contentView); print("share", s.makingSharer != nil)
                case "makingstate": print("making state", s.making)
                case "language": s.languageOpen = true
                // Asked holding Space, with a sound of its own: voice <file>|<what was said>
                case "voice": let q = rest.components(separatedBy: "|"); if let t = s.take, q.count == 2 { let d = t.file("asked"); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); let to = d.appendingPathComponent(Measure.fresh() + ".aiff"); try? FileManager.default.copyItem(at: URL(fileURLWithPath: q[0]), to: to); let h = Studio.Holding(.result, t.id); h.ear.keep = to; s.understand(q[1], h) }
                case "ask": s.askOpen = true
                case "pmf": s.pmfOpen = true
                // What the line looks like while listening (with what's been heard so far) and while working: for screenshots
                case "hearing": let h = Studio.Holding(s.state, s.take?.id); h.open = true; h.text = rest; s.holding = h; s.level = 0.5; s.tick += 1
                case "busy": s.busy = rest.isEmpty ? nil : Studio.Busy(rest)
                case "retry": s.retry()
                case "thatroger": s.rogerThat = Date().addingTimeInterval(30); s.tick += 1
                case "letgo": if let h = s.holding { h.ended = true; s.tick += 1 } else { s.holding = nil }
                case "nohold": s.holding = nil; s.rogerThat = .distantPast; s.tick += 1
                case "tell": s.tell("checkmark", rest, act: "Undo", ms: 0) {}
                case "undo": s.undo()
                case "record": s.record()
                case "stop": s.stop()
                case "pause": s.pause()
                case "more": s.more()
                case "again": s.again()
                case "menu": s.menuOpen.toggle()
                case "tray": s.trayOpen.toggle()
                case "color": s.picking = rest
                case "seek": s.seek(Double(rest) ?? 0)
                case "toggle": s.toggle()
                case "drag":   // along the timeline, as a hand does: from and to, of 1
                    let q = rest.split(separator: " ").compactMap { Double($0) }, w = window.frame.width, was = window.frame
                    @MainActor func at(_ f: Double, _ k: NSEvent.EventType) { let e = NSEvent.mouseEvent(with: k, location: NSPoint(x: 16 + (w - 32) * f, y: s.format.wide ? 13 : 18), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!; window.sendEvent(e) }
                    at(q[0], .leftMouseDown); for i in 1...10 { try? await Task.sleep(for: .milliseconds(30)); at(q[0] + (q[1] - q[0]) * Double(i) / 10, .leftMouseDragged) }; at(q[1], .leftMouseUp)
                    try? await Task.sleep(for: .milliseconds(400))
                    print("window moved: \(was != window.frame), at \(s.now) of \(s.long)")
                case "wait": try? await Task.sleep(for: .seconds(Double(rest) ?? 1))
                case "add": s.add(rest.components(separatedBy: "|").map { URL(fileURLWithPath: $0) })
                case "start": s.start()
                case "usage": s.usageOpen.toggle()
                case "notice": if let n = Notices.shared.now { rest == "read" ? Notices.shared.tapped(n) : rest == "act" ? Notices.shared.act(n) : rest == "close" ? Notices.shared.close(n) : (); print("notice", n.line, "reading", Notices.shared.reading?.id ?? "-") } else { print("no notice") }
                case "update": Notices.shared.pretend(rest)
                case "feedback": s.feedback("feedback", rest)
                case "send": s.sendWriting()
                case "tips": print(s.allTips.joined(separator: "\n"))
                case "prize": let q = rest.split(separator: "|").map(String.init); s.tell(q[0], q[1], ms: 0)
                case "quit": NSApp.terminate(nil)
                case "share": Measure.on = rest == "on"
                case "hang": Thread.sleep(forTimeInterval: Double(rest) ?? 6)
                case "playing": print("playing", s.playing, "at", s.now)
                case "cost": let m = Meter.now; print(String(format: "cost $%.4f in %d out %d", m.d, m.i, m.o))
                default: break
                }
                if p[0] != "wait" { await settle() }
                print(String(format: "%@  [%.1fs] → %@ · line: %@ · words %d out %.2f net %@ msg %@", l, -from.timeIntervalSinceNow, "\(s.state)", s.line?.text ?? "-", s.take?.edit.words.count ?? 0, s.take?.edit.out ?? 0, s.look.net, s.message?.title ?? "-")); fflush(stdout)
            }
            print("done"); fflush(stdout)
        }
    }
    #endif
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
        guard s.state == .recording else { s.quit(); return .terminateNow }
        // What's recorded is closed properly first
        s.stop()
        Task { for _ in 0..<60 { try? await Task.sleep(for: .milliseconds(100)); if s.session == nil { break } }; s.quit(); NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
    func applicationDidResignActive(_ n: Notification) { letGo() }   // they went to another app with Space down: the microphone doesn't stay open
    private func letGo() { timer?.invalidate(); if pressed != nil, held { s.release(off: true) }; pressed = nil }

    /// The window takes the shape of the video, about as big as it was
    private func shape(_ f: Format) {
        let r = f.w / f.h
        guard abs(r - ratio) > 0.001 else { return }
        ratio = r
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900), was = window.frame
        var w = max(r > 1 ? 720 : 400, (was.width * was.height * r).squareRoot())
        w = min(w, screen.width * 0.92, screen.height * 0.92 * r).rounded()
        let h = (w / r).rounded()
        window.contentAspectRatio = NSSize(width: r, height: 1)
        window.contentMinSize = NSSize(width: r > 1 ? 640 : 360, height: (r > 1 ? 640 : 360) / r)
        var o = NSRect(x: was.midX - w / 2, y: was.midY - h / 2, width: w, height: h)
        o.origin.x = o.minX.within(screen.minX, max(screen.minX, screen.maxX - w)); o.origin.y = o.minY.within(screen.minY, max(screen.minY, screen.maxY - h))
        window.setFrame(o, display: true, animate: window.isVisible)
    }
    /// true: it's been used
    private func key(_ e: NSEvent) -> Bool {
        guard e.window === window, !(window.firstResponder is NSText) else { return false }
        let mods = e.modifierFlags.intersection([.command, .control, .option])
        if e.keyCode == 49, mods.isEmpty || (e.type == .keyUp && pressed != nil) {
            if e.type == .keyDown {
                if e.isARepeat || pressed != nil { return true }
                pressed = Date(); held = false
                timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.held = true; self?.s.hold() } }
            } else if pressed != nil {
                timer?.invalidate(); pressed = nil
                if held { s.release() } else { s.tap() }
            }
            return true
        }
        guard e.type == .keyDown, mods.isEmpty else { return false }
        if s.welcome, e.keyCode == 36 { s.start(); return true }
        switch e.keyCode {
        case 36, 76 where s.state == .recording: if s.state == .recording { s.stop(); return true }; return false
        case 53: s.escape(); return true
        case 123, 124: guard s.canSeek else { return false }; s.seek(s.now + (e.keyCode == 123 ? -5 : 5)); return true
        default: return false
        }
    }
    private func menus() {
        let bar = NSMenu()
        func menu(_ t: String, _ items: [NSMenuItem]) { let m = NSMenu(title: t); items.forEach(m.addItem); let i = NSMenuItem(); i.submenu = m; bar.addItem(i) }
        func item(_ t: String, _ a: Selector, _ k: String, _ target: AnyObject? = nil) -> NSMenuItem { let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.target = target; return i }
        menu("Roger", [item("About Roger", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""), .separator(), item("Usage…", #selector(usage), ",", self), item("Check for Updates…", #selector(updates), "", self), item("Send Feedback…", #selector(feedback), "", self), .separator(), item("Hide Roger", #selector(NSApplication.hide(_:)), "h"), item("Quit Roger", #selector(NSApplication.terminate(_:)), "q")])
        menu("File", [item("New Video", #selector(new), "n", self), item("Open…", #selector(library), "o", self), item("Import Video…", #selector(importVideo), "i", self), item("Gallery…", #selector(gallery), "g", self), item("Add Images…", #selector(images), "I", self), item("Export", #selector(export), "e", self), item("Shortcuts", #selector(shortcuts), "k", self), .separator(), item("Close", #selector(NSWindow.performClose(_:)), "w")])
        menu("Edit", [item("Undo", #selector(undo), "z", self), .separator(), item("Cut", #selector(NSText.cut(_:)), "x"), item("Copy", #selector(NSText.copy(_:)), "c"), item("Paste", #selector(NSText.paste(_:)), "v"), item("Select All", #selector(NSText.selectAll(_:)), "a")])
        menu("Window", [item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")])
        NSApp.mainMenu = bar
    }
    func validateMenuItem(_ i: NSMenuItem) -> Bool {
        if s.welcome, [#selector(export), #selector(new), #selector(undo), #selector(images), #selector(importVideo), #selector(gallery), #selector(shortcuts), #selector(library), #selector(usage)].contains(i.action) { return false }
        // A card of ours is closed before anything else opens
        if s.writing != nil || Notices.shared.reading != nil, [#selector(export), #selector(new), #selector(images), #selector(gallery), #selector(importVideo), #selector(shortcuts), #selector(library), #selector(usage), #selector(feedback), #selector(updates)].contains(i.action) { return false }
        switch i.action {
        case #selector(export): return s.state == .result && s.busy == nil && !s.exporting
        case #selector(new): return s.state == .result || s.adding
        case #selector(undo): return s.state == .result || s.state == .camera
        case #selector(importVideo), #selector(gallery), #selector(shortcuts), #selector(library), #selector(usage): return (s.state == .result || s.state == .camera) && s.busy == nil && !s.exporting && s.message == nil
        case #selector(updates): return Updates.shared.can
        case #selector(feedback): return !s.welcome && (s.state == .result || s.state == .camera) && s.busy == nil && !s.exporting && s.message == nil
        case #selector(images): return s.state == .result || s.state == .camera
        default: return true
        }
    }
    @objc private func updates() { Updates.shared.check() }
    @objc private func feedback() { if s.writing == nil { s.feedback() } }
    @objc private func usage() { s.usageOpen.toggle() }
    @objc private func new() { s.menuOpen = false; s.again() }
    @objc private func importVideo() { s.menuOpen = false; s.pickVideo() }
    @objc private func library() { s.libraryOpen.toggle() }
    @objc private func shortcuts() { s.shortcutsOpen.toggle() }
    @objc private func gallery() { s.trayOpen.toggle() }
    @objc private func images() { s.pick() }
    @objc private func export() { s.export() }
    @objc private func undo() { if let t = window.firstResponder as? NSText { t.undoManager?.undo() } else { s.undo() } }
}
