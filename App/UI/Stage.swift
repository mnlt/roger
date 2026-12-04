import AVFoundation
import SwiftUI

/// The picture: the camera, the video, and over it what's drawn.
struct Stage: NSViewRepresentable {
    func makeNSView(context: Context) -> StageView { StageView(Studio.shared) }
    func updateNSView(_ v: StageView, context: Context) { v.refresh() }
}
final class StageView: NSView {
    private let studio: Studio, cam: AVCaptureVideoPreviewLayer, film: AVPlayerLayer, over = CALayer(), still = CALayer()
    private var link: CADisplayLink?, drawn = ""
    init(_ s: Studio) {
        studio = s; cam = AVCaptureVideoPreviewLayer(session: s.camera.session); film = AVPlayerLayer(player: s.player)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = CGColor(srgbRed: 14 / 255, green: 14 / 255, blue: 16 / 255, alpha: 1)
        cam.videoGravity = .resizeAspectFill; film.videoGravity = .resizeAspectFill; over.contentsGravity = .resizeAspectFill; over.contentsScale = 1
        over.minificationFilter = .trilinear
        still.contentsGravity = .resizeAspectFill
        for l in [cam, still, film, over] { layer?.addSublayer(l) }
        s.still = { [weak self] i in CATransaction.begin(); CATransaction.setDisableActions(true); self?.still.contents = i; CATransaction.commit() }
        NotificationCenter.default.addObserver(forName: .stage, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        refresh()
    }
    required init?(coder: NSCoder) { nil }
    override var mouseDownCanMoveWindow: Bool { false }   // only from here, by hand: what's over the picture never drags the window
    private var down: NSEvent?
    override func mouseDown(with e: NSEvent) { down = e }
    override func mouseDragged(with e: NSEvent) {
        guard let d = down, hypot(e.locationInWindow.x - d.locationInWindow.x, e.locationInWindow.y - d.locationInWindow.y) > 3 else { return }
        down = nil; window?.performDrag(with: d)
    }
    override func layout() { super.layout(); CATransaction.begin(); CATransaction.setDisableActions(true); for l in [cam, still, film, over] { l.frame = bounds }; CATransaction.commit() }
    override func viewDidMoveToWindow() {
        link?.invalidate(); link = nil
        guard window != nil else { return }
        link = displayLink(target: self, selector: #selector(frame(_:)))
        link?.add(to: .main, forMode: .common)
    }
    func refresh() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let rec = studio.state != .result && !studio.importing   // also while a take is polished: what there is in front of the camera, behind the veil
        cam.isHidden = !rec || !studio.cameraReady; film.isHidden = rec; still.isHidden = rec; over.isHidden = studio.canvasHidden
        if let c = cam.connection, c.isVideoMirroringSupported, c.automaticallyAdjustsVideoMirroring || !c.isVideoMirrored { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = true }
        CATransaction.commit()
        drawn = over.isHidden ? "" : drawn
    }
    @objc private func frame(_ l: CADisplayLink) {
        guard !studio.canvasHidden, let s = studio.scene, let t = studio.take else { return }
        // The frame on screen, as the export counts them
        // Their videos before and after: nothing of this one is drawn over them
        let at = ownTime(studio.now, studio.pasted) ?? -1
        if at < -0.01 || at > t.edit.out + 0.05 { if drawn != "none" { drawn = "none"; CATransaction.begin(); CATransaction.setDisableActions(true); over.contents = nil; CATransaction.commit() }; return }
        let now = (at * 30 + 0.01).rounded(.down) / 30 + 1e-6, key = "\(t.id)\(t.shown)\(s.look)\(s.key(now))"
        if key == drawn { return }
        drawn = key
        CATransaction.begin(); CATransaction.setDisableActions(true)
        over.contents = canvas(s.F.w, s.F.h) { s.draw($0, now) }
        CATransaction.commit()
    }
    override func mouseUp(with e: NSEvent) { if down != nil, e.clickCount == 1 { down = nil; if studio.menuOpen || studio.trayOpen { studio.menuOpen = false; studio.trayOpen = false } else { studio.toggle() } } }
}
