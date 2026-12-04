import AVFoundation
import CoreImage
import CoreText

// The making of a video, drawn: the final with its captions, the take in a little window, and each order as a moment.
// Roger's own look: dark glass, white and greys; the logo's red only where it must be seen (the take, while it's heard).
// What goes in is decided by the app (App/Core/Making.swift).

private let LEAD = 0.4, TAIL = 0.3, AFTER = 1.5

/// The frames of a video, one after another from a moment on, upright
private final class Reel {
    let asset: AVAsset, track: AVAssetTrack, turn: CGAffineTransform
    private var reader: AVAssetReader?, out: AVAssetReaderTrackOutput?, next: CMSampleBuffer?, last: CIImage?
    /// The size the frames are asked for: as stored, only as big as where they're shown (nil: as they are)
    private var size: CGSize?
    /// cover: shown filling this (upright); read just big enough for it, not at the take's own size
    init(_ url: URL, cover: CGSize? = nil) async throws {
        asset = AVURLAsset(url: url)
        guard let t = try await asset.loadTracks(withMediaType: .video).first else { throw Fail("no video in \(url.lastPathComponent)") }
        track = t; turn = try await t.load(.preferredTransform)
        if let c = cover {
            let n = try await t.load(.naturalSize), up = n.applying(turn), w = abs(up.width), h = abs(up.height), k = max(c.width / w, c.height / h)
            // Even sizes, as 4:2:0 asks; never bigger than the take
            if k < 1 { size = CGSize(width: 2 * ceil(n.width * k / 2), height: 2 * ceil(n.height * k / 2)) }
        }
    }
    /// From here on
    func start(_ at: Double) throws {
        reader?.cancelReading()
        let r = try AVAssetReader(asset: asset)
        // In the decoder's own format (4:2:0), as Apple advises, not converted to 32-bit colour first
        let o = AVAssetReaderTrackOutput(track: track, outputSettings: sdrFrames(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, size))
        o.alwaysCopiesSampleData = false; r.add(o)
        r.timeRange = CMTimeRange(start: CMTime(seconds: max(0, at - 0.05), preferredTimescale: 600), duration: .positiveInfinity)
        guard r.startReading() else { throw Fail("read: \(r.error?.localizedDescription ?? "?")") }
        reader = r; out = o; next = o.copyNextSampleBuffer(); last = nil
    }
    /// The frame showing at t
    func at(_ t: Double) -> CIImage? {
        while let b = next {
            let pts = CMSampleBufferGetPresentationTimeStamp(b).seconds
            if pts > t + 0.5 / Double(FPS), last != nil { break }
            if let px = CMSampleBufferGetImageBuffer(b) { last = upright(CIImage(cvPixelBuffer: px)) }
            next = out?.copyNextSampleBuffer()
        }
        return last
    }
    /// One frame, alone
    func still(_ t: Double) async throws -> CIImage {
        let g = AVAssetImageGenerator(asset: asset); g.appliesPreferredTrackTransform = true
        g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
        return CIImage(cgImage: try await g.image(at: CMTime(seconds: max(0, t), preferredTimescale: 600)).image)
    }
    private func upright(_ i: CIImage) -> CIImage {
        if turn.isIdentity { return i }
        let r = i.transformed(by: turn); return r.transformed(by: CGAffineTransform(translationX: -r.extent.minX, y: -r.extent.minY))
    }
}

/// Where everything goes, for the video's size: as made for a tall one, from the bottom and the right
private struct Layout {
    let W: CGFloat, H: CGFloat, k: CGFloat
    init(_ w: CGFloat, _ h: CGFloat) { W = w; H = h; k = min(w, h) / 1080 }
    /// The take's little window (from the top left)
    var pip: CGRect { CGRect(x: W - 390 * k, y: 150 * k, width: 350 * k, height: 622 * k) }
    var line: CGFloat { H - 450 * k }
    var band: CGFloat { H - 400 * k }
    var words: CGFloat { H - 320 * k }
}

