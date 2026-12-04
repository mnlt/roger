import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

// Dark blurred glass floating over the video.

extension Color {
    static let onGlass = Color.white.opacity(0.95), quiet = Color.white.opacity(0.7), glassButton = Color.white.opacity(0.16), rec = Color(red: 1, green: 59 / 255, blue: 48 / 255), solid = Color(red: 32 / 255, green: 32 / 255, blue: 35 / 255)
    init(hex: String) { self.init(cgColor: rgb(hex)) }
}
extension Color { /// What someone new is shown to do: to be read, and done
    static let learn = Color(red: 216 / 255, green: 232 / 255, blue: 148 / 255) }
extension Animation { static let soft = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.22) }
/// How things come and go, the same everywhere: they come with a quick spring (rising a little), they go faster, fading.
/// With Reduce Motion, only fading
@MainActor enum Moves {
    static var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static let come = Animation.spring(response: 0.3, dampingFraction: 1), go = Animation.easeIn(duration: 0.2)
    static let cardCome = Animation.spring(response: 0.35, dampingFraction: 0.9), cardGo = Animation.easeIn(duration: 0.22)
}
extension AnyTransition {
    /// A line, a pill: up from 8 below
    @MainActor static var rise: AnyTransition { .asymmetric(insertion: (Moves.still ? AnyTransition.opacity : AnyTransition.opacity.combined(with: .offset(y: 8))).animation(Moves.come), removal: AnyTransition.opacity.animation(Moves.go)) }
    /// From above (what hangs from the top)
    @MainActor static var drop: AnyTransition { .asymmetric(insertion: (Moves.still ? AnyTransition.opacity : AnyTransition.opacity.combined(with: .offset(y: -8))).animation(Moves.come), removal: AnyTransition.opacity.animation(Moves.go)) }
    /// A card: grows a little into place
    @MainActor static func card(_ anchor: UnitPoint = .center) -> AnyTransition { .asymmetric(insertion: (Moves.still ? AnyTransition.opacity : AnyTransition.opacity.combined(with: .scale(scale: 0.97, anchor: anchor))).animation(Moves.cardCome), removal: AnyTransition.opacity.animation(Moves.cardGo)) }
}
struct Glass<S: InsettableShape>: ViewModifier { let shape: S; var opaque = false
    func body(content: Content) -> some View {
        content.foregroundStyle(Color.onGlass)
            .background { if opaque { shape.fill(Color.solid) } else { shape.fill(.ultraThinMaterial).overlay(shape.fill(Color(red: 22 / 255, green: 22 / 255, blue: 24 / 255).opacity(0.55))) } }
            .overlay(shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
    }
}
extension View { func glass<S: InsettableShape>(_ s: S, opaque: Bool = false) -> some View { modifier(Glass(shape: s, opaque: opaque)) } }
struct Press: ButtonStyle { func makeBody(configuration c: Configuration) -> some View { c.label.scaleEffect(c.isPressed ? 0.95 : 1).animation(.easeOut(duration: 0.12), value: c.isPressed).contentShape(Rectangle()) } }
struct Pill: ButtonStyle { var quiet = false
    func makeBody(configuration c: Configuration) -> some View { c.label.font(.system(size: 14, weight: .semibold)).foregroundStyle(quiet ? Color.onGlass : Color(hex: "#141416")).padding(.horizontal, 20).frame(height: 36).background(Capsule().fill(quiet ? Color.glassButton : .white)).opacity(c.isPressed ? 0.8 : 1) } }
struct Act: ButtonStyle { @State private var over = false
    func makeBody(configuration c: Configuration) -> some View { c.label.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 12).frame(height: 28).background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(over ? 0.26 : 0.16))).onHover { over = $0 } } }

struct Root: View {
    @State private var s = Studio.shared
    /// How tall the message on top is (one line or two): what comes under it goes that far down
    @State private var noticeH = 40.0
    var body: some View {
        GeometryReader { g in
            let wide = g.size.width > g.size.height, narrow = g.size.width / g.size.height < 0.6
            ZStack {
                Stage().id("stage").overlay { refresh }
                if s.state == .working || s.message != nil { Color.black.opacity(0.45).allowsHitTesting(false).transition(.opacity) }
                Flash(n: s.flash, playing: s.playing)
                if !s.cardOpen { VStack(spacing: 0) { Spacer(); bottom(wide: wide, narrow: narrow) }.transition(.opacity) }
                let told = can && Notices.shared.now != nil && !s.menuOpen, under = told ? noticeH + 8 : 0
                if told { VStack { NoticePill().onGeometryChange(for: Double.self) { $0.size.height } action: { noticeH = $0 }; Spacer() }.padding(.top, Trial.row + 4).padding(.horizontal, Trial.margin) }
                if can { HStack { Spacer(); VStack(alignment: .trailing) { HStack(spacing: 10) { Buoy() }; if s.menuOpen { MenuPanel(most: g.size.height - 74, wide: g.size.width >= 640 && g.size.height < 660).transition(.card(.topTrailing)) }; Spacer() } }.padding(.top, Trial.row + under).padding(.trailing, Trial.margin) }
                // While they try Roger's Claude: how many free credits are left, and the way on when none are
                                if can, Trial.shows { VStack { HStack(spacing: -MakingPill.under) { Trial().zIndex(1); if s.makingAvailable, !s.makingOpen { MakingPill() }; Spacer() }; Spacer() }.padding(.top, Trial.row + 4 + under).padding(.leading, Trial.margin).transition(.opacity) }
                if can, !s.menuOpen, !s.images.isEmpty || !s.awaited.isEmpty, s.message == nil {
                    VStack(alignment: .trailing, spacing: 12) { Spacer(); Fan() }
                        .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 16).padding(.bottom, s.state == .result ? (wide ? 26 : 34) : 30)
                }
                if s.shortcutsOpen { Color.black.opacity(0.45).onTapGesture { s.shortcutsOpen = false }.transition(.opacity); ShortcutsCard(most: g.size.height - 100).transition(.card()) }
                if s.libraryOpen { Color.black.opacity(0.45).onTapGesture { if s.renaming != nil { s.saveName() } else { s.libraryOpen = false } }.transition(.opacity); LibraryCard(most: g.size.height - 60).transition(.card()) }
                if s.makingOpen { Color.black.opacity(0.45).onTapGesture { s.closeMaking() }.transition(.opacity); MakingCard(most: g.size.height - 60).transition(.card()) }
                if s.trayOpen { Color.black.opacity(0.45).onTapGesture { s.trayOpen = false }.transition(.opacity); GalleryCard(most: g.size.height - 2 * (Trial.row + 40)).transition(.card()) }
                if s.pmfOpen { Color.black.opacity(0.45).transition(.opacity); PMFCard().transition(.card()) }
                if s.askOpen { Color.black.opacity(0.45).onTapGesture { s.askOpen = false }.transition(.opacity); AskCard(most: g.size.height - 60).transition(.card()) }
                if s.languageOpen { Color.black.opacity(0.45).onTapGesture { s.languageOpen = false }.transition(.opacity); LanguageCard(most: g.size.height - 60).transition(.card()) }
                if s.usageOpen { Color.black.opacity(0.45).onTapGesture { s.usageOpen = false }.transition(.opacity); UsageCard().transition(.card()) }
                if s.writing != nil { Color.black.opacity(0.45).onTapGesture { if s.writing?.text.trimmed.isEmpty == true { s.endWriting() } }.transition(.opacity); WritingCard().transition(.card()) }
                if let n = Notices.shared.reading { Color.black.opacity(0.45).onTapGesture { Notices.shared.endReading() }.transition(.opacity); NoticeCard(n: n).transition(.card()) }
                if s.welcome { Welcome().transition(.card()) }
                if let m = s.message { MessageCard(m: m).transition(.card()) }
                if s.dropping {
                    ZStack { Color.black.opacity(0.45); RoundedRectangle(cornerRadius: 18).strokeBorder(Color.onGlass.opacity(0.7), style: .init(lineWidth: 2, dash: [8, 6])).padding(24)
                        Label("Drop images or a video", systemImage: "photo.badge.plus").font(.system(size: 14, weight: .semibold)).padding(.horizontal, 20).frame(height: 44).glass(Capsule()) }.allowsHitTesting(false).transition(.opacity)
                }
            }
            .animation(Moves.come, value: Notices.shared.now?.id).animation(.soft, value: s.menuOpen).animation(.soft, value: s.trayOpen).animation(.soft, value: s.makingOpen).animation(.soft, value: s.makingAvailable).animation(.soft, value: s.message == nil).animation(.soft, value: s.state).animation(.soft, value: s.dropping).animation(.soft, value: s.shortcutsOpen).animation(.soft, value: s.libraryOpen).animation(.soft, value: s.usageOpen).animation(.soft, value: s.askOpen).animation(.soft, value: s.languageOpen).animation(.soft, value: s.pmfOpen).animation(.soft, value: s.writing == nil).animation(.soft, value: Notices.shared.reading).animation(.soft, value: Notices.shared.now).animation(.soft, value: s.welcome)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { s.room = $0 }
        .overlay { TipLayer() }
        .coordinateSpace(name: "root")
        .ignoresSafeArea()
        .dropDestination(for: URL.self, action: { f, _ in s.add(f); return true }, isTargeted: { s.dropping = $0 })
        .preferredColorScheme(.dark)
    }
    private var can: Bool { !s.welcome && !s.cardOpen && (s.state == .camera || s.state == .result) }
    /// The picture follows what's going on
    private var refresh: some View { Color.clear.allowsHitTesting(false).id("\(s.state)\(s.cameraReady)\(s.original)\(s.importing)").onAppear { NotificationCenter.default.post(name: .stage, object: nil) } }
    @ViewBuilder private func bottom(wide: Bool, narrow: Bool) -> some View {
        if s.state == .result {
            LineView().padding(.horizontal, s.lineSide).padding(.bottom, narrow ? 62 : wide ? 8 : 12)
            if s.message == nil { Seek().padding(.horizontal, 16).padding(.bottom, wide ? 5 : 10) }
        } else if s.state == .working { LineView().padding(.bottom, 38) }
        else {
            LineView().padding(.horizontal, 16).padding(.bottom, 16)
            if !s.cameraError, s.message == nil, !s.welcome { RecordButtons().padding(.bottom, 16) }
        }
    }
}
extension Notification.Name { static let stage = Notification.Name("stage") }

