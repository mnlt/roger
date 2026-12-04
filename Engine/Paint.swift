import AVFoundation
import CoreImage
import Foundation

// A frame drawn from its sketch (Sketch.swift), and from nothing else: the frame of the take it names, and the
// pictures it names. Whatever isn't in the sketch can't change the picture.

/// The take's frames, read in order and each found by its place among them: the frame drawn is the frame the sketch
/// names. A frame read is known by the frame whose time is nearest (stamps gives the times a reader gives, to the
/// tick; nearest, so a tick either way couldn't make it another frame: they're 1/120 s apart at the closest)
final class Frames {
    private let asset: AVAsset, track: AVAssetTrack, times: [CMTime], seconds: [Double]
    private var reader: AVAssetReader?, out: AVAssetReaderTrackOutput?, next: CMSampleBuffer?
    private var current: (i: Int, px: CVPixelBuffer)?
    init(_ asset: AVAsset, _ track: AVAssetTrack, _ times: [CMTime]) { self.asset = asset; self.track = track; self.times = times; seconds = times.map(\.seconds) }
    deinit { reader?.cancelReading() }
    /// Which frame a time read is
    private func place(_ t: Double) -> Int {
        var lo = 0, hi = seconds.count
        while lo < hi { let m = (lo + hi) / 2; if seconds[m] < t { lo = m + 1 } else { hi = m } }
        if lo == seconds.count { return lo - 1 }
        return lo > 0 && t - seconds[lo - 1] < seconds[lo] - t ? lo - 1 : lo
    }
    /// From a quarter of a second before (where a reader starts is where it decodes from: not from the take's start)
    private func open(_ i: Int) throws {
        reader?.cancelReading()
        let r = try AVAssetReader(asset: asset)
        let o = AVAssetReaderTrackOutput(track: track, outputSettings: sdrFrames(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange))
        o.alwaysCopiesSampleData = false
        r.add(o)
        let from = max(0, seconds[i] - 0.25)
        if from > 0 { r.timeRange = CMTimeRange(start: CMTime(seconds: from, preferredTimescale: 600), duration: .positiveInfinity) }
        guard r.startReading() else { throw Fail("read: \(r.error?.localizedDescription ?? "?")") }
        reader = r; out = o; next = o.copyNextSampleBuffer(); current = nil
    }
    func frame(_ i: Int) throws -> CVPixelBuffer {
        if let c = current, c.i == i { return c.px }
        // Behind what's been read, or far ahead of it (going through what was cut was decoding it all to throw it
        // away: 1,645 frames read for 393 made): read again from there
        let behind = current.map { i < $0.i } ?? false
        let ahead = next.map { seconds[i] - CMSampleBufferGetPresentationTimeStamp($0).seconds > 2 } ?? true
        if reader == nil || behind || ahead { try open(i) }
        while let b = next {
            let n = place(CMSampleBufferGetPresentationTimeStamp(b).seconds)
            if n > i { break }
            next = out?.copyNextSampleBuffer()
            if n == i, let px = CMSampleBufferGetImageBuffer(b) { current = (n, px); return px }
        }
        throw Fail("a frame of the take wasn't found (\(i), \(String(format: "%.3f", seconds[i])) s)")
    }
}

