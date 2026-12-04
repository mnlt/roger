import AppKit
import SwiftUI

// Tooltips: what it does, and its key. At once, both ways; a click, a key or a scroll takes them away until the pointer comes back.

@MainActor @Observable final class Tips {
    static let shared = Tips()
    struct Tip: Equatable { var id: UUID; var text: String; var key: String; var frame: CGRect; var gap: Double }
    private(set) var now: Tip?
    #if DEBUG
    @ObservationIgnored var known: [String: () -> Void] = [:]   // a check opens them by name
    #endif
    func show(_ t: Tip) { now = t }
    func hide(_ id: UUID? = nil) { if now != nil, id == nil || now?.id == id { now = nil } }
    private init() {
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]) { e in MainActor.assumeIsolated { Tips.shared.hide() }; return e }
        for n in [NSApplication.didResignActiveNotification, NSWindow.didResizeNotification] { NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Tips.shared.hide() } } }
    }
}
private struct TipOn: ViewModifier {
    let text: String, off: Bool, gap: Double
    @State private var id = UUID()
    @State private var frame = CGRect.zero
    @State private var over = false
    private func show() {
        // Two spaces before its key
        let p = text.components(separatedBy: "  ")
        Tips.shared.show(.init(id: id, text: p[0], key: p.count > 1 ? p[1] : "", frame: frame, gap: gap))
    }
    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("root")) } action: { frame = $0; if Tips.shared.now?.id == id { show() } }
            .onHover { over = $0; if $0, !off, !text.isEmpty, NSEvent.pressedMouseButtons == 0 { show() } else { Tips.shared.hide(id) } }
            .onChange(of: text) { if Tips.shared.now?.id == id { show() } }
            .onChange(of: off) { if off { Tips.shared.hide(id) } }
            #if DEBUG
            .onAppear { Tips.shared.known[text] = show }
            #endif
            .onDisappear { Tips.shared.hide(id) }
            .accessibilityHint(text.components(separatedBy: "  ")[0])
    }
}
extension View {
    /// "What it does  Key". off: what it opens is open
    func tip(_ text: String, off: Bool = false, gap: Double = 10) -> some View { modifier(TipOn(text: text, off: off, gap: gap)) }
}
/// Over everything: above what it's on, or below when there's no room; never out of the window
struct TipLayer: View {
    @State private var tips = Tips.shared
    @State private var size = CGSize.zero
    var body: some View {
        GeometryReader { g in
            if let t = tips.now {
                let mid = t.frame.midX, left = min(max(8, mid - size.width / 2), max(8, g.size.width - size.width - 8)), below = t.frame.minY - t.gap - size.height < 8
                HStack(spacing: 8) {
                    Text(t.text).font(.system(size: 13, weight: .medium)).lineLimit(4).frame(width: widthOf(t.text, Face(weight: 500), 13) > 230 ? min(236, g.size.width - 40) : nil, alignment: .leading).fixedSize(horizontal: widthOf(t.text, Face(weight: 500), 13) <= 230, vertical: true)
                    if !t.key.isEmpty { Text(t.key).font(.system(size: 12, weight: .medium)).padding(.horizontal, 5).frame(minWidth: 20, minHeight: 18).background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.18))) }
                }
                .foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8).fill(.black))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.white.opacity(0.2), lineWidth: 0.5))
                .overlay(alignment: below ? .topLeading : .bottomLeading) { Rectangle().fill(.black).frame(width: 8, height: 8).rotationEffect(.degrees(45)).offset(x: min(max(12, mid - left), max(12, size.width - 12)) - 4, y: below ? -3.5 : 3.5) }
                .shadow(color: .black.opacity(0.35), radius: 10, y: 6)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                .offset(x: left, y: below ? t.frame.maxY + t.gap : t.frame.minY - t.gap - size.height)
                .opacity(size == .zero ? 0 : 1)
                .transaction { $0.animation = nil }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