struct RecordButtons: View {
    @State private var s = Studio.shared
    var body: some View {
        let rec = s.state == .recording, still = s.session?.paused ?? false
        Button { rec ? s.stop() : s.record() } label: {
            ZStack { Circle().fill(.ultraThinMaterial); Circle().strokeBorder(Color.onGlass, lineWidth: 4); RoundedRectangle(cornerRadius: rec ? 8 : 27).fill(Color.rec).frame(width: rec ? 28 : 54, height: rec ? 28 : 54) }.frame(width: 72, height: 72).animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.24), value: rec)
        }
        .buttonStyle(Press()).disabled(!rec && !s.cameraReady).opacity(!rec && !s.cameraReady ? 0.45 : 1).tip(rec ? "Finish  ↩" : "Record  Space").accessibilityLabel(rec ? "Finish" : "Record")
        .overlay(alignment: .leading) {
            if rec, s.session?.opening == false {
                Button { s.pause() } label: { Image(systemName: still ? "play.fill" : "pause.fill").font(.system(size: 16)).frame(width: 40, height: 40).glass(Circle()) }.buttonStyle(Press()).tip(still ? "Resume  Space" : "Pause  Space").accessibilityLabel(still ? "Resume" : "Pause").offset(x: 88)
            }
        }
    }
}

/// Lucide's drawings (lucide.dev, ISC)
struct Lucide: View {
    let name: String, size: Double
    @MainActor private static var all: [String: NSImage] = [:]
    @MainActor private static func image(_ n: String) -> NSImage? {
        if let i = all[n] { return i }
        guard let u = Bundle.main.url(forResource: n, withExtension: "svg") ?? Bundle.main.url(forResource: n, withExtension: "svg", subdirectory: "icons"), let i = NSImage(contentsOf: u) else { return nil }
        i.isTemplate = true; all[n] = i
        return i
    }
    var body: some View { if let i = Self.image(name) { Image(nsImage: i).resizable().frame(width: size, height: size) } }
}
struct LineView: View {
    var bare = false   // inside a card: without its own glass
    @State private var s = Studio.shared
    var body: some View {
        let l = s.line
        ZStack {
            if let l, l.kind == "learn" { Lesson(l: l).id("learn" + l.text + l.quote).transition(.rise) }
            else if let l, l.kind == "told", s.wide(l) > s.lineRoom {
                let r = l.text.range(of: " · ")
                Told(l: l, head: r.map { String(l.text[..<$0.lowerBound]) } ?? l.text, more: r.map { String(l.text[$0.upperBound...]) } ?? "").id("told" + l.text).transition(.rise)
            }
            else if let l {
                HStack(spacing: 8) {
                    if !l.icon.isEmpty { icon(l) }
                    text(l).lineLimit(1).truncationMode(l.kind == "hearing" ? .head : .tail).multilineTextAlignment(.leading)
                    if let a = l.act { Button(a) { s.untell(); l.then?() }.buttonStyle(Act()) }
                    if l.cancel { Button { s.cancel() } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).frame(width: 28, height: 28) }.buttonStyle(Press()).tip("Cancel  Esc").accessibilityLabel("Cancel") }
                }
                .font(.system(size: l.kind == "learn" ? 14 : 13, weight: l.kind == "learn" ? .bold : .medium)).monospacedDigit()
                .padding(.leading, l.icon.hasPrefix("lucide-") || LineView.tiled(l.icon) ? 6 : 12).padding(.trailing, l.act != nil || l.cancel ? 6 : 12).frame(minHeight: 40).fixedSize(horizontal: false, vertical: true)
                .background { if l.kind == "learn" { RoundedRectangle(cornerRadius: 12).fill(Color.learn) } else if !bare { Color.clear.glass(RoundedRectangle(cornerRadius: 12)) } }.foregroundStyle(l.kind == "learn" ? Color(hex: "#141416") : Color.onGlass).id(l.kind + (l.kind == "told" || l.kind == "learn" ? l.text : ""))
                .transition(.rise)
                .onHover { if l.kind == "told" { s.toldHover = $0 } }
                .onTapGesture { if l.kind == "told" { s.untell() } }
                .accessibilityElement(children: .combine)
            }
        }
        .animation(.soft, value: l.map { $0.kind + ($0.kind == "told" || $0.kind == "hint" ? $0.text + $0.quote : "") })
    }
    /// A plain symbol goes in its tile; what moves (the dot, the spinner, the bars) doesn't
    static func tiled(_ icon: String) -> Bool { !icon.isEmpty && !["dot", "spinner", "bars"].contains(icon) }
    @ViewBuilder private func icon(_ l: Studio.Line) -> some View {
        if l.icon.hasPrefix("lucide-") || LineView.tiled(l.icon) { Tile(icon: l.icon) } else { Group {
            switch l.icon {
            case "dot": Circle().fill(Color.rec).frame(width: 8, height: 8).phaseAnimator([1, 0.35]) { $0.opacity($1) } animation: { _ in .easeInOut(duration: 0.8) }
            case "spinner": ProgressView().controlSize(.small).scaleEffect(0.8)
            case "bars": HStack(spacing: 2) { ForEach(Array([0.6, 1, 0.8, 0.5].enumerated()), id: \.offset) { _, k in Capsule().frame(width: 2.5, height: 4 + min(1, s.level * 1.6) * 12 * k) } }.animation(.easeOut(duration: 0.08), value: s.level)
            default: Image(systemName: l.icon).font(.system(size: 13))
            }
        }.frame(width: 16, height: 16) }
    }
    @ViewBuilder private func text(_ l: Studio.Line) -> some View {
        if l.kind == "learn" {
            if l.key.isEmpty { Text(l.text) } else { HStack(spacing: 0) {
                Text(l.text).fixedSize()
                Text(l.key).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 8).frame(height: 22).background(RoundedRectangle(cornerRadius: 6).fill(Color(hex: "#141416"))).padding(.horizontal, 4)
                Text(l.quote)
            } }
        }
        else if l.kind == "hint" {
            if l.key.isEmpty { Text(l.text).foregroundColor(Color.quiet) + Text(l.quote) } else { HStack(spacing: 0) {
                Text(l.text).fixedSize().foregroundStyle(Color.quiet)
                if !l.key.isEmpty { Text(l.key).font(.system(size: 12, weight: .medium)).padding(.horizontal, 8).frame(height: 22).background(RoundedRectangle(cornerRadius: 6).fill(Color.glassButton)).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)).padding(.horizontal, 4) }
                Text(l.quote)
            } }
        } else if let i = l.text.range(of: " · ") { (Text(l.text[..<i.lowerBound]) + Text(l.text[i.lowerBound...]).foregroundColor(Color.quiet)) }
        else { Text(l.text) }
    }
}