/// What draws frames from their sketches: the pictures they name, made once
final class Painter {
    let story: Story, folder: URL, captions: URL?, fw: CGFloat, fh: CGFloat, box: CGRect
    private var pictures = [String: CIImage]()
    init(_ story: Story, _ spec: Spec, _ folder: URL, _ captions: URL?) {
        self.story = story; self.folder = folder; self.captions = captions
        fw = CGFloat(spec.w); fh = CGFloat(spec.h); box = CGRect(x: 0, y: 0, width: spec.w, height: spec.h)
    }
    /// Every picture the video will show, ready before the first frame (a picture read in the middle made that frame wait)
    func prepare() throws {
        for s in story.sketches {
            for l in s.layers + (s.box?.below ?? []) { if case .pic(let p) = l { _ = try load(folder.appendingPathComponent("pic-\(p.id).png")) } }
            for b in s.box?.backs ?? [] { _ = try Back.image(b.name, folder, box) }
        }
    }
    /// A drawing under the take (art/), or the captions' (their folder)
    private func picture(_ dir: URL?, _ name: String) -> CIImage {
        let key = (dir?.path ?? "") + "/" + name
        if let p = pictures[key] { return p }
        let p = dir.flatMap { CIImage(contentsOf: $0.appendingPathComponent(name)) } ?? CIImage.empty()
        pictures[key] = p
        return p
    }
    /// The frame, from its sketch and the frame of the take it names. frozen: a frame drawn before (a dissolve's)
    func draw(_ s: Sketch, _ px: CVPixelBuffer, _ frozen: (Int) throws -> CIImage) throws -> CIImage {
        let fw = fw, fh = fh, box = box, turn = story.turn
        var img = CIImage(cvPixelBuffer: px)
        if !turn.isIdentity { img = img.transformed(by: turn); img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY)) }
        if let g = s.grade { img = graded(img, g) }
        let w = img.extent.width, h = img.extent.height
        let c = s.cam
        let source = img
        img = img.clampedToExtent().transformed(by: CGAffineTransform(a: c.k, b: 0, c: 0, d: c.k, tx: c.fx, ty: fh - c.foot), highQualityDownsample: false).cropped(to: c.place)
        if c.around {
            // What the picture doesn't reach: itself, out of focus
            let small: CGFloat = 1 / 24
            let blur = source.clampedToExtent().transformed(by: CGAffineTransform(a: c.k * small, b: 0, c: 0, d: c.k * small, tx: c.fx * small, ty: (fh - c.foot) * small))
                .cropped(to: CGRect(x: 0, y: 0, width: fw * small, height: fh * small).insetBy(dx: -30, dy: -30)).clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 6])
                .transformed(by: CGAffineTransform(scaleX: 1 / small, y: 1 / small)).cropped(to: box)
            var around = blur
            for f in c.fills { around = faded(CIImage(color: colour(f.colour)).cropped(to: box), f.a).composited(over: around) }
            img = img.composited(over: around)
        }
        func put(_ p: PicSketch, _ under0: CIImage) throws -> CIImage {
            var under = under0
            let whole = try load(folder.appendingPathComponent("pic-\(p.id).png")), r = p.r, round = p.round, o = p.o
            if p.cut {
                let boxed = p.fill.map { rounded(r, round, colour($0)) }
                var one = boxed.map { drawn(whole, r.insetBy(dx: r.width * 0.09, dy: r.height * 0.09), p.crop).composited(over: $0) } ?? drawn(whole, r, p.crop)
                if round > 0.5 { one = masked(one, r, round) }
                func shaped(_ c: CIColor, _ a: CGFloat) -> CIImage { CIImage(color: c).cropped(to: r).applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: one]).applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: a)]) }
                // Its shadow and its edge follow its shape
                if p.shadow { under = softShadow(shaped(CIColor(red: 0, green: 0, blue: 0), 0.45 * o).transformed(by: CGAffineTransform(translationX: 0, y: -10)), 24, box).composited(over: under) }
                if !p.ring.isEmpty { under = faded(shaped(colour(p.ring), 1).applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: 8]), o).composited(over: under) }
                return faded(one, o).composited(over: under)
            }
            if p.shadow { under = softShadow(r.offsetBy(dx: 0, dy: -10), round, CIColor(red: 0, green: 0, blue: 0, alpha: 0.45 * o), 24, box).composited(over: under) }
            if !p.ring.isEmpty { under = faded(rounded(r.insetBy(dx: -8, dy: -8), round > 0.5 ? round + 8 : 0, colour(p.ring)), o).composited(over: under) }
            let one = drawn(whole, r, p.crop)
            return faded(p.mask.map { masked(one, r, $0) } ?? one, o).composited(over: under)
        }
        func layers(_ img: CIImage, _ list: [Layer]) throws -> CIImage {
            var img = img
            for l in list {
                switch l {
                case .pic(let p): img = try put(p, img)
                case .art(let a): img = drawn(picture(folder.appendingPathComponent("art"), a.png), a).composited(over: img)
                }
            }
            return img
        }
        if let b = s.box {
            var under = CIImage(color: CIColor(red: 0, green: 0, blue: 0)).cropped(to: box)
            if b.soft {
                // With no image: what they leave behind, dark and out of focus, still
                let one = max(fw / w, fh / h) / 24
                let soft = source.clampedToExtent().transformed(by: CGAffineTransform(a: one, b: 0, c: 0, d: one, tx: (fw / 24 - w * one) / 2, ty: (fh / 24 - h * one) / 2))
                    .cropped(to: CGRect(x: 0, y: 0, width: fw / 24, height: fh / 24).insetBy(dx: -30, dy: -30)).clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 7])
                    .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0.34, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0.34, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: 0.34, w: 0)])
                under = soft.transformed(by: CGAffineTransform(scaleX: 24, y: 24)).cropped(to: box)
            }
            for k in b.backs { under = faded(try Back.image(k.name, folder, box), k.a).composited(over: under) }
            under = try layers(under, b.below)
            if b.lift > 0 { under = softShadow(b.on.offsetBy(dx: 0, dy: -10), b.round, CIColor(red: 0, green: 0, blue: 0, alpha: 0.45 * b.lift), 24, box).composited(over: under) }
            if !b.ring.isEmpty { under = faded(rounded(b.on.insetBy(dx: -8 * b.grow, dy: -8 * b.grow), b.round > 0.5 ? b.round + 8 * b.grow : 0, colour(b.ring)), b.seen).composited(over: under) }
            if b.cam { under = faded(masked(img.cropped(to: b.on.insetBy(dx: -2, dy: -2)), b.on, b.round), b.seen).composited(over: under) }
            img = under
        }
        img = try layers(img, s.layers)
        for a in s.over { img = drawn(picture(captions, a.png), a).composited(over: img) }
        if let shot = s.shot { img = picture(captions, shot.png).transformed(by: CGAffineTransform(translationX: 0, y: shot.y)).composited(over: img) }
        img = try faded(img, s.fades, fw, box, frozen)
        return img.cropped(to: box)
    }
}

/// The frames a dissolve starts from, each kept as it was drawn (its own copy: the one drawn goes back to the pool
/// and is drawn into again, and a frame read from the buffer it's being drawn into never finished: the export hung
/// at 98% with an end screen)
final class Frozen {
    let needed: Set<Int>
    private var kept = [Int: CIImage]()
    private let ci: CIContext, space: CGColorSpace
    init(_ story: Story, _ ci: CIContext, _ space: CGColorSpace) {
        var n = Set<Int>()
        for s in story.sketches { for f in s.fades { if case .dissolve(let from, _) = f { n.insert(from) } } }
        needed = n; self.ci = ci; self.space = space
    }
    /// The frame n, once it's drawn (and finished on the GPU)
    func keep(_ n: Int, _ b: CVPixelBuffer) {
        let img = CIImage(cvPixelBuffer: b)
        kept[n] = ci.createCGImage(img, from: img.extent, format: .RGBA8, colorSpace: space).map { CIImage(cgImage: $0) } ?? img
    }
    func frame(_ n: Int) throws -> CIImage {
        guard let f = kept[n] else { throw Fail("a dissolve's first frame wasn't drawn (\(n))") }
        return f
    }
}
