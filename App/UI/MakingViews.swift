import AVFoundation
import SwiftUI

/// Coming out from under the "+ Video" pill, to its right, when there's a making of to see: our yellow, black letters
struct MakingPill: View {
    /// How much of it the "+ Video" pill covers
    static let under = 16.0
    @State private var s = Studio.shared
    @State private var over = false
    var body: some View {
        Button { s.openMaking() } label: {
            HStack(spacing: 6) {
                Lucide(name: "lucide-clapperboard", size: 15).accessibilityHidden(true)
                Text("Making of").font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(Color(hex: "#141416")).padding(.leading, 10 + MakingPill.under).padding(.trailing, 14).frame(height: 32)
            .background(UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: 12, topTrailingRadius: 12).fill(Color.learn))
            .overlay(UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: 12, topTrailingRadius: 12).fill(Color.black.opacity(over ? 0.06 : 0)))
        }
        .buttonStyle(Press()).onHover { over = $0 }.tip("You directed this. Watch how.").accessibilityLabel("Making of")
        .transition(.asymmetric(insertion: (Moves.still ? AnyTransition.opacity : AnyTransition.opacity.combined(with: .offset(x: -12))).animation(Moves.come), removal: AnyTransition.opacity.animation(Moves.go))).onAppear { s.makingOffered() }
    }
}

/// The making of, in its card: made the first time, then just shown
struct MakingCard: View {
    let most: Double
    @State private var s = Studio.shared
    @State private var anchor = Hold()
    private var isReady: Bool { if case .ready = s.making { return true }; return false }
    var body: some View {
        // As tall as there's room for, in the video's own shape
        let F = formatOf(s.take?.look ?? Look()), tall = min(640, max(280, most - 150)), wide = min(tall * F.w / F.h, 520), high = wide * F.h / F.w
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Making of").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button { s.closeMaking() } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32) }.buttonStyle(Press()).tip("Close  Esc").accessibilityLabel("Close")
            }.padding(.leading, 24).padding(.trailing, 16).padding(.top, 16).padding(.bottom, 12)
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.5))
                // While it's made: their video behind, out of focus
                if !isReady, let p = s.take?.file("poster.jpg"), let img = NSImage(contentsOf: p) {
                    Image(nsImage: img).resizable().scaledToFill().frame(width: wide, height: high).blur(radius: 18).overlay(Color.black.opacity(0.55)).clipShape(RoundedRectangle(cornerRadius: 12))
                }
                switch s.making {
                case .ready(let url): MakingPlayer(url: url).clipShape(RoundedRectangle(cornerRadius: 12))
                case .working(let p):
                    VStack(spacing: 14) {
                        ProgressView(value: p).progressViewStyle(.linear).tint(.white).frame(width: min(180, wide - 48))
                        Text(p < 0.5 ? "Putting your video together…" : "Making it… \(Int(p * 100))%").font(.system(size: 13)).foregroundStyle(Color.quiet).monospacedDigit()
                    }
                case .failed(let why):
                    VStack(spacing: 14) {
                        Text(why).font(.system(size: 14)).foregroundStyle(Color.quiet).multilineTextAlignment(.center).padding(.horizontal, 24)
                        Button("Try again") { s.making = .none; s.openMaking() }.buttonStyle(Act())
                    }
                case .none: ProgressView().controlSize(.small)
                }
            }
            .frame(width: wide, height: high).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            .padding(.horizontal, 24)
            HStack(spacing: 16) {
                Text("Every order you gave Roger, the moment it happened").font(.system(size: 13)).foregroundStyle(Color.quiet).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if isReady {
                    Button { s.shareMaking(anchor.view) } label: { Label("Share", systemImage: "square.and.arrow.up") }.buttonStyle(Pill())
                        .background(Anchor(hold: anchor)).tip("AirDrop, Messages, Mail…").accessibilityLabel("Share the making of").transition(.opacity)
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 14).frame(minHeight: 64)
        }
        .frame(width: wide + 48).glass(RoundedRectangle(cornerRadius: 18), opaque: true).compositingGroup().shadow(color: .black.opacity(0.4), radius: 16, y: 12).padding(16)
        .animation(.soft, value: s.making)
    }
}

/// The video: it plays as it opens and again from the start; a click stops it and starts it; where it is, a hair at the foot
struct MakingPlayer: View {
    let url: URL
    @State private var player = AVPlayer()
    @State private var playing = true
    @State private var at = 0.0
    @State private var over = false
    @State private var watch: Any?
    var body: some View {
        ZStack(alignment: .bottom) {
            PlayerLayer(player: player)
            if !playing { Image(systemName: "play.fill").font(.system(size: 22)).foregroundStyle(.white).frame(width: 56, height: 56).glass(Circle()).transition(.opacity.combined(with: .scale(scale: 0.9))) .frame(maxHeight: .infinity) }
            GeometryReader { g in Capsule().fill(Color.white.opacity(0.85)).frame(width: max(0, g.size.width * at), height: 3) }.frame(height: 3).opacity(over || !playing ? 1 : 0.5)
        }
        .contentShape(Rectangle()).onHover { over = $0 }
        .onTapGesture { playing.toggle(); if playing { player.play() } else { player.pause() } }
        .animation(.soft, value: playing)
        .onAppear {
            player.replaceCurrentItem(with: AVPlayerItem(url: url)); player.actionAtItemEnd = .none; player.play()
            NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { _ in player.seek(to: .zero); player.play() }
            watch = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { t in
                let d = player.currentItem?.duration.seconds ?? 0; at = d > 0 ? min(1, t.seconds / d) : 0
                if at > 0 { Studio.shared.makingWatched(at) }
            }
        }
        .onDisappear { player.pause(); if let w = watch { player.removeTimeObserver(w) }; watch = nil }
        .accessibilityLabel("Making of, playing").accessibilityAddTraits(.isButton)
    }
}
struct PlayerLayer: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> NSView {
        let v = NSView(); let l = AVPlayerLayer(player: player); l.videoGravity = .resizeAspect; v.wantsLayer = true; v.layer = l; return v
    }
    func updateNSView(_ v: NSView, context: Context) { (v.layer as? AVPlayerLayer)?.player = player }
}

/// Where the Mac's share menu comes out from: the button's own view
final class Hold { weak var view: NSView? }
struct Anchor: NSViewRepresentable {
    let hold: Hold
    func makeNSView(context: Context) -> NSView { let v = NSView(); hold.view = v; return v }
    func updateNSView(_ v: NSView, context: Context) { hold.view = v }
}