/// Takes the mouse for itself: what's done on it never reaches the window
struct Pad: NSViewRepresentable {
    enum Phase { case down, move, up }
    let hover: (Double?) -> Void, drag: (Double, Phase) -> Void
    final class V: NSView {
        var hover: (Double?) -> Void = { _ in }, drag: (Double, Phase) -> Void = { _, _ in }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
        private func at(_ e: NSEvent) -> Double { (convert(e.locationInWindow, from: nil).x / max(1, bounds.width)).within(0, 1) }
        override func mouseDown(with e: NSEvent) { drag(at(e), .down) }
        override func mouseDragged(with e: NSEvent) { drag(at(e), .move) }
        override func mouseUp(with e: NSEvent) { drag(at(e), .up) }
        override func mouseMoved(with e: NSEvent) { hover(at(e)) }
        override func mouseEntered(with e: NSEvent) { hover(at(e)) }
        override func mouseExited(with e: NSEvent) { hover(nil) }
        override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)) }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.hover = hover; v.drag = drag; return v }
    func updateNSView(_ v: V, context: Context) { v.hover = hover; v.drag = drag }
}
struct Seek: View {
    @State private var s = Studio.shared
    @State private var over: Double?
    @State private var drag: Double?
    var body: some View {
        TimelineView(.animation(paused: !s.playing && drag == nil && over == nil)) { clock in
            let d = s.long, t = drag ?? s.now
            GeometryReader { g in
                let _ = clock.date, f = d > 0 ? (t / d).within(0, 1) : 0, on = over != nil || drag != nil
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color(white: 0.385).opacity(0.86)).frame(height: on ? 8 : 6)
                    Rectangle().fill(.white).frame(width: g.size.width * f, height: on ? 8 : 6)
                    Circle().fill(.white).frame(width: 16, height: 16).offset(x: g.size.width * f - 8).opacity(on ? 1 : 0).scaleEffect(on ? 1 : 0.3)
                }
                .frame(maxHeight: .infinity).contentShape(Rectangle())
                .overlay(alignment: .topLeading) {
                    if let p = over ?? drag.map({ $0 / max(d, 0.01) }), d > 0 {
                        Text("\(s.clock((p * d).rounded(.down))) / \(s.clock(d.rounded(.down)))").font(.system(size: 13, weight: .semibold)).monospacedDigit().padding(.horizontal, 8).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 8).fill(.black)).foregroundStyle(.white).fixedSize()
                            .alignmentGuide(.leading) { $0.width / 2 - (p * g.size.width).within(40, max(40, g.size.width - 40)) }.offset(y: -40)
                    }
                }
                .overlay(Pad(hover: { over = $0 }, drag: { p, phase in
                    guard s.canSeek || drag != nil else { return }
                    if phase == .down { s.scrub(true) }
                    if phase == .up { if drag != nil { drag = nil; s.scrub(false) }; return }
                    drag = p * s.long; over = nil; s.seek(drag!)
                }))
                .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.18), value: on)
            }
        }
        .frame(height: 16)
        .accessibilityElement().accessibilityLabel("Timeline").accessibilityValue("\(s.clock(s.now)) of \(s.clock(s.long))")
        .accessibilityAdjustableAction { s.seek(s.now + ($0 == .increment ? 5 : -5)) }
    }
}
/// Play and pause: said for a moment in the middle, then gone
struct Flash: View {
    let n: Int, playing: Bool
    @State private var shown = false
    var body: some View {
        Image(systemName: playing ? "play.fill" : "pause.fill").font(.system(size: 30)).frame(width: 80, height: 80).glass(Circle()).scaleEffect(shown ? 1 : 1.1).opacity(shown ? 1 : 0).allowsHitTesting(false)
            .onChange(of: n) { shown = true; withAnimation(.easeIn(duration: 0.25).delay(0.3)) { shown = false } }
    }
}
struct MessageCard: View {
    let m: Studio.Message
    var body: some View {
        VStack(spacing: 12) {
            Text(m.title).font(.system(size: 17, weight: .semibold))
            Text(m.text).font(.system(size: 14)).foregroundStyle(Color.quiet).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) { if let o = m.other { Button(o) { Studio.shared.answer(false) }.buttonStyle(Pill(quiet: true)) }; Button(m.act) { Studio.shared.answer(true) }.buttonStyle(Pill()) }.padding(.top, 4)
        }.padding(24).frame(width: 340).glass(RoundedRectangle(cornerRadius: 18), opaque: true).shadow(color: .black.opacity(0.4), radius: 16, y: 12).padding(16)
    }
}

// MARK: the lifebuoy: all there is to do, also by asking for it