/// Letters and words, made once and kept. The overlay used to be drawn whole on the CPU every frame (1080×1920, then
/// sent to the GPU): 70% of the making of's work. Now shapes are made by the GPU as it renders, and only words are
/// drawn, small, the first time they're seen: the same word in the same letter and colour is never drawn twice
private final class Ink {
    private var fonts: [String: CTFont] = [:], words: [String: (CIImage, CGFloat)] = [:], marks: [String: CIImage] = [:]
    func font(_ size: CGFloat, _ weight: Int) -> CTFont {
        let key = "\(size) \(weight)"
        if let f = fonts[key] { return f }
        // The system's letter at that weight (its 'wght' axis), with Core Text: the same on a Mac and an iPhone
        let base = CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let d = CTFontDescriptorCreateCopyWithAttributes(CTFontCopyFontDescriptor(base), [kCTFontVariationAttribute: [0x77676874: weight]] as CFDictionary)
        let f = CTFontCreateWithFontDescriptor(d, size, nil)
        fonts[key] = f; return f
    }
    func width(_ t: String, _ f: CTFont) -> CGFloat { CGFloat(CTLineGetTypographicBounds(line(t, f, white(1)), nil, nil, nil)) }
    private func line(_ t: String, _ f: CTFont, _ c: CGColor) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [.init(kCTFontAttributeName as String): f, .init(kCTForegroundColorAttributeName as String): c]))
    }
    /// The words, set with their top left at (x, y) of a page H tall (from the top). Placed on whole pixels and drawn
    /// with the fraction inside, so the GPU never resamples them: as sharp as if drawn in place
    func text(_ t: String, _ f: CTFont, _ alpha: CGFloat, _ x: CGFloat, _ y: CGFloat, _ H: CGFloat) -> CIImage {
        let l = line(t, f, white(alpha))
        var asc: CGFloat = 0, desc: CGFloat = 0
        let w = CGFloat(CTLineGetTypographicBounds(l, &asc, &desc, nil)), base = H - (y + asc)
        let fx = x - floor(x), fy = base - floor(base)
        let key = "\(t)|\(CTFontGetSize(f))|\(CTFontCopyName(f, kCTFontPostScriptNameKey) as String? ?? "")|\(alpha)|\(Int(fx * 8))|\(Int(fy * 8))"
        let img = words[key]?.0 ?? {
            let pad = ceil(CTFontGetSize(f) * 0.3)
            let c = CGContext(data: nil, width: Int(ceil(w + 2 * pad + 1)), height: Int(ceil(asc + desc + 2 * pad + 1)), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.textPosition = CGPoint(x: pad + CGFloat(Int(fx * 8)) / 8, y: pad + CGFloat(Int(fy * 8)) / 8); CTLineDraw(l, c)
            let made = CIImage(cgImage: c.makeImage()!).transformed(by: CGAffineTransform(translationX: -pad, y: -pad))
            words[key] = (made, 0); return made
        }()
        return img.transformed(by: CGAffineTransform(translationX: floor(x), y: floor(base)))
    }
    /// A drawing kept by its name, made once
    func mark(_ key: String, _ make: () -> CIImage) -> CIImage { if let m = marks[key] { return m }; let m = make(); marks[key] = m; return m }
}
private func white(_ a: CGFloat) -> CGColor { CGColor(gray: 1, alpha: a) }
private func tint(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> CIColor { CIColor(red: r, green: g, blue: b, alpha: a, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)! }
/// A rounded box's edge, as a pen of that width draws it along the box
private func edge(_ r: CGRect, _ radius: CGFloat, _ width: CGFloat, _ c: CIColor) -> CIImage {
    func capped(_ q: CGRect, _ rr: CGFloat) -> CGFloat { max(0.01, min(rr, q.width / 2, q.height / 2)) }
    let o = r.insetBy(dx: -width / 2, dy: -width / 2), i = r.insetBy(dx: width / 2, dy: width / 2), ro = capped(r, radius) + width / 2
    return rounded(o, ro, c).applyingFilter("CISourceOutCompositing", parameters: [kCIInputBackgroundImageKey: rounded(i, max(0.01, capped(r, radius) - width / 2))])
}

/// What's drawn over a frame. Placed as a page is (from the top left); made of shapes the GPU makes and kept words
private struct Over {
    let L: Layout, ink: Ink
    var hold = false, t = 0.0, dim = 0.0, level = 0.0
    var editing = false                              // asked while editing: the window rests, and says so
    var words: [MakingWord] = [], heard = -1.0      // the order, and how far into it
    var done: Double? = nil                          // just after an order: how long since
    var ring: [Double]? = nil
    /// From the top left to how Core Image counts (from the bottom left)
    private func up(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: L.H - r.maxY, width: r.width, height: r.height) }
    private func box(_ r: CGRect, _ radius: CGFloat, _ c: CIColor) -> CIImage { rounded(up(r), max(0.01, min(radius, r.width / 2, r.height / 2)), c) }
    /// Roger's line: dark glass, a hair of white at its edge
    private func glass(_ r: CGRect, _ radius: CGFloat, _ a: CGFloat = 1) -> CIImage {
        let k = L.k, inner = r.insetBy(dx: k, dy: k)
        let hair = edge(up(inner), min(radius - k, inner.width / 2, inner.height / 2), 2 * k, tint(1, 1, 1, 34 / 255 * a))
        return hair.composited(over: box(r, radius, tint(28 / 255, 28 / 255, 31 / 255, 215 / 255 * a)))
    }
    // Split by what changes. Apple's advice, and what the good editors do: what doesn't change is drawn once and kept
    // as a picture (see bake in making); every frame only puts together a few pictures and what really moves.
    // Each layer keeps the order it had when it was all drawn at once: nothing moving lies under something fixed.

    /// Darker all round when it stops, never over the take's window
    func dimming(_ a: Double) -> CIImage {
        CIImage(color: tint(0, 0, 0, a)).cropped(to: CGRect(x: 0, y: 0, width: L.W, height: L.H))
            .applyingFilter("CISourceOutCompositing", parameters: [kCIInputBackgroundImageKey: box(L.pip, 28 * L.k, tint(1, 1, 1, 1))])
    }
    /// What stays the same through a whole moment: the window's edge, its label, and when it listens, the band and the pill
    func fixed() -> CIImage {
        let k = L.k, pip = L.pip, r28 = 28 * k
        var img = CIImage.empty()
        func put(_ x: CIImage) { img = x.composited(over: img) }
        // The take's window: asleep, darker and with a faint edge; heard, a clear white one
        if !hold { put(box(pip, r28, tint(10 / 255, 10 / 255, 12 / 255, 95 / 255))) }
        put(edge(up(pip.insetBy(dx: -2 * k, dy: -2 * k)), r28 + 2 * k, (hold ? 4 : 2) * k, tint(1, 1, 1, hold ? 235 / 255 : 60 / 255)))
        // Its label, recording (its dot moves: it's drawn with what moves, beside the word, never under it)
        let f24 = ink.font(24 * k, 560), label = editing ? "Editing" : "Recorded", lw = ink.width(label, f24) + 64 * k
        put(glass(CGRect(x: pip.minX + 14 * k, y: pip.minY + 14 * k, width: lw, height: 44 * k), 14 * k))
        put(ink.text(label, f24, hold ? 242 / 255 : 150 / 255, pip.minX + 54 * k, pip.minY + 21 * k, L.H))
        if hold {
            // Low, a dark band so what's said reads over anything
            let top = L.H - L.band
            put(CIFilter(name: "CILinearGradient", parameters: ["inputPoint0": CIVector(x: 0, y: top), "inputPoint1": CIVector(x: 0, y: top - 85 * k),
                "inputColor0": tint(6 / 255, 6 / 255, 8 / 255, 0), "inputColor1": tint(6 / 255, 6 / 255, 8 / 255, 220 / 255)])!.outputImage!.cropped(to: CGRect(x: 0, y: 0, width: L.W, height: top)))
            // Roger's line, at the bottom, listening (its bars move: drawn with what moves, left of the word)
            let f = ink.font(30 * k, 560), text = "Listening…", w = ink.width(text, f) + 110 * k, x0 = (L.W - w) / 2
            put(glass(CGRect(x: x0, y: L.line, width: w, height: 84 * k), 26 * k))
            put(ink.text(text, f, 242 / 255, x0 + 82 * k, L.line + 21 * k, L.H))
        }
        return img
    }
    /// Hey Roger: and what's said, lit as it's said; what isn't said yet isn't there; three lines, the first ones going up and out.
    /// It changes only when a word comes or is lit: its key says which, so it's drawn again only then
    func said() -> (key: String, image: CIImage) {
        let k = L.k, f = ink.font(50 * k, 640), gap = ink.width(" ", f), left = 56 * k
        var placed: [(String, CGFloat, Int, CGFloat)] = [], x = left, row = 0
        let pre = "Hey Roger:"; placed.append((pre, x, 0, 150 / 255)); x += ink.width(pre, f) + gap
        let lit = words.lastIndex { heard >= $0.t } ?? -1
        var shown = 0
        for (i, w) in words.enumerated() {
            if heard < w.t - 0.02 { break }
            let wl = ink.width(w.text, f)
            if x + wl > L.W - left, x > left { x = left; row += 1 }
            placed.append((w.text, x, row, i == lit ? 1 : 118 / 255)); x += wl + gap; shown += 1
        }
        let first = max(0, row - 2)
        var img = CIImage.empty()
        for (w, x0, r, a) in placed where r >= first { img = ink.text(w, f, a, x0, L.words + CGFloat(r - first) * 66 * k, L.H).composited(over: img) }
        return ("\(shown) \(lit)", img)
    }
    /// What moves every frame: the label's dot, the bars as it hears, and just after an order, the change pointed at and done
    func moving() -> CIImage {
        let k = L.k, pip = L.pip
        var img = CIImage.empty()
        func put(_ x: CIImage) { img = x.composited(over: img) }
        let beat = hold ? 0.45 + 0.55 * (0.5 + 0.5 * cos(t * 2 * .pi / 1.6)) : 1
        put(box(CGRect(x: pip.minX + 32 * k, y: pip.minY + 30 * k, width: 12 * k, height: 12 * k), 6 * k, hold ? tint(1, 59 / 255, 48 / 255, beat) : tint(1, 1, 1, 110 / 255)))
        if hold {
            let f = ink.font(30 * k, 560), w = ink.width("Listening…", f) + 110 * k, x0 = (L.W - w) / 2
            for (i, s) in [0.6, 1, 0.8, 0.5].enumerated() {
                let h = (10 + min(1, level * 1.6) * 30 * s * (0.75 + 0.25 * sin(t * 11 + Double(i) * 1.9))) * k
                put(box(CGRect(x: x0 + (30 + Double(i) * 12) * k, y: L.line + 42 * k - h / 2, width: 6 * k, height: h), 3 * k, tint(1, 1, 1, 242 / 255)))
            }
        }
        if let d = done {
            // The change, pointed at for a moment; and done
            if let r = ring, d >= 0.08, d <= 1 {
                let q = (d - 0.08) / 0.92, grow = 14 * k * q
                let b = CGRect(x: r[0] - grow, y: r[1] - grow, width: r[2] - r[0] + 2 * grow, height: r[3] - r[1] + 2 * grow)
                put(edge(up(b), min(34 * k, b.width / 2, b.height / 2), 6 * k, tint(1, 1, 1, 235 / 255 * pow(1 - q, 1.4))))
            }
            let a = min(1, d / 0.15) * (d < AFTER - 0.35 ? 1 : max(0, (AFTER - d) / 0.35))
            if a > 0.01 {
                let f = ink.font(30 * k, 560), text = "Done", w = ink.width(text, f) + 100 * k, x0 = (L.W - w) / 2
                put(glass(CGRect(x: x0, y: L.line, width: w, height: 84 * k), 26 * k, a))
                // The tick, drawn once
                let tick = ink.mark("tick \(k)") {
                    let c = CGContext(data: nil, width: Int(ceil(40 * k)), height: Int(ceil(40 * k)), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                    c.translateBy(x: 0, y: 40 * k); c.scaleBy(x: 1, y: -1)
                    c.move(to: CGPoint(x: 8 * k, y: 20 * k)); c.addLine(to: CGPoint(x: 17 * k, y: 29 * k)); c.addLine(to: CGPoint(x: 33 * k, y: 11 * k))
                    c.setStrokeColor(white(242 / 255)); c.setLineWidth(5 * k); c.setLineCap(.round); c.setLineJoin(.round); c.strokePath()
                    return CIImage(cgImage: c.makeImage()!)
                }
                // Its box's top left, from the top: (x0 + 26k, line + 24k)
                put(faded(tick.transformed(by: CGAffineTransform(translationX: x0 + 26 * k, y: L.H - (L.line + 24 * k) - 40 * k)), Double(a)))
                put(faded(ink.text(text, f, 242 / 255, x0 + 76 * k, L.line + 21 * k, L.H), Double(a)))
            }
        }
        return img
    }
}

/// A short tone, rising: it's listening; a soft pop: it's done
private func tone(_ parts: [(Double, Double)], _ vol: Float, fadeIn: Double, fadeOutFrom: Double, rate: Double) -> [Float] {
    var out: [Float] = []
    for (f, d) in parts { for i in 0..<Int(d * rate) { out.append(Float(sin(2 * .pi * f * Double(i) / rate))) } }
    let n = Double(out.count) / rate
    for i in out.indices {
        let t = Double(i) / rate
        let a = min(1, fadeIn > 0 ? t / fadeIn : 1) * (t < fadeOutFrom ? 1 : max(0, (n - t) / max(0.001, n - fadeOutFrom)))
        out[i] *= vol * Float(a)
    }
    return out
}

func making(_ m: MakingSpec) async throws {
    let stages = Stages()
    let fin = try await Reel(URL(fileURLWithPath: m.final))
    let size = try await fin.track.load(.naturalSize), W = Int(size.width), H = Int(size.height), L = Layout(CGFloat(W), CGFloat(H))
    // The take is only ever seen in its little window
    let raw = try await Reel(URL(fileURLWithPath: m.raw), cover: L.pip.size)
    // The videos as they were before something asked while editing, opened once each (the finished one is fin)
    var others: [String: Reel] = [:]
    for v in Set(m.pieces.compactMap(\.video)) { others[v] = try await Reel(URL(fileURLWithPath: v)) }
    func reel(_ p: MakingPiece) -> Reel { p.video.flatMap { others[$0] } ?? fin }
    let rate = 48000.0
    // Only the stretches that sound are read, never a whole take: the final's and the take's sound were both in memory
    let finTrack = try? await fin.asset.loadTracks(withMediaType: .audio).first, rawTrack = try? await raw.asset.loadTracks(withMediaType: .audio).first
    var finEnd = 0.0, rawEnd = 0.0
    if let t = finTrack { finEnd = try await t.load(.timeRange).end.seconds }
    if let t = rawTrack { rawEnd = try await t.load(.timeRange).end.seconds }
    /// From a to b (seconds), no further than its sound goes, as before
    func slice(_ asset: AVAsset, _ track: AVAssetTrack?, _ end: Double, _ a: Double, _ b: Double) throws -> [Float] {
        try stages.time("sound") { try readSpan(asset, track, max(0, Int(a * rate)), min(Int(end * rate), Int(b * rate)), rate: rate) }
    }
    let chime = tone([(740, 0.09), (1110, 0.14)], 0.18, fadeIn: 0.004, fadeOutFrom: 0.14, rate: rate)
    let pop = tone([(560, 0.16)], 0.35, fadeIn: 0.004, fadeOutFrom: 0.015, rate: rate)
    // The sound, piece after piece; and how long each piece is
    var sound: [Float] = [], lengths: [Double] = [], voices: [[Float]] = []
    for p in m.pieces {
        if p.kind == "hold" {
            var v: [Float] = []
            // Asked while editing: its own sound
            if let f = p.voice {
                let a = AVURLAsset(url: URL(fileURLWithPath: f)), tr = try? await a.loadTracks(withMediaType: .audio).first
                if let tr { let end = try await tr.load(.timeRange).end.seconds; v = try slice(a, tr, end, 0, end) }
                let f2 = min(960, v.count / 2)
                for i in 0..<f2 { let x = Float(i) / Float(f2); v[i] *= x; v[v.count - 1 - i] *= x }
            }
            for s in p.spans ?? [] {
                var part = try slice(raw.asset, rawTrack, rawEnd, s[0], s[1]); let f = min(960, part.count / 2)
                for i in 0..<f { let a = Float(i) / Float(f); part[i] *= a; part[part.count - 1 - i] *= a }
                v += part
            }
            voices.append(v)
            let d = LEAD + Double(v.count) / rate + TAIL; var here = [Float](repeating: 0, count: Int(d * rate))
            for (i, x) in chime.enumerated() where i < here.count { here[i] += x }
            for (i, x) in v.enumerated() where Int(LEAD * rate) + i < here.count { here[Int(LEAD * rate) + i] += x }
            lengths.append(d); sound += here
        } else {
            let r = reel(p), track = r === fin ? finTrack : try? await r.asset.loadTracks(withMediaType: .audio).first
            let end = r === fin ? finEnd : (track == nil ? 0 : try await track!.load(.timeRange).end.seconds)
            var here = try slice(r.asset, track, end, p.f0, p.f1); here += [Float](repeating: 0, count: max(0, Int((p.f1 - p.f0) * rate) - here.count))
            if p.after == true { for (i, x) in pop.enumerated() where Int(0.06 * rate) + i < here.count { here[Int(0.06 * rate) + i] += x } }
            voices.append([]); lengths.append(p.f1 - p.f0); sound += here
        }
    }
    let total = lengths.reduce(0, +), frames = max(1, Int((total * Double(FPS)).rounded()))
    if sound.count > frames * Int(rate) / FPS { sound.removeLast(sound.count - frames * Int(rate) / FPS) }

    // The writer, as the render's
    let outURL = URL(fileURLWithPath: m.out), part = outURL.deletingLastPathComponent().appendingPathComponent("." + outURL.lastPathComponent)
    try? FileManager.default.removeItem(at: part)
    let writer = try AVAssetWriter(outputURL: part, fileType: .mp4)
    let vin = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
        AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: W * H * 48 / 7, AVVideoExpectedSourceFrameRateKey: FPS, AVVideoMaxKeyFrameIntervalKey: FPS * 2]])
    vin.expectsMediaDataInRealTime = false
    let pool = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vin, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: OUT_FORMAT, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H, kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]])
    let ain = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 160_000])
    ain.expectsMediaDataInRealTime = false
    writer.add(vin); writer.add(ain)
    guard writer.startWriting() else { throw Fail("write: \(writer.error?.localizedDescription ?? "?")") }
    writer.startSession(atSourceTime: .zero)
    func wait(_ i: AVAssetWriterInput) throws { while !i.isReadyForMoreMediaData { if writer.status == .failed { throw Fail("write: \(writer.error?.localizedDescription ?? "?")") }; usleep(1500) } }
    let soundDone = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var soundError: Error?
    let pcm = sound
    Thread.detachNewThread {
        defer { ain.markAsFinished(); soundDone.signal() }
        do {
            var asbd = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
            var fmt: CMAudioFormatDescription?
            CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &fmt)
            var at = 0
            while at < pcm.count {
                let n = min(4800, pcm.count - at); try wait(ain)
                var block: CMBlockBuffer?
                CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: n * 4, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: n * 4, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
                pcm.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress! + at * 4, blockBuffer: block!, offsetIntoDestination: 0, dataLength: n * 4) }
                var sb: CMSampleBuffer?
                CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block!, formatDescription: fmt!, sampleCount: n, presentationTimeStamp: CMTime(value: CMTimeValue(at), timescale: 48000), packetDescriptions: nil, sampleBufferOut: &sb)
                if !ain.append(sb!) { throw Fail("write: \(writer.error?.localizedDescription ?? "?")") }
                at += n
            }
        } catch { soundError = error }
    }

    let ci = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, .cacheIntermediates: false, .name: "making"])
    let bt709 = CGColorSpace(name: CGColorSpace.itur_709)!
    let flight = InFlight(ci, stages) { b, at in
        try stages.time("writer") { try wait(vin) }
        if !pool.append(b, withPresentationTime: at) { throw Fail("write: \(writer.error?.localizedDescription ?? "?")") }
    }
    let ink = Ink()
    let box = CGRect(x: 0, y: 0, width: W, height: H), pip = L.pip, k = L.k
    let pipCI = CGRect(x: pip.minX, y: L.H - pip.maxY, width: pip.width, height: pip.height)
    // Worked out small: it's blurred again every frame, and at full size it was most of the GPU's work
    let shadow = softShadow(pipCI.offsetBy(dx: 0, dy: -14 * k), 30 * k, CIColor(red: 0, green: 0, blue: 0, alpha: 150 / 255), 22 * k, box)
    /// The take, filling its window
    func inWindow(_ img: CIImage) -> CIImage {
        let e = img.extent, s = max(pip.width / e.width, pip.height / e.height)
        let t = img.transformed(by: CGAffineTransform(scaleX: s, y: s)).transformed(by: CGAffineTransform(translationX: pipCI.midX - e.width * s / 2 - e.minX * s, y: pipCI.midY - e.height * s / 2 - e.minY * s))
        return masked(t.cropped(to: pipCI), pipCI, 28 * k)
    }
    func fill(_ img: CIImage) -> CIImage {
        let e = img.extent, s = max(L.W / e.width, L.H / e.height)
        return img.transformed(by: CGAffineTransform(scaleX: s, y: s)).transformed(by: CGAffineTransform(translationX: (L.W - e.width * s) / 2, y: (L.H - e.height * s) / 2)).cropped(to: box)
    }
    let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    /// Drawn once and kept as a picture the GPU reads as it is (an IOSurface, no copies): what doesn't change
    /// in a moment isn't worked out again for each of its frames and each of its two million pixels
    /// Only as big as what's in it: what's said is a strip at the bottom, not the whole screen
    func bake(_ img: CIImage) throws -> CIImage {
        let r = img.extent.intersection(box).integral
        if r.isEmpty || r.isNull { return CIImage.empty() }
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(r.width), Int(r.height), kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]] as CFDictionary, &pb)
        guard let b = pb else { throw Fail("memory") }
        stages.time("bake") { ci.render(img.transformed(by: CGAffineTransform(translationX: -r.minX, y: -r.minY)), to: b, bounds: CGRect(origin: .zero, size: r.size), colorSpace: srgb) }
        return CIImage(cvPixelBuffer: b, options: [.colorSpace: srgb]).transformed(by: CGAffineTransform(translationX: r.minX, y: r.minY))
    }
    func frame(_ made: @autoclosure () -> CIImage, _ n: Int) throws {
        try autoreleasepool {
            let img = stages.time("graph") { made().cropped(to: box) }
            var dst: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool.pixelBufferPool!, &dst)
            guard let d = dst else { throw Fail("memory") }
            CVBufferSetAttachment(d, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
            CVBufferSetAttachment(d, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, .shouldPropagate)
            CVBufferSetAttachment(d, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
            // On the GPU while the next frame is prepared; it reaches the writer once drawn, in order
            try flight.draw(img, into: d, box, bt709, at: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(FPS)))
        }
        if n % 8 == 0, !m.progress.isEmpty { try? String(Double(n) / Double(frames)).write(toFile: m.progress, atomically: true, encoding: .utf8) }
    }
    var n = 0
    for (pi, p) in m.pieces.enumerated() {
        let count = Int((lengths[pi] * Double(FPS)).rounded())
        var o = Over(L: L, ink: ink)
        if p.kind == "hold" {
            // Stopped where it goes; Roger listens; the order, as Roger would leave it
            let still = fill(try await stages.time("stills") { try await reel(p).still(p.f0) }), spans = p.spans ?? [], voice = voices[pi]
            var starts: [Double] = [], acc = 0.0
            for s in spans { starts.append(acc); acc += s[1] - s[0] }
            o.hold = true; o.words = p.words ?? []; o.editing = p.voice != nil
            // Fixed for the whole moment: the frozen frame with its shadow, darkened; and the window's edge, label, band and pill
            let under = shadow.composited(over: still), darkened = try bake(o.dimming(95 / 255).composited(over: under)), fixed = try bake(o.fixed())
            var saidKey = "", saidImage = CIImage.empty()
            var at = -1
            let first = try await stages.time("stills") { try await raw.still(spans.first?[0] ?? p.idle) }
            let film = try await p.film.asyncMap { try await Reel(URL(fileURLWithPath: $0), cover: L.pip.size) }
            let filmFirst = try await film?.still(0)
            for i in 0..<count {
                let t = Double(i) / Double(FPS), v = t - LEAD
                // Which stretch of the take, and where in it
                var take = first
                // Asked while editing: no picture of them then, so the window plays what they were watching, from where
                // they asked, while their voice is heard
                if spans.isEmpty, p.voice != nil {
                    if let f = film {
                        // Their face as they asked: until the camera woke up, its first picture
                        if at < 0 { try stages.time("decode") { try f.start(0) }; at = 0 }
                        take = stages.time("decode") { f.at(max(0, v - (p.filmAt ?? 0))) } ?? filmFirst ?? first
                    } else {
                        if at < 0 { try stages.time("decode") { try raw.start(p.idle) }; at = 0 }
                        if v >= 0 { take = stages.time("decode") { raw.at(p.idle + v) } ?? first }
                    }
                }
                if !spans.isEmpty {
                    let j = max(0, min(spans.count - 1, (starts.lastIndex { v >= $0 }) ?? 0)), src = spans[j][0] + min(spans[j][1] - spans[j][0], max(0, v - starts[j]))
                    if j != at { try stages.time("decode") { try raw.start(spans[j][0]) }; at = j }
                    if v >= 0 { take = stages.time("decode") { raw.at(src) } ?? first }
                }
                let a = max(0, Int(v * rate)), b = min(voice.count, a + Int(rate) / FPS)
                let level = a < b ? Double(sqrt(voice[a..<b].reduce(0) { $0 + $1 * $1 } / Float(b - a))) * 32768 / 1100 : 0
                o.t = t; o.dim = 95 / 255 * min(1, t / 0.2); o.heard = v; o.level = v >= 0 && v < (spans.isEmpty ? Double(voice.count) / rate : acc) ? min(1, level) : 0
                // What's said is drawn again only when a word comes or is lit
                let said = o.said(); if said.key != saidKey { saidKey = said.key; saidImage = try bake(said.image) }
                let back = o.dim < 95 / 255 ? o.dimming(o.dim).composited(over: under) : darkened
                try frame(o.moving().composited(over: saidImage.composited(over: fixed.composited(over: inWindow(take).composited(over: back)))), n); n += 1
            }
        } else {
            // It plays; the window rests on the last thing heard; just after an order, the change pointed at and done
            let fin = reel(p)
            try stages.time("decode") { try fin.start(p.f0) }
            let rest = try await stages.time("stills") { try await raw.still(p.idle) }
            o.ring = p.ring
            // Fixed for the whole moment: the window, resting on the last thing heard, with its shadow, edge and label
            let fixed = try bake(o.fixed().composited(over: inWindow(rest).composited(over: shadow)))
            for i in 0..<count {
                let t = Double(i) / Double(FPS)
                o.t = t; o.done = p.after == true && t < AFTER ? t : nil
                let shown = stages.time("decode") { fin.at(p.f0 + t) }
                try frame(o.moving().composited(over: fixed.composited(over: fill(shown ?? CIImage.empty()))), n); n += 1
            }
        }
    }
    try flight.finish()
    vin.markAsFinished()
    while soundDone.wait(timeout: .now()) == .timedOut { try await Task.sleep(nanoseconds: 2_000_000) }
    if let e = soundError { throw e }
    writer.endSession(atSourceTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(FPS)))
    await writer.finishWriting()
    if writer.status != .completed { throw Fail("write: \(writer.error?.localizedDescription ?? "?")") }
    try? FileManager.default.removeItem(at: outURL)
    try FileManager.default.moveItem(at: part, to: outURL)
    stages.report("making-of")
}

extension Optional {
    func asyncMap<T>(_ f: (Wrapped) async throws -> T) async rethrows -> T? { if let x = self { return try await f(x) }; return nil }
}