/// An icon in its tile: 28, white 16%, the same everywhere (a Lucide drawing or a system symbol)
struct Tile: View {
    let icon: String
    var body: some View {
        Group { if icon.hasPrefix("lucide-") { Lucide(name: icon, size: 18) } else { Image(systemName: icon).font(.system(size: 13, weight: .semibold)) } }
            .frame(width: 28, height: 28).background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.16))).accessibilityHidden(true)
    }
}
/// What Roger says with its why: what happened, and under it, quieter, the why; the icon in its tile, the action beside
struct Told: View {
    let l: Studio.Line, head: String, more: String
    @State private var s = Studio.shared
    var body: some View {
        HStack(spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                if LineView.tiled(l.icon) { Tile(icon: l.icon) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(head).font(.system(size: 13, weight: .semibold)).lineSpacing(2).lineLimit(more.isEmpty ? 3 : 2).fixedSize(horizontal: false, vertical: true)
                    if !more.isEmpty { Text(more).font(.system(size: 13)).foregroundStyle(Color.quiet).lineSpacing(2).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
                }.frame(maxWidth: 440, alignment: .leading).padding(.top, 5).padding(.bottom, 4)
            }
            if let a = l.act { Button(a) { s.untell(); l.then?() }.buttonStyle(Act()) }
        }
        .foregroundStyle(Color.onGlass).padding(.leading, LineView.tiled(l.icon) ? 6 : 14).padding(.trailing, l.act != nil ? 6 : 14).padding(.vertical, 6)
        .onHover { s.toldHover = $0 }
        .contentShape(Rectangle()).onTapGesture { s.untell() }
        .background { Color.clear.glass(RoundedRectangle(cornerRadius: 12)) }
        .accessibilityElement(children: .combine)
    }
}
/// What someone new is shown to do: as Roger's other lines (an icon in its tile, a short sentence, as wide as it is), in lime
struct Lesson: View {
    let l: Studio.Line
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "mic.fill").font(.system(size: 13, weight: .semibold)).frame(width: 28, height: 28).background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.1))).accessibilityHidden(true)
            words.font(.system(size: 13, weight: .semibold)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color(hex: "#141416")).padding(.leading, 6).padding(.trailing, 14).padding(.vertical, 6).frame(minHeight: 40)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.learn))
        .accessibilityElement(children: .combine)
        .onAppear { Studio.shared.lessonShown(l.step) }
    }
    /// One run of text (it wraps as words do), the key shown as a key: black, white letter
    private var words: Text {
        if l.key.isEmpty { return Text(l.text) }
        return Text(l.text) + Text(Image(nsImage: Lesson.key(l.key))).baselineOffset(-5) + Text(l.quote)
    }
    static func key(_ k: String, fill: NSColor = NSColor(red: 20 / 255, green: 20 / 255, blue: 22 / 255, alpha: 1)) -> NSImage {
        let f = NSFont.systemFont(ofSize: 12, weight: .semibold), w = (k as NSString).size(withAttributes: [.font: f]).width
        let size = NSSize(width: ceil(w) + 16 + 6, height: 22)
        return NSImage(size: size, flipped: false) { r in
            let box = NSRect(x: 3, y: 0, width: r.width - 6, height: r.height)
            fill.setFill(); NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
            let a: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: NSColor.white], t = (k as NSString).size(withAttributes: a)
            (k as NSString).draw(at: NSPoint(x: box.midX - t.width / 2, y: box.midY - t.height / 2), withAttributes: a)
            return true
        }
    }
}
struct Ring: View {
    var body: some View {
        ZStack { Circle().stroke(.white, lineWidth: 15).padding(8); Circle().stroke(Color.rec, lineWidth: 10).padding(8)
            Circle().stroke(.white, style: .init(lineWidth: 11, dash: [9.5, 15.633], dashPhase: -7.82)).padding(8) }.frame(width: 48, height: 48).scaleEffect(0.75).frame(width: 36, height: 36)
    }
}
/// Top left, in the row under the title bar: + Video (a new one, for whoever can make it) and, while trying, the free credits
/// left (tapped: Usage); with none left, Upgrade, straight to paying. As the other pills: a tile, its words, actions inside
struct Trial: View {
    @State private var s = Studio.shared
    @State private var a = Access.shared
    @State private var over = false
    /// Upgrade seen this session: said once
    @MainActor static var told = false
    @MainActor static var trying: Bool { Access.shared.freeState != nil }
    @MainActor static var left: Int { Access.shared.freeOn ? Access.shared.freeCreditsLeft : 0 }
    /// Claude Code, their key, Starter, or free credits left
    @MainActor static var canMake: Bool { Access.shared.brain != .none && (!trying || left > 0) }
    @MainActor static var shows: Bool { trying || (Studio.shared.state == .result && canMake) || (Studio.shared.makingAvailable && !Studio.shared.makingOpen) }
    /// Where the window's own buttons are: the row starts under the title bar, and both sides keep their left margin (Apple's)
    @MainActor static var margin: Double { Double(NSApp.mainWindow?.standardWindowButton(.closeButton)?.frame.minX ?? 20) }
    @MainActor static var row: Double { Double(NSApp.mainWindow.map { $0.frame.height - $0.contentLayoutRect.height } ?? 28) }
    var body: some View {
        let n = Trial.left, make = s.state == .result && Trial.canMake
        HStack(spacing: 8) {
            if make {
                Button { s.again() } label: {
                    HStack(spacing: 4) { Lucide(name: "lucide-plus", size: 15).accessibilityHidden(true); Text("Video").font(.system(size: 13, weight: .semibold)) }
                        .padding(.leading, 8).padding(.trailing, Trial.trying ? 2 : 10).frame(height: 28).contentShape(Rectangle())
                }.buttonStyle(Press()).tip("New video").accessibilityLabel("New video")
            }
            if Trial.trying {
                if n > 0 { Button { s.usageOpen = true } label: { Text("\(n) credits").monospacedDigit() }.buttonStyle(Act()).tip("Free credits left · Usage").accessibilityLabel("\(n) free credits left").padding(.leading, make ? 0 : 0) }
                else {
                    Text("0 credits").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.quiet).padding(.leading, make ? 0 : 10)
                    Button { a.buy(from: "pill") } label: { Text("Upgrade").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: "#141416")).padding(.horizontal, 12).frame(height: 28).background(RoundedRectangle(cornerRadius: 8).fill(.white)) }.buttonStyle(Press()).tip("Keep making videos").onAppear { if !Trial.told { Trial.told = true; Measure.track("access", ["did": "upgrade_shown", "from": "pill"]) } }
                }
            }
        }
        .foregroundStyle(Color.onGlass).padding(.horizontal, 4).frame(height: 36)
        .background { Color.clear.glass(RoundedRectangle(cornerRadius: 12)) }
    }
}
struct Buoy: View {
    @State private var s = Studio.shared
    @State private var over = false
    var body: some View {
        Button { s.menuOpen.toggle() } label: { Ring().rotationEffect(.degrees(over || s.menuOpen ? 36 : -9)).animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.24), value: over || s.menuOpen).frame(width: 44, height: 44).shadow(color: .black.opacity(0.4), radius: 5, y: 2) }
            .buttonStyle(Press()).onHover { over = $0 }.tip("Options", off: s.menuOpen).accessibilityLabel("Options")
    }
}
struct Row<Trail: View>: View {
    let icon: String, text: String; var off = false; var act: (() -> Void)?; @ViewBuilder var trail: Trail
    @State private var over = false
    var body: some View {
        HStack(spacing: 10) { Image(systemName: icon).font(.system(size: 14)).frame(width: 18); Text(text).font(.system(size: 14)); Spacer(minLength: 8); trail }
            .padding(.horizontal, 10).frame(height: 32).background(RoundedRectangle(cornerRadius: 8).fill(over && !off ? Color.glassButton : .clear)).contentShape(Rectangle()).opacity(off ? 0.45 : 1)
            .onHover { over = $0 }.onTapGesture { if !off { act?() } }
            .accessibilityElement(children: act == nil ? .contain : .combine).accessibilityAddTraits(act == nil ? [] : .isButton)
    }
}
struct MenuPanel: View {
    let most: Double; var wide = false
    @State private var s = Studio.shared
    private var off: Bool { s.occupied }
    private func go(_ f: @escaping () -> Void) -> () -> Void { { s.menuOpen = false; f() } }
    private func key(_ k: String) -> some View { Text(k).font(.system(size: 13)).foregroundStyle(Color.quiet) }
    private func title(_ t: String) -> some View { Text(t).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.white.opacity(0.55)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).frame(height: 20).accessibilityAddTraits(.isHeader) }
    private var line: some View { Rectangle().fill(Color.white.opacity(0.24)).frame(height: 0.5).padding(.vertical, 4).padding(.horizontal, 10) }
    var body: some View {
        ViewThatFits(in: .vertical) {
            all
            // Never cut without a word: it's seen that it goes on
            ScrollView { all }.scrollIndicators(.visible).mask { VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 28) } }
        }
        .frame(width: wide ? 560 : 288).frame(maxHeight: max(200, most)).fixedSize(horizontal: false, vertical: true).glass(RoundedRectangle(cornerRadius: 18), opaque: true).shadow(color: .black.opacity(0.4), radius: 16, y: 12)
    }
    @ViewBuilder private var all: some View {
        if wide { HStack(alignment: .top, spacing: 8) { VStack(spacing: 0) { begin; line; settings }; Rectangle().fill(Color.white.opacity(0.24)).frame(width: 0.5).padding(.vertical, 8); VStack(spacing: 0) { video } }.padding(6) }
        else { VStack(spacing: 0) { begin; line; video; line; settings }.padding(6) }
    }
    @ViewBuilder private var begin: some View {
        if s.state == .result || s.adding { Row(icon: "plus", text: "New video", off: off, act: go(s.again)) { key("⌘N") } }
        Row(icon: "square.and.arrow.down", text: "Import video", off: off, act: go(s.pickVideo)) { key("⌘I") }
        Row(icon: "rectangle.stack", text: "Open", off: off, act: go { s.libraryOpen = true }) { key("⌘O") }
        Row(icon: "bolt", text: "Shortcuts", off: off, act: go { s.shortcutsOpen = true }) { key("⌘K") }
        Row(icon: "questionmark.bubble", text: "What can I ask?", act: go { s.askOpen = true }) {}
    }
    @ViewBuilder private var video: some View {
        title("Video")
        if s.state == .result {
            Row(icon: "square.and.arrow.up", text: "Export", off: off, act: go(s.export)) { key("⌘E") }
            Row(icon: "film", text: s.original ? "Show result" : "Show original", off: off, act: go(s.compare)) {}
        } else if s.hasTake { Row(icon: "arrow.uturn.backward", text: "Back to the video", off: off, act: go(s.backToTake)) { key("Esc") } }
        if s.hasTake, !s.adding { Row(icon: "video", text: "Keep recording", off: off, act: go(s.more)) {} }
        if !s.adding {
            colours("text", "textformat", "Text color", s.look.text, TEXTS)
            colours("back", "highlighter", "Caption background", s.look.back, BACKS)
            choice("captions.bubble", "Captions", [("bottom", "Bottom"), ("low", "Low"), ("center", "Center"), ("high", "High"), ("top", "Top")], s.captions.s("place").isEmpty ? "bottom" : s.captions.s("place")) { s.captions(Obj([("place", .str($0))]), "Captions \(["top": "at the top", "high": "high", "center": "in the center", "low": "low"][$0] ?? "at the bottom")") }.disabled(off)
        }
    }
    @ViewBuilder private var settings: some View {
        title("Settings")
        device("mic", "Microphone", s.audioNames, s.kept.audio) { s.use(.audio, $0) }
        device("camera", "Camera", s.videoNames, s.kept.video) { s.use(.video, $0) }
        Row(icon: "globe", text: "Language", act: go { s.languageOpen = true }) { key(s.kept.lang == "auto" ? "Automatic" : Studio.languageName(s.kept.lang)) }
        Row(icon: "lightbulb", text: "Suggestions", act: { s.kept.tips.toggle() }) { Toggle("", isOn: Binding(get: { s.kept.tips }, set: { s.kept.tips = $0 })).toggleStyle(.switch).controlSize(.mini).labelsHidden() }
        Row(icon: "gauge.with.dots.needle.33percent", text: "Usage", act: go { s.usageOpen = true }) { key(["code": "Claude Code", "key": "Your key", "roger": "Free credits"]["\(Access.shared.brain)"] ?? "Set up") }
    }
    private func swatch(_ c: String, _ size: Double) -> some View {
        ZStack { Circle().fill(c == "none" ? Color.clear : Color(hex: c)); Circle().strokeBorder(Color.onGlass, lineWidth: 1.5); if c == "none" { Rectangle().fill(Color.onGlass).frame(width: size - 4, height: 2).rotationEffect(.degrees(-45)) } }.frame(width: size, height: size)
    }
    @ViewBuilder private func colours(_ id: String, _ icon: String, _ name: String, _ now: String, _ all: [String]) -> some View {
        Row(icon: icon, text: name, off: off, act: { withAnimation(.soft) { s.picking = s.picking == id ? nil : id } }) { swatch(now, 18) }
        if s.picking == id {
            HStack { ForEach(all, id: \.self) { c in
                Button { s.choose(id, c) } label: { swatch(c, 24).padding(3).overlay(Circle().strokeBorder(Color.onGlass, lineWidth: c == now ? 2 : 0)) }.buttonStyle(Press()).tip(COLOR_NAMES[c] ?? "").accessibilityLabel(COLOR_NAMES[c] ?? "")
                if c != all.last { Spacer(minLength: 0) }
            } }.padding(.horizontal, 10).padding(.vertical, 8).transition(.opacity)
        }
    }
    private func choice(_ icon: String, _ name: String, _ list: [(String, String)], _ now: String, _ set: @escaping (String) -> Void) -> some View {
        Row(icon: icon, text: name) {
            Menu { ForEach(list, id: \.0) { v in Button { set(v.0) } label: { if v.0 == now { Label(v.1, systemImage: "checkmark") } else { Text(v.1) } } } } label: { Text(list.first { $0.0 == now }?.1 ?? list[0].1).lineLimit(1) }
                .menuStyle(.borderlessButton).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 140, alignment: .trailing).foregroundStyle(Color.quiet)
        }
    }
    @ViewBuilder private func device(_ icon: String, _ name: String, _ all: [String], _ now: String, _ set: @escaping (String) -> Void) -> some View {
        let here = now.isEmpty || all.contains { plain($0) == plain(now) }
        // With nothing to choose between, it says the one there is
        if here, all.count < 2 { Row(icon: icon, text: name) { key(all.first.map { $0.sub("\\s+(microphone|camera)$", "", i: true) } ?? "Not found").lineLimit(1) } }
        else { choice(icon, name, [("", "Automatic")] + all.map { ($0, $0) } + (here ? [] : [(now, "\(now) (not here)")]), now, set) }
    }
}

// MARK: their videos

struct LibraryCard: View {
    let most: Double
    @State private var s = Studio.shared
    var body: some View {
        let list = s.library ?? []
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Your videos").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button { s.libraryOpen = false } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32) }.buttonStyle(Press()).tip("Close  Esc").accessibilityLabel("Close")
            }.padding(.leading, 24).padding(.trailing, 16).padding(.top, 16).padding(.bottom, 8)
            if s.library == nil { ProgressView().controlSize(.small).frame(maxWidth: .infinity).frame(height: 84) }
            else if list.isEmpty { Text("Nothing recorded yet").font(.system(size: 14)).foregroundStyle(Color.quiet).frame(maxWidth: .infinity).frame(height: 84) }
            else {
                ScrollView { LazyVStack(spacing: 0) { ForEach(list) { LibraryRow(x: $0, now: $0.id == s.take?.id && s.state == .result) } }.padding(.horizontal, 12) }
                    .scrollBounceBehavior(.basedOnSize).frame(height: min(Double(list.count) * 84, max(84, most - 130)))
            }
            Rectangle().fill(Color.white.opacity(0.14)).frame(height: 0.5).padding(.top, 8)
            Group {
                if s.told != nil { LineView(bare: true).padding(.horizontal, 12) }
                else if !list.isEmpty { Text("\(list.count) \(list.count == 1 ? "video" : "videos") · \(ByteCountFormatter.string(fromByteCount: Int64(list.reduce(0) { $0 + $1.bytes }), countStyle: .file))").font(.system(size: 13)).foregroundStyle(Color.quiet).monospacedDigit().padding(.horizontal, 24) }
            }.frame(maxWidth: .infinity, alignment: .leading).frame(height: 52)
        }
        .contentShape(Rectangle()).onTapGesture { s.saveName() }
        .frame(maxWidth: 460).glass(RoundedRectangle(cornerRadius: 18), opaque: true).shadow(color: .black.opacity(0.4), radius: 16, y: 12).padding(16)
        .animation(.soft, value: list.map(\.id))
    }
}
struct LibraryRow: View {
    let x: Entry, now: Bool
    @State private var s = Studio.shared
    @State private var onTitle = false
    @FocusState private var writing: Bool
    @State private var over = false
    @State private var image: CGImage?
    private var when: String {
        let c = Calendar.current, time = x.date.formatted(date: .omitted, time: .shortened)
        return c.isDateInToday(x.date) ? "Today \(time)" : c.isDateInYesterday(x.date) ? "Yesterday \(time)" : x.date.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "en_US"))) + " \(time)"
    }
    var body: some View {
        HStack(spacing: 12) {
            ZStack { Color.white.opacity(0.08); if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() } }
                .frame(width: 60, height: 68).clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(alignment: .bottomTrailing) { if x.length > 0 { Text(Studio.shared.clock(x.length)).font(.system(size: 11, weight: .semibold)).monospacedDigit().padding(.horizontal, 5).padding(.vertical, 2).background(Capsule().fill(.black.opacity(0.75))).padding(4) } }
                .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 3) {
                if s.renaming == x.id {
                    TextField("", text: $s.draft, prompt: Text(x.auto)).textFieldStyle(.plain).font(.system(size: 14, weight: .semibold)).focused($writing).padding(.horizontal, 6).frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.glassButton)).padding(.horizontal, -6)
                        .onSubmit { s.saveName() }.onExitCommand { s.renaming = nil }.onAppear { writing = true }.onChange(of: writing) { if !writing, s.renaming == x.id { s.saveName() } }
                } else {
                    Button { s.rename(x) } label: {
                        Text(x.title).font(.system(size: 14, weight: .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                            .padding(.horizontal, 6).padding(.vertical, 2).background(RoundedRectangle(cornerRadius: 6).fill(onTitle ? Color.white.opacity(0.1) : .clear)).contentShape(Rectangle())
                    }.buttonStyle(.plain).onHover { onTitle = $0 }.pointerStyle(.horizontalText).tip("Rename").padding(.horizontal, -6).padding(.vertical, -2)
                }
                Text([when, x.net].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 13)).foregroundStyle(Color.quiet).lineLimit(1).allowsHitTesting(false)
            }
            Spacer(minLength: 4)
            if now { Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold)).frame(width: 24).accessibilityLabel("Open now") }
            Button { Studio.shared.removeTake(x) } label: { Image(systemName: "trash").font(.system(size: 13)).frame(width: 32, height: 32).opacity(over ? 1 : 0.45) }.buttonStyle(Press()).tip("Remove").accessibilityLabel("Remove \(x.title)")
        }
        .padding(8).frame(height: 84)
        .background { Button { if s.renaming != nil { s.saveName() } else { s.openTake(x) } } label: { RoundedRectangle(cornerRadius: 12).fill(over ? Color.white.opacity(0.08) : Color.white.opacity(0.001)).contentShape(Rectangle()) }.buttonStyle(.plain) }
        .onHover { over = $0 }
        .task(id: x.stamp) { image = await x.poster() }
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isButton).accessibilityLabel(x.title).accessibilityAction { s.openTake(x) }.accessibilityAction(named: "Rename") { s.rename(x) }
    }
}

// MARK: their shortcuts

struct ShortcutsCard: View {
    let most: Double
    @State private var s = Studio.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Shortcuts").font(.system(size: 17, weight: .semibold))
                    Text("Edits you teach Roger once and reuse in every video. Ask for one in your words, or let a word you say set it off.").font(.system(size: 13)).foregroundStyle(Color.quiet).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                }.padding(.top, 4)
                Spacer(minLength: 8)
                Button { s.shortcutsOpen = false } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32) }.buttonStyle(Press()).tip("Close  Esc").accessibilityLabel("Close")
            }.padding(.leading, 24).padding(.trailing, 16).padding(.top, 14).padding(.bottom, 6)
            ScrollView { VStack(spacing: 2) { ForEach(s.shortcuts) { ShortcutRow(x: $0) } }.padding(.horizontal, 12).padding(.bottom, 6) }
                .scrollBounceBehavior(.basedOnSize).scrollIndicators(.visible).frame(height: min(Double(max(1, s.shortcuts.count)) * 58 + 6, max(120, most - 300)))
                .overlay { if s.shortcuts.isEmpty { Text("None yet").font(.system(size: 14)).foregroundStyle(Color.quiet) } }
            Rectangle().fill(Color.white.opacity(0.14)).frame(height: 0.5)
            VStack(alignment: .leading, spacing: 14) {
                // How: once, for both
                HStack(spacing: 6) {
                    Text("Hold").foregroundStyle(Color.quiet)
                    Text("Space").font(.system(size: 12, weight: .medium)).padding(.horizontal, 7).frame(height: 20).background(RoundedRectangle(cornerRadius: 5).fill(Color.glassButton))
                    Text("and say it while recording or editing").foregroundStyle(Color.quiet)
                }.font(.system(size: 13))
                example("New shortcut", "“New shortcut: every time I say Tokyo, put the Japan flag in the top right corner”")
                example("Edit a shortcut", "“Edit \(s.shortcuts.first.map { $0.say } ?? "hook"): make it last 5 seconds”")
            }.padding(.horizontal, 20).padding(.top, 14).padding(.bottom, s.told == nil ? 20 : 8)
            if s.told != nil { LineView(bare: true).padding(.horizontal, 12).padding(.bottom, 8).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .frame(maxWidth: 460).glass(RoundedRectangle(cornerRadius: 18), opaque: true).shadow(color: .black.opacity(0.4), radius: 16, y: 12).padding(16)
        .animation(.soft, value: s.shortcuts)
    }
}
/// One thing that can be said about shortcuts: its name, and an example of it in its own box
private func example(_ title: String, _ say: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
        Text(title).font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader)
        Text(say).font(.system(size: 13)).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
    }
}
struct ShortcutRow: View {
    let x: Shortcut
    @State private var over = false
    var body: some View {
        // The whole row answers the pointer: what it does and how it's asked for
        Button { Studio.shared.tell("bolt", "Hold Space and say “\(x.say)”, while recording or editing", ms: 5000) } label: {
            HStack(spacing: 12) {
                Image(systemName: "bolt").font(.system(size: 14)).frame(width: 32, height: 32).background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.1))).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("“\(x.say)”").font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(x.does).font(.system(size: 13)).foregroundStyle(Color.quiet).lineLimit(1)
                }
                Spacer(minLength: 40)
            }.padding(.leading, 10).frame(height: 56).frame(maxWidth: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) { Button { Studio.shared.removeShortcut(x) } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).frame(width: 32, height: 32).opacity(over ? 1 : 0.5) }.buttonStyle(Press()).tip("Remove “\(x.say)”").accessibilityLabel("Remove \(x.say)").padding(.trailing, 6) }
        .background(RoundedRectangle(cornerRadius: 10).fill(over ? Color.white.opacity(0.08) : .clear))
        .onContinuousHover { if case .active = $0 { over = true } else { over = false } }
    }
}

// MARK: their images, fanned like cards

struct Fan: View {
    @State private var s = Studio.shared
    @State private var over = false
    var body: some View {
        let ids = Array((s.images.map(\.id) + s.awaited).suffix(3)), open = over || s.trayOpen
        Button { s.trayOpen = true } label: {
            ZStack {
                ForEach(Array(ids.enumerated()), id: \.element) { i, id in
                    let at = ids.count == 1 ? 0 : ids.count == 2 ? (i == 0 ? -0.6 : 0.6) : Double(i) - 1
                    Card(id: id, ready: !s.awaited.contains(id)).rotationEffect(.degrees((open ? 15 : 12) * (at == 0 ? 0 : at > 0 ? 1 : -1))).offset(x: (open ? 14 : 12) * at, y: ids.count == 3 && i == 1 ? (open ? -5 : -3) : 0)
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
            }
            .frame(width: 64, height: 48).shadow(color: .black.opacity(0.4), radius: 4, y: 2)
            .overlay(alignment: .topTrailing) { if s.images.count > 3 { Text("+\(s.images.count - 3)").font(.system(size: 11, weight: .semibold)).monospacedDigit().padding(.horizontal, 5).frame(minWidth: 24).frame(height: 20).background(Capsule().fill(.black)).overlay(Capsule().strokeBorder(.white, lineWidth: 1.5)).foregroundStyle(.white).offset(y: -8) } }
            .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.26), value: open).animation(.spring(duration: 0.4, bounce: 0.35), value: s.images.map(\.id) + s.awaited)
        }.buttonStyle(Press()).onHover { over = $0 }.tip("Gallery", off: s.trayOpen, gap: s.images.count > 3 ? 18 : 10).accessibilityLabel("Gallery")
    }
}
struct Card: View {
    let id: String, ready: Bool
    var body: some View {
        ZStack { RoundedRectangle(cornerRadius: 8).fill(.white); if ready { Thumb(id: id).frame(width: 24, height: 30).clipShape(RoundedRectangle(cornerRadius: 6)) } else { ProgressView().controlSize(.mini).environment(\.colorScheme, .light) } }
            .frame(width: 28, height: 34).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.black.opacity(0.22), lineWidth: 0.5))
    }
}
struct Thumb: View {
    let id: String
    private static let cache = NSCache<NSString, NSImage>()
    @State private var image: NSImage?
    var body: some View {
        ZStack { if let image { Image(nsImage: image).resizable().scaledToFill() } else { Color.gray.opacity(0.3) } }
            .task(id: id) {
                if let c = Self.cache.object(forKey: id as NSString) { image = c; return }
                let url = Home.small(id)
                let cg = await Task.detached { CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 160] as CFDictionary) } }.value
                if let cg { let i = NSImage(cgImage: cg, size: .zero); Self.cache.setObject(i, forKey: id as NSString); image = i }
            }
    }
}
/// The card with their images: as they're called, and by their number
/// What there is in it, by kind
func galleryCount(_ all: [Picture]) -> String {
    let v = all.filter { $0.video != nil }.count, i = all.count - v
    return [i > 0 ? "\(i) \(i == 1 ? "image" : "images")" : nil, v > 0 ? "\(v) \(v == 1 ? "video" : "videos")" : nil].compactMap { $0 }.joined(separator: " · ")
}
struct GalleryCard: View {
    let most: Double
    @State private var s = Studio.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Gallery").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button { s.trayOpen = false } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32) }.buttonStyle(Press()).tip("Close  Esc").accessibilityLabel("Close")
            }.padding(.leading, 24).padding(.trailing, 16).padding(.top, 16)
            // What it's for and how: what's here, Roger puts in a video when asked
            Text("Add your images and videos, then ask Roger to put them in: “show my logo top right”").font(.system(size: 13)).foregroundStyle(Color.quiet).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 24).padding(.top, 2).padding(.bottom, 12)
            if s.images.isEmpty, s.awaited.isEmpty { Text("Drop them here").font(.system(size: 14)).foregroundStyle(Color.quiet).frame(maxWidth: .infinity).frame(height: 84) }
            else {
                ScrollView { LazyVStack(spacing: 0) { ForEach(Array(s.images.enumerated()), id: \.element.id) { i, x in GalleryRow(n: i + 1, x: x, looking: s.looking.contains(x.id)) }; ForEach(s.awaited.map { "awaited " + $0 }, id: \.self) { _ in HStack(spacing: 12) { ProgressView().controlSize(.small).frame(width: 68); Text("Reading it…").font(.system(size: 14)).foregroundStyle(Color.quiet); Spacer() }.padding(8).frame(height: 76) } }.padding(.horizontal, 12) }
                    .scrollBounceBehavior(.basedOnSize).frame(height: min(Double(s.images.count + s.awaited.count) * 76, 76 * 4.5, max(76, most - 190)))   // four and a half rows at most: the half says there are more
            }
            Rectangle().fill(Color.white.opacity(0.14)).frame(height: 0.5).padding(.top, 8)
            HStack(spacing: 8) {
                if s.told != nil { LineView(bare: true).padding(.leading, -12) } else if !s.images.isEmpty { Text(galleryCount(s.images)).font(.system(size: 13)).foregroundStyle(Color.quiet).monospacedDigit() }
                Spacer(minLength: 8)
                Button("Add images or videos") { s.pick() }.buttonStyle(Act())
            }.padding(.leading, 24).padding(.trailing, 16).frame(height: 52)
        }
        .frame(maxWidth: 420).glass(RoundedRectangle(cornerRadius: 18), opaque: true).shadow(color: .black.opacity(0.4), radius: 16, y: 12).padding(16)
        .animation(.soft, value: s.images.map(\.id) + s.awaited)
    }
}
struct GalleryRow: View {
    let n: Int, x: Picture, looking: Bool
    @State private var name = ""
    @State private var over = false
    @FocusState private var writing: Bool
    var body: some View {
        HStack(spacing: 12) {
            Thumb(id: x.id).frame(width: 68, height: 56).clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay { if x.video != nil { Image(systemName: "play.fill").font(.system(size: 13)).foregroundStyle(.white).shadow(radius: 3) } }
                .overlay(alignment: .bottomTrailing) { Text("\(n)").font(.system(size: 11, weight: .semibold)).monospacedDigit().padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(.black.opacity(0.7))).padding(4) }
            VStack(alignment: .leading, spacing: 2) {
                TextField("Name", text: $name).textFieldStyle(.plain).font(.system(size: 14, weight: .semibold)).focused($writing).padding(.horizontal, 6).frame(height: 28).background(RoundedRectangle(cornerRadius: 6).fill(writing ? Color.glassButton : .clear)).padding(.horizontal, -6)
                    .onSubmit { Studio.shared.rename(x.id, name); writing = false }.onExitCommand { name = x.name; writing = false }.tip("Rename", off: writing)
                Text(looking ? "Looking at it…" : x.video.map { "Video · \(Studio.shared.clock($0))" } ?? (x.about.isEmpty ? x.file : x.about)).font(.system(size: 13)).foregroundStyle(Color.quiet).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button { Studio.shared.drop(x.id) } label: { Image(systemName: "trash").font(.system(size: 13)).frame(width: 32, height: 32).opacity(over ? 1 : 0.45) }.buttonStyle(Press()).tip("Remove").accessibilityLabel("Remove \(x.name)")
        }
        .padding(8).frame(height: 76).background(RoundedRectangle(cornerRadius: 12).fill(over ? Color.white.opacity(0.08) : .clear)).onHover { over = $0 }
        .onAppear { name = x.name }.onChange(of: x.name) { name = x.name }.onChange(of: writing) { if !writing { Studio.shared.rename(x.id, name) } }
    }
}

// MARK: the first time

struct Welcome: View {
    @State private var s = Studio.shared
    @State private var a = Access.shared
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("roger").font(.system(size: 22, weight: .heavy)).kerning(-0.5).shadow(color: .black.opacity(0.4), radius: 5, y: 2)
                Spacer()
                Ring().rotationEffect(.degrees(-9)).frame(width: 44, height: 44).shadow(color: .black.opacity(0.4), radius: 5, y: 2).accessibilityHidden(true)
            }.padding(.leading, Trial.margin + 4).padding(.trailing, Trial.margin).padding(.top, Trial.row)
            Spacer(minLength: 12)
            VStack(spacing: 0) {
                Text("Record, edit and export.\nJust by talking.").font(.system(size: 28, weight: .bold)).lineSpacing(2).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                // Roger edits with Claude: if there's none yet, the way in (the free credits, a license, or their own key)
                if a.brain == .roger { AccessBlock(start: { s.start() }).padding(.top, 22) }
                else { Button { s.start() } label: { Label("Record", systemImage: "circle.fill") }.buttonStyle(Big()).disabled(s.starting).padding(.top, 22) }
                if !s.cameraReady { Text("Your Mac will ask for the camera and the microphone").font(.system(size: 13)).foregroundStyle(Color.quiet).multilineTextAlignment(.center).padding(.top, 14) }
            }
            .padding(.horizontal, 28).padding(.top, 28).padding(.bottom, 24).frame(maxWidth: 480)
            .glass(UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28))
        }
        .foregroundStyle(Color.onGlass).animation(.soft, value: a.step).animation(.soft, value: s.cameraReady)
    }
}
/// The one thing to do on a screen: as wide as it is, white, with the red dot of recording when it records
struct Big: ButtonStyle { @Environment(\.isEnabled) private var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.labelStyle(Dotted()).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color(hex: "#141416")).frame(maxWidth: .infinity).frame(height: 50)
            .background(Capsule().fill(.white)).opacity(!on ? 0.5 : c.isPressed ? 0.85 : 1).contentShape(Rectangle())
    }
    struct Dotted: LabelStyle { func makeBody(configuration c: Configuration) -> some View { HStack(spacing: 10) { c.icon.font(.system(size: 11)).foregroundStyle(Color.rec); c.title } } }
}

// MARK: usage: which Claude

/// One question, once: how they'd feel without Roger. Three answers, or not now
struct PMFCard: View {
    @State private var s = Studio.shared
    var body: some View {
        VStack(spacing: 14) {
            Text("How would you feel if you could no longer use Roger?").font(.system(size: 17, weight: .semibold)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 8) {
                ForEach([("very", "Very disappointed"), ("somewhat", "Somewhat disappointed"), ("not", "Not disappointed")], id: \.0) { a in
                    Button { s.answerPMF(a.0) } label: { Text(a.1).frame(maxWidth: .infinity) }.buttonStyle(Pill(quiet: true))
                }
            }
            Button { s.answerPMF("skipped") } label: { Text("Not now").underline() }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Color.quiet)
        }.padding(24).frame(width: 340).glass(RoundedRectangle(cornerRadius: 18), opaque: true).shadow(color: .black.opacity(0.4), radius: 16, y: 12).padding(16)
    }
}
/// Everything that can be asked, by sections, with examples as one would say them
struct AskCard: View {
    var most: Double
    @State private var s = Studio.shared
    static let sections: [(String, [String])] = [
        ("While you record", ["here comes the best part, zoom in on my face", "let me say that again", "cut what I just said"]),
        ("Cuts", ["cut the last sentence", "put back what you cut at the start", "keep the silences", "add a pause after “ready”"]),
        ("Order", ["move my last sentence to the start", "hook: open with my best line"]),
        ("Zoom", ["zoom in when I say ramen", "a slow push-in on this sentence", "a punch-in here", "shake when I say boom", "zoom x3 here", "zoom every time I say Tokyo"]),
        ("You on screen", ["put me small in the bottom right", "half screen, me on top", "hide me while I explain the chart", "back to full screen"]),
        ("Background", ["a beach behind me", "dark blue background", "a photo of Tokyo behind me"]),
        ("Images and emoji", ["a photo of a sunset in a corner", "my logo top right", "🔥 when I say amazing", "🕶️ on my face"]),
        ("Text", ["add a title: My day", "a note at the bottom: link in bio", "list my three tips", "the title in yellow"]),
        ("Captions", ["captions at the top", "bigger captions", "yellow captions on black", "no captions", "it’s “Roger”, not “Rojer”"]),
        ("Color", ["black and white", "warmer", "a cinema look from here", "sepia", "vintage"]),
        ("Transitions", ["fade between parts", "start from black", "end fading to white"]),
        ("Your videos", ["put my intro video at the start", "add my outro at the end"]),
        ("Format and export", ["make it for LinkedIn", "make it for TikTok", "export the video"]),
        ("Before you record", ["next video: keep the fillers", "I’ll talk about three tips"]),
        ("Every video", ["always put my captions at the top", "new shortcut: my logo bottom right", "edit hook: make it 5 seconds"]),
        ("Roger itself", ["undo that", "show me the original", "open my videos", "new video", "use the other microphone", "I’ll speak French"]),
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("What can I ask?").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button { s.askOpen = false } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32) }.buttonStyle(Press()).tip("Close  Esc").accessibilityLabel("Close")
            }.padding(.leading, 24).padding(.trailing, 16).padding(.top, 16)
            (Text("In your own words, in any language. Hold ") + Text(Image(nsImage: Lesson.key("Space", fill: NSColor(white: 1, alpha: 0.16)))).baselineOffset(-5) + Text(" and say it, while recording or editing."))
                .font(.system(size: 13)).foregroundStyle(Color.quiet).lineSpacing(3).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 24).padding(.top, 2).padding(.bottom, 12)
            Rectangle().fill(Color.white.opacity(0.14)).frame(height: 0.5)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(AskCard.sections, id: \.0) { sec in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(sec.0).font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader)
                            VStack(alignment: .leading, spacing: 6) { ForEach(sec.1, id: \.self) { Text("“\($0)”").fixedSize(horizontal: false, vertical: true) } }
                                .font(.system(size: 13)).lineSpacing(2).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
                        }
                    }
                    Text("Not here? Ask anyway: if I can’t, I’ll tell you why.").font(.system(size: 13)).foregroundStyle(Color.quiet).frame(maxWidth: .infinity)
                }.padding(.horizontal, 20).padding(.vertical, 16)
            }.scrollIndicators(.visible).frame(maxHeight: min(560, max(200, most - 140)))
        }
        .frame(maxWidth: 420).glass(RoundedRectangle(cornerRadius: 18), opaque: true).shadow(color: .black.opacity(0.4), radius: 16, y: 12).padding(16)
    }
}
/// Which language they speak: Roger hears in it. Every one this Mac hears, searchable; asked when a video wasn't understood
struct LanguageCard: View {
    var most: Double
    @State private var s = Studio.shared
    @State private var all: [String] = Studio.languages
    @State private var find = ""
    @FocusState private var focus: Bool
    private var asked: Bool { s.languageAsked != nil }
    private var shown: [String] {
        let q = plain(find)
        return q.isEmpty ? all : all.filter { plain(Studio.languageName($0)).contains(q) || plain(Studio.nativeName($0)).contains(q) || $0.hasPrefix(q) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(asked ? "Which language do you speak?" : "Language").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button { s.languageOpen = false } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32) }.buttonStyle(Press()).tip("Close  Esc").accessibilityLabel("Close")
            }.padding(.leading, 24).padding(.trailing, 16).padding(.top, 16)
            Text(asked ? "I couldn’t understand this video. Choose your language and I’ll listen to it again." : "Roger listens to your videos in this language.")
                .font(.system(size: 13)).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 24).padding(.top, 2)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(Color.quiet)
                TextField("Search", text: $find).textFieldStyle(.plain).font(.system(size: 14)).focused($focus)
            }.padding(.horizontal, 12).frame(height: 36).background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.1))).padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 8)
            ScrollView {
                VStack(spacing: 0) {
                    if find.isEmpty, !asked { pick("auto", "Automatic", "Found in your first video") }
                    ForEach(shown, id: \.self) { l in pick(l, Studio.languageName(l), Studio.nativeName(l) == Studio.languageName(l) ? nil : Studio.nativeName(l)) }
                }.padding(.horizontal, 8).padding(.bottom, 10)
            }.frame(maxHeight: min(420, max(160, most - 170)))
        }
        .frame(maxWidth: 420).glass(RoundedRectangle(cornerRadius: 18), opaque: true).shadow(color: .black.opacity(0.4), radius: 16, y: 12).padding(16)
        .onAppear { focus = true }
        .task { all = await Studio.heardLanguages() }
    }
    private func pick(_ l: String, _ name: String, _ sub: String?) -> some View {
        Button { s.speak(l) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) { Text(name).font(.system(size: 14, weight: .medium)); if let sub { Text(sub).font(.system(size: 12)).foregroundStyle(Color.quiet) } }
                Spacer()
                if s.kept.lang == l, !asked { Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold)) }
            }.padding(.horizontal, 12).frame(minHeight: 40).contentShape(Rectangle())
        }.buttonStyle(Hover())
    }
}
/// A row of a list: lit under the pointer
struct Hover: ButtonStyle { @State private var over = false
    func makeBody(configuration c: Configuration) -> some View { c.label.background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(over || c.isPressed ? 0.08 : 0))).onHover { over = $0 } }
}
/// Starter's month as a bar: what's used of its credits
struct Credits: View {
    let used: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule().fill(used > 0.9 ? Color.notice : Color.white).frame(width: max(used > 0 ? 6 : 0, g.size.width * used))
            }
        }.frame(height: 6).animation(.soft, value: used).accessibilityLabel("\(Int((1 - used) * 100))% of this month’s credits left")
    }
}
/// Their key, for their other Macs: shown whole, copied with one click
struct KeyRow: View {
    let key: String
    @State private var copied = false
    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Your key, for your other Macs").font(.system(size: 13)).foregroundStyle(Color.quiet)
                Text(key).font(.system(size: 13, weight: .medium).monospaced()).textSelection(.enabled)
            }
            Spacer(minLength: 8)
            Button(copied ? "Copied" : "Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(key, forType: .string); copied = true }.buttonStyle(Act())
        }
    }
}
struct UsageCard: View {
    @State private var s = Studio.shared
    @State private var share = Measure.on
    @State private var acc = Access.shared
    private var roger: String {
        if acc.paid { return "\(acc.creditsLeft ?? 0) of \(acc.credits) credits left" + ((acc.mine?["email"]?.s).map { " · " + $0 } ?? "") }
        guard acc.freeState != nil else { return "Your free credits" }
        return acc.freeOn ? "\(acc.freeCreditsLeft) of \(acc.freeCredits) free credits left · about \(acc.freeMinutes) min" + (acc.expireLine.map { " · " + $0.lowercased() } ?? "") : Access.wayOn
    }
    private func claudeRow(_ icon: String, _ title: String, _ says: String, @ViewBuilder _ act: () -> some View) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 16)).frame(width: 40, height: 40).background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.1)))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(says).font(.system(size: 13)).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            act()
        }.padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 20).frame(minHeight: 76)
    }
    private var claudeCode: some View {
            HStack(spacing: 12) {
                Image(systemName: "terminal").font(.system(size: 16)).frame(width: 40, height: 40).background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.1)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Claude Code").font(.system(size: 14, weight: .semibold))
                    Text(says).font(.system(size: 13)).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                switch s.claude {
                case nil: ProgressView().controlSize(.small)
                case .on: HStack(spacing: 6) { Circle().fill(Color(hex: "#6ee798")).frame(width: 8, height: 8); Text("In use").font(.system(size: 13, weight: .medium)) }
                case .signedOut: Button("Check again") { s.checkClaude() }.buttonStyle(Act())
                case .missing: Button("Get it") { NSWorkspace.shared.open(URL(string: "https://claude.com/claude-code")!) }.buttonStyle(Act())
                }
            }.padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 20).frame(minHeight: 76)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Usage").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button { s.usageOpen = false } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32) }.buttonStyle(Press()).tip("Close  Esc").accessibilityLabel("Close")
            }.padding(.leading, 24).padding(.trailing, 16).padding(.top, 16).padding(.bottom, 4)
            // Which Claude edits: Claude Code (while Roger is made), their key, or Roger's (their free credits)
            switch acc.brain {
            case .code: claudeCode
            case .key: claudeRow("key", "Your Claude key", "No limits: Anthropic charges you for what Roger uses") { Button("Remove") { acc.removeKey() }.buttonStyle(Act()) }
            case .roger: if acc.step != .start { AccessBlock().frame(maxWidth: .infinity).padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 22) }
                         else if acc.paid {
                             claudeRow("sparkles", "Roger Starter", roger) { Button(acc.busy ? "Opening…" : "Manage") { acc.manage() }.buttonStyle(Act()).disabled(acc.busy).tip("Cancel, change your card or see invoices") }
                             Credits(used: acc.creditsUsed).padding(.leading, 76).padding(.trailing, 24).padding(.top, -10).padding(.bottom, 14)
                             if let k = acc.mine?["license_key"]?.s, !k.isEmpty { KeyRow(key: k).padding(.leading, 76).padding(.trailing, 24).padding(.bottom, 10) }
                             Text(acc.renewal).font(.system(size: 13)).foregroundStyle(Color.quiet).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 76).padding(.top, -12).padding(.bottom, 8)
                         }
                         else { claudeRow("sparkles", "Roger AI", roger) {
                             if acc.freeState != nil, !acc.freeOn { Button("Get Starter") { acc.buy(from: "usage") }.buttonStyle(Act()) }
                             else { Menu { Button("Get Starter · \(acc.credits) credits a month") { acc.buy(from: "more") }; Divider(); Button("Use my own Claude key") { acc.step = .key }; Button("I have a license key") { acc.step = .license } } label: { Text("More") }.menuStyle(.borderlessButton).fixedSize() }
                         } }
                         if acc.freeOn { Credits(used: 1 - Double(acc.freeCreditsLeft) / Double(max(1, acc.freeCredits))).padding(.leading, 76).padding(.trailing, 24).padding(.top, -10).padding(.bottom, 14) }
            case .none: claudeRow("exclamationmark.circle", "No Claude", "Roger needs Claude to edit") { EmptyView() }
            }
            Rectangle().fill(Color.white.opacity(0.14)).frame(height: 0.5)
            HStack(spacing: 12) {
                Image(systemName: "waveform.path.ecg").font(.system(size: 16)).frame(width: 40, height: 40).background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.1)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Help Roger improve").font(.system(size: 14, weight: .semibold))
                    Text("Shares errors and usage. Never your video, your voice or your words").font(.system(size: 13)).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 14) {
                        Button("Send feedback") { s.usageOpen = false; s.feedback() }.buttonStyle(.plain).underline()
                    }.font(.system(size: 13, weight: .medium)).padding(.top, 3)
                }
                Spacer(minLength: 8)
                Toggle("", isOn: $share).toggleStyle(.switch).controlSize(.small).labelsHidden().accessibilityLabel("Help Roger improve").onChange(of: share) { Measure.on = share }
            }.padding(.horizontal, 24).padding(.vertical, 18)
        }
        .frame(maxWidth: 420).glass(RoundedRectangle(cornerRadius: 18), opaque: true).shadow(color: .black.opacity(0.4), radius: 16, y: 12).padding(16)
        // What they have, as it is now: they may have bought or cancelled in the browser
        .task { await acc.load() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in if case .on? = s.claude {} else { s.checkClaude() } }
        .task { await acc.load() }
    }
    private var says: String {
        switch s.claude {
        case nil: return "Checking…"
        case .on(let plan): return plan.isEmpty ? "Your Claude account" : "Your Claude \(plan) plan"
        case .signedOut: return "Not signed in. Run “claude” in Terminal"
        case .missing: return "Not on this Mac"
        }
    }
}

// MARK: what we say to them

extension Color {
    #if DEBUG
    private static let tried = (ProcessInfo.processInfo.environment["ROGER_NOTICE"] ?? "#ff9f45,#2b1400,#2b1400,#ffffff").components(separatedBy: ",")
    static let notice = Color(hex: tried[0]), noticeInk = Color(hex: tried[1]), noticeAct = Color(hex: tried[2]), noticeActInk = Color(hex: tried[3])
    #else
    static let notice = Color(red: 1, green: 159 / 255, blue: 69 / 255), noticeInk = Color(red: 43 / 255, green: 20 / 255, blue: 0), noticeAct = noticeInk, noticeActInk = Color.white
    #endif
}
/// One line, whatever it says: the whole of it, in its card
struct NoticePill: View {
    @State private var all = Notices.shared
    @State var over = false
    var body: some View {
        if let n = all.now {
            HStack(spacing: 8) {
                // What it is, at a glance: a new version, or a word from Roger's team
                Tile(icon: n.action == "update" ? "lucide-refresh-cw" : "lucide-megaphone")
                Button { all.tapped(n) } label: { line(n).contentShape(Rectangle()) }
                    .buttonStyle(.plain).onHover { over = $0 }.accessibilityLabel(n.line).accessibilityHint(n.body.isEmpty ? "" : "Opens the whole message")
                // With more to read, what to do is in its card: the line is for saying it
                if !n.body.isEmpty { Button { all.tapped(n) } label: { Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).frame(width: 16, height: 28).contentShape(Rectangle()) }.buttonStyle(Press()).accessibilityHidden(true) }
                Spacer(minLength: 4)
                if !n.body.isEmpty { } else if n.action != "none" { Button(n.label) { all.act(n) }.buttonStyle(Act()).fixedSize() }
                Button { all.close(n) } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 28, height: 28).contentShape(Rectangle()) }.buttonStyle(Press()).tip("Close").accessibilityLabel("Close")
            }
            .foregroundStyle(Color.onGlass).padding(.leading, 6).padding(.trailing, 6).padding(.vertical, 6).frame(minHeight: 40).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: "#141416"))).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
            .compositingGroup().shadow(color: .black.opacity(0.35), radius: 8, y: 3)
            .onAppear { all.shown(n) }.id(n.id).transition(.drop)
        }
    }
}
extension NoticePill {
    /// A message is cut short when there's no room; an update says itself with its icon and its button, so rather than "…" it says nothing
    @ViewBuilder func line(_ n: Notice) -> some View {
        let t = Text(n.line).font(.system(size: 13, weight: .semibold)).underline(over && !n.body.isEmpty)
        if n.action == "update" { ViewThatFits(in: .horizontal) { t.lineLimit(1).fixedSize(); Color.clear.frame(width: 0, height: 1) } } else { t.lineLimit(1).truncationMode(.tail) }
    }
}
struct NoticeCard: View {
    let n: Notice
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Text(n.title.isEmpty ? n.line : n.title).font(.system(size: 17, weight: .semibold)).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                Spacer(minLength: 8)
                Button { Notices.shared.endReading() } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32) }.buttonStyle(Press()).tip("Close  Esc").accessibilityLabel("Close")
            }.padding(.leading, 24).padding(.trailing, 16).padding(.top, 16)
            ViewThatFits(in: .vertical) { text; ScrollView { text } }.frame(maxHeight: 320).fixedSize(horizontal: false, vertical: true)
            if n.action != "none" { HStack { Spacer(); Button(n.label) { Notices.shared.act(n) }.buttonStyle(Pill()) }.padding(.horizontal, 24).padding(.bottom, 24) }
        }
        .frame(maxWidth: 420).glass(RoundedRectangle(cornerRadius: 18), opaque: true).compositingGroup().shadow(color: .black.opacity(0.4), radius: 16, y: 12).padding(16)
    }
    private var text: some View { Text(n.body).font(.system(size: 14)).lineSpacing(4).foregroundStyle(Color.white.opacity(0.85)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 24) }
}
struct WritingCard: View {
    @State private var s = Studio.shared
    @FocusState private var at: Int?
    private func bind(_ k: WritableKeyPath<Studio.Writing, String>) -> Binding<String> { Binding(get: { s.writing?[keyPath: k] ?? "" }, set: { s.writing?[keyPath: k] = $0 }) }
    var body: some View {
        let w = s.writing ?? Studio.Writing()
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(w.kind == "missing" ? "Tell the team" : w.kind == "not_asked" ? "What did you ask for?" : "Send feedback").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button { s.endWriting() } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32) }.buttonStyle(Press()).tip("Close  Esc").accessibilityLabel("Close")
            }.padding(.trailing, -8)
            TextField("What works, what doesn’t, what you’d like…", text: bind(\.text), axis: .vertical).textFieldStyle(.plain).font(.system(size: 14)).lineLimit(5...9).focused($at, equals: 0).padding(12).background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.1)))
            TextField("Your email, if you’d like an answer", text: bind(\.email)).textFieldStyle(.plain).font(.system(size: 14)).focused($at, equals: 1).padding(.horizontal, 12).frame(height: 40).background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.1)))
            HStack(spacing: 12) {
                Text(w.failed ? "It didn’t send. Check your connection" : "Goes to Roger’s team, with the app’s version and your random id").font(.system(size: 13)).foregroundStyle(w.failed ? Color.notice : Color.quiet).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button { s.sendWriting() } label: { Text(w.sending ? "Sending…" : "Send") }.buttonStyle(Pill()).disabled(w.sending || w.text.trimmed.isEmpty).opacity(w.text.trimmed.isEmpty ? 0.45 : 1).fixedSize()
            }
        }
        .padding(24).frame(maxWidth: 420).glass(RoundedRectangle(cornerRadius: 18), opaque: true).compositingGroup().shadow(color: .black.opacity(0.4), radius: 16, y: 12).padding(16).onAppear { at = 0 }
    }
}
