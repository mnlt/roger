import AVFoundation
import CoreImage
import Foundation

// A frame is made in two steps. First what it is, its sketch: which frame of the take, how close and where, every
// picture and drawing with its place and how clear it is, the grade, the fades. Then it's drawn from its sketch and
// nothing else (Paint.swift): the drawing can't read anything the sketch doesn't hold. So two frames with the same
// sketch are the same picture, and that's what lets a video made in pieces (Parts.swift) keep every piece whose
// frames are all the same and make again only the rest (as Nuke keys a frame by a hash of everything it's made of).
// Everything that carries from one frame to the next (the springs, what's coming in and going out) is worked out
// here, from the first frame, before anything is read or drawn.

// The numbers in a sketch are the numbers drawn, exactly: rounded "far below what can be seen", the same video
// came out a little different from what the engine drew before (on every frame: a whole frame moved by a 500th of
// a pixel is a step of colour here and there), and a frame after a cut isn't the same anyway (a cut is rarely a
// whole number of frames, so what comes after it moves by part of one).
struct Graded: Codable, Equatable { var look: String; var k: Double }
/// The grade at a moment (nil: none); mix: from the one before (nil: none), as far as it's gone
struct GradeSketch: Codable, Equatable { var now: Graded?; var from: Graded?; var mix: CGFloat? }
/// The take in the frame: its scale, its left and its foot (from the top); what it's cut to; around it, itself out of
/// focus (and the colours of the rooms that come in)
struct Fill: Codable, Equatable { var colour: String; var a: Double }
struct CamSketch: Codable, Equatable { var k: CGFloat; var fx: CGFloat; var foot: CGFloat; var place: CGRect; var around: Bool; var fills: [Fill] }
struct BackSketch: Codable, Equatable { var name: String; var a: Double }
/// In a frame of their own: what's behind (themselves, dark; the backgrounds; what goes under), the frame (on), its
/// corners, its shadow (lift), its edge (ring, grown by grow), and how clear they are in it (seen; cam: drawn at all)
struct BoxSketch: Codable, Equatable {
    var soft: Bool; var backs: [BackSketch]; var below: [Layer]; var on: CGRect; var round: CGFloat; var lift: Double
    var ring: String; var grow: CGFloat; var seen: Double; var cam: Bool
}
/// An image where it's drawn: crop, the part of it seen (nil: all of it, as it is); mask: its corners (cut ones keep
/// their own shape)
struct PicSketch: Codable, Equatable {
    var id: String; var r: CGRect; var round: CGFloat; var o: Double; var cut: Bool; var fill: String?; var shadow: Bool; var ring: String
    var crop: [CGFloat]?; var mask: CGFloat?
}
/// A drawing at a moment: its scale, where it goes, how clear
struct SpriteSketch: Codable, Equatable { var png: String; var k: CGFloat; var x: CGFloat; var y: CGFloat; var a: CGFloat }
enum Layer: Codable, Equatable { case pic(PicSketch), art(SpriteSketch) }
struct ShotSketch: Codable, Equatable { var png: String; var y: CGFloat }
/// Over everything: black, white or out of focus (blur), as far as it's gone; or from a frame before into this one
enum FadeSketch: Codable, Equatable { case cover(look: String, a: Double), dissolve(from: Int, x: CGFloat) }

struct Sketch: Codable, Equatable {
    /// Which frame of the take: its place among them, in the order they're seen
    var take: Int
    var grade: GradeSketch?
    var cam: CamSketch
    var box: BoxSketch?
    /// Images and drawings over the take, from the furthest to the nearest
    var layers: [Layer]
    /// The captions' drawings, and the caption
    var over: [SpriteSketch]
    var shot: ShotSketch?
    var fades: [FadeSketch]
}

/// A video worked out frame by frame, before any of it is read or drawn
struct Story {
    var sketches: [Sketch]
    /// The take's frames: when each is seen, as the file says (Frames finds them by it)
    var times: [CMTime]
    /// The take's frames, upright, and how they're turned to be
    var size: CGSize, turn: CGAffineTransform
    /// Everything it draws, by name
    var art: Overlay
}

/// The take's frames, when each is seen, in order. The file's index says it without reading the video
/// (AVSampleCursor: 2 ms for 10 minutes), in the time of what was recorded; a file can then place that in its own time
/// (its edit list: a take recorded in parts and joined starts 2 frames in), and a reader gives that time: each frame
/// is put where the edit list puts it (AVAssetTrack.segments). A file whose index can't be walked is read through
/// (3 s for 10 minutes)
func stamps(_ asset: AVAsset, _ track: AVAssetTrack) async throws -> [CMTime] {
    var media = [CMTime]()
    if let c = track.makeSampleCursorAtFirstSampleInDecodeOrder() { repeat { media.append(c.presentationTimeStamp) } while c.stepInDecodeOrder(byCount: 1) == 1 }
    if media.isEmpty {
        let r = try AVAssetReader(asset: asset), o = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        o.alwaysCopiesSampleData = false; r.add(o)
        guard r.startReading() else { throw Fail("read: \(r.error?.localizedDescription ?? "?")") }
        while let b = o.copyNextSampleBuffer() { if CMSampleBufferGetNumSamples(b) > 0 { media.append(CMSampleBufferGetPresentationTimeStamp(b)) } }
    }
    let segments = try await track.load(.segments).filter { !$0.isEmpty }
    var out = [CMTime]()
    for t in media {
        // Where it's seen: in the edit list's segment that holds it (none: as recorded; outside them all: not seen)
        if segments.isEmpty { out.append(t); continue }
        for s in segments where s.timeMapping.source.containsTime(t) {
            let m = s.timeMapping, k = m.target.duration.seconds / max(1e-9, m.source.duration.seconds)
            out.append(abs(k - 1) < 1e-6 ? t - m.source.start + m.target.start : CMTime(seconds: m.target.start.seconds + (t - m.source.start).seconds * k, preferredTimescale: t.timescale))
            break
        }
    }
    return out.sorted { CMTimeCompare($0, $1) < 0 }
}
/// The frame of the take shown at a moment of it: the one that starts within half a frame after it, or else the last
/// one before it (as the take was always read). A frame is then known by its place among them
func shownAt(_ at: Double, _ times: [Double]) -> Int {
    var lo = 0, hi = times.count
    while lo < hi { let m = (lo + hi) / 2; if times[m] > at { hi = m } else { lo = m + 1 } }
    if lo < times.count && times[lo] <= at + 0.5 / Double(FPS) { return lo }
    return max(0, lo - 1)
}

/// Every frame of the video, worked out: where the take goes, every picture, drawing, grade and fade
func story(_ src: URL, _ edit: Edit, _ spec: Spec, _ captions: URL?, _ stages: Stages) async throws -> Story {
    let W = spec.w, H = spec.h, fw = CGFloat(W), fh = CGFloat(H)
    let asset = AVURLAsset(url: src)
    guard let vt = try await asset.loadTracks(withMediaType: .video).first else { throw Fail("no-video") }
    let turn = try await vt.load(.preferredTransform)
    let art = try captions.map { try JSONDecoder().decode(Overlay.self, from: Data(contentsOf: $0.appendingPathComponent("captions.json"))) } ?? Overlay(shots: [], sprites: [])
    let shots = art.shots
    let frames = framesOf(edit)
    let fades = (spec.fades ?? []).sorted { $0.t < $1.t }
    let times = try await stages.time("stamps") { try await stamps(asset, vt) }
    guard !times.isEmpty else { throw Fail("no-video") }
    let seconds = times.map(\.seconds)
    // The size of the frames as they're drawn: a frame, read, upright
    let size: CGSize = try {
        let r = try AVAssetReader(asset: asset), o = AVAssetReaderTrackOutput(track: vt, outputSettings: sdrFrames(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange))
        o.alwaysCopiesSampleData = false; r.add(o)
        guard r.startReading() else { throw Fail("read: \(r.error?.localizedDescription ?? "?")") }
        defer { r.cancelReading() }
        while let b = o.copyNextSampleBuffer() {
            guard let px = CMSampleBufferGetImageBuffer(b) else { continue }
            let e = CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(px), height: CVPixelBufferGetHeight(px)).applying(turn)
            return CGSize(width: abs(e.width), height: abs(e.height))
        }
        throw Fail("no-video")
    }()
    let w = size.width, h = size.height

    var seg = 0, before = 0.0, si = 0
    let box = CGRect(x: 0, y: 0, width: W, height: H)
    let faces = Faces(src.deletingLastPathComponent().appendingPathComponent("faces.json"))
    let closes = await stages.time("faces") { await findFaces(asset, edit, spec.closes.map { Close(a: $0.a, b: $0.b, h: 0, power: $0.power, into: $0.in ?? closeIn, back: $0.out ?? closeOut, exact: $0.z.map { CGFloat($0) }, on: $0.on ?? false, style: ZoomStyle(rawValue: $0.style ?? "") ?? .normal) }, faces) }
    let covers = await stages.time("faces") { await findFaces(asset, edit, coversOf(edit), faces, 0.1, coverOut) }
    // While it stays close, the face is followed all along
    var held = [Close]()
    for (i, s) in spec.stays.enumerated() where s.z > 1 {
        let end = i + 1 < spec.stays.count ? spec.stays[i + 1].t + (spec.stays[i + 1].z > 1 ? 0 : stayEase) : edit.out
        if let l = held.last, l.b >= s.t - 0.01 { held[held.count - 1].b = end } else { held.append(Close(a: max(0, s.t), b: end, h: 0)) }
    }
    held = await stages.time("faces") { await findFaces(asset, edit, held, faces, 0.25, 0) }
    // Where the face is all along: the frame is built around it
    let seen = await findFaces(asset, edit, [Close(a: 0, b: edit.out, h: 0)], faces, max(0.5, edit.out / 240), 0)[0].path
    await faces.save()
    let sw = w, sh = h
    func pick(_ v: [CGFloat], _ q: Double) -> CGFloat { let s = v.sorted(); return s[min(s.count - 1, Int(Double(s.count) * q))] }
    func face(_ list: [Seen]) -> (CGFloat, CGFloat, CGFloat)? {
        if list.isEmpty { return nil }
        // Vision's face goes from the brow to the chin: the hair is over it
        return (pick(list.map { 1 - $0.y - $0.h * 0.9 }, 0.15), pick(list.map { 1 - $0.y }, 0.5), pick(list.map { 1 - $0.y + $0.h / 2 }, 0.85))
    }
    let middle = seen.isEmpty ? 0.5 : pick(seen.map(\.x), 0.5)
    let full = pose(sw, sh, fw, fh, 0, 0, CGFloat(spec.capTop), face(seen), false, middle)
    let rooms = spec.rooms.map { r -> Pose in
        let near = seen.filter { $0.t > r.s - 1 && $0.t < r.e + 1 }
        return pose(sw, sh, fw - CGFloat(r.right), fh - CGFloat(r.bottom ?? 0), CGFloat(r.left), CGFloat(r.top), CGFloat(r.cap ?? spec.capTop - 16), face(near.isEmpty ? seen : near), true, middle, r.free == true)
    }
    // Across: the middle of the take if they stay around it; if they move, they're followed slowly
    func drift(_ t: Double) -> CGFloat {
        var x: CGFloat = 0, sum: CGFloat = 0, closest = Double.infinity
        for p in seen { closest = min(closest, abs(p.t - t)) }
        for p in seen { let d = (abs(p.t - t) - closest) / 1.2, g = CGFloat(exp(-0.5 * d * d)); x += p.x * g; sum += g }
        return sum > 0 ? x / sum : 0.5
    }
    let follows = seen.contains { abs(drift($0.t) - middle) * sw * full.k > 0.06 * fw }
    let framing = framed(edit)
    // The pieces, and where they are
    let stage = spec.stage
    let screen = [0, 0, Double(W), Double(H)]
    let begin = stage.first.flatMap { $0.t <= 0 ? $0 : nil }
    var frameAt = Moving(begin?.cam ?? screen), boxed = Spring(begin?.box ?? 0), round = Spring(begin?.r ?? 0), here = Spring(begin?.a ?? 1), footAt = Spring(begin?.foot ?? Double(H)), headAt = Spring(begin?.head ?? 0), nearAt = Spring(begin?.near ?? 0), clear = Spring(begin?.o ?? 1), shadeAt = Spring(begin?.sh ?? 1)
    var pics = [Pic](), backs = [Back](), ring = begin?.ring ?? ""
    var mine = [Close]()
    for (i, s) in stage.enumerated() where s.box > 0 {
        let end = (i + 1 < stage.count ? stage[i + 1].t : edit.out) + 0.9
        if let l = mine.last, l.b >= s.t - 0.2 { mine[mine.count - 1].b = end } else { mine.append(Close(a: max(0, s.t - 0.2), b: end, h: 0)) }
    }
    mine = await stages.time("faces") { await findFaces(asset, edit, mine, faces, 0.2, 0) }
    // What goes over the face follows it close
    var covered1 = [Close]()
    for (i, s) in stage.enumerated() where s.pics.contains(where: { $0.face != nil }) {
        let end = (i + 1 < stage.count ? stage[i + 1].t : edit.out) + 0.5
        if let l = covered1.last, l.b >= s.t - 0.2 { covered1[covered1.count - 1].b = end } else { covered1.append(Close(a: max(0, s.t - 0.2), b: end, h: 0)) }
    }
    covered1 = await stages.time("faces") { await findFaces(asset, edit, covered1, faces, 0.1, 0) }
    func onFaceAt(_ t: Double, _ seg: Int) -> CGRect? {
        guard let c = covered1.first(where: { t >= $0.a - 0.3 && t <= $0.b + 0.3 }), !c.path.isEmpty, let p = c.face(t, seg, 0.09) else { return nil }
        // Its size changes slower than its place
        var size: CGFloat = 0, sum: CGFloat = 0
        let near = c.path.filter { $0.seg == seg }
        let closest = (near.isEmpty ? c.path : near).map { abs($0.t - t) }.min() ?? 0
        for s in near.isEmpty ? c.path : near { let d = (abs(s.t - t) - closest) / 0.3, g = CGFloat(exp(-0.5 * d * d)); size += s.h * g; sum += g }
        let tall = size / max(sum, 1e-6)
        return CGRect(x: p.x - tall / 2, y: p.y - tall / 2, width: tall, height: tall)
    }
    await faces.save()
    // The effects over the frame: its grade, the fades
    let grader = Grader(spec.grades ?? []); var fader = Fader(fades, Double(frames) / Double(FPS))
    var sketches = [Sketch]()
    sketches.reserveCapacity(frames)
    try stages.time("sketch") {
    for n in 0..<frames {
        let t = Double(n) / Double(FPS)
        if let now = stage.last(where: { $0.t <= t + 1e-6 }) {
            if n > 0 {
                let f = now.w
                frameAt.step(now.cam, f); boxed.step(now.box, 12.5 * f); round.step(now.r, 12.5 * f); here.step(now.a, 18 * f); footAt.step(now.foot, 12.5 * f); headAt.step(now.head, 12.5 * f)
                nearAt.step(now.near, 12.5 * f); clear.step(now.o, 12.5 * f); shadeAt.step(now.sh, 12.5 * f)
            }
            if !now.ring.isEmpty || now.box > 0 { ring = now.ring }
            let bare = boxed.x < 0.02 || n == 0
            // They fill the screen again: what's behind them waits until it's covered
            if now.box == 0 { for p in pics where p.key.z >= 0 && !now.pics.contains(where: { $0.id == p.name }) { p.leaving = true } }
            else {
                let staying = now.pics.contains { k in pics.contains { $0.name == k.id && !$0.leaving } }
                if bare && !now.pics.isEmpty && !staying { pics.removeAll { $0.key.z < 0 } }
                for p in pics where !now.pics.contains(where: { $0.id == p.name }) { p.leaving = true }
                if now.back != backs.last?.name || backs.last?.leaving == true {
                    if bare && (now.back.hasPrefix("img:") || now.back.hasPrefix("pic:")) { backs = [] }
                    for b in backs { b.leaving = true }
                    if now.back != "cam" && !now.back.isEmpty { backs.append(Back(now.back, bare)) }
                }
            }
            for k in now.pics {
                if let p = pics.last(where: { $0.name == k.id && !$0.leaving }) { p.key = k; if n > 0 { p.at.step(k.at, k.w); p.r.step(k.r, 10.5 * k.w); p.stepPart(); p.stepStick() } }
                else { pics.append(Pic(k, box, bare && k.z < 0, n == 0)) }
            }
            if now.box == 0 && boxed.x < 0.002 { pics.removeAll { $0.key.z < 0 }; backs = [] }
            if n > 0 { for p in pics { p.step(box) }; for b in backs { b.a.step(b.leaving ? 0 : 1, 14) } }
            pics.removeAll { $0.gone(box) }
            backs.removeAll { $0.leaving && $0.a.x < 0.01 }
        }
        while seg < edit.segments.count - 1 && t >= before + edit.segments[seg].e - edit.segments[seg].s - 1e-6 { before += edit.segments[seg].e - edit.segments[seg].s; seg += 1 }
        let at = edit.segments[seg].s + t - before
        let take = shownAt(at, seconds)

        // Something comes in over them: the picture makes room for it. From one room to another, both at once
        let ins = spec.rooms.map { inside($0, t) }, p = min(1, ins.reduce(0, +))
        func between(_ a: CGFloat, _ b: (Int) -> CGFloat) -> CGFloat { ins.indices.reduce(a) { $0 + (b($1) - a) * ins[$1] } }
        let baseK = between(full.k) { rooms[$0].k }, left = between(0) { rooms[$0].left }, above = between(0) { rooms[$0].over }
        let edge = fw - between(0) { CGFloat(spec.rooms[$0].right) }, cap = between(CGFloat(spec.capTop)) { i in spec.rooms[i].cap.map { CGFloat($0) + 16 } ?? CGFloat(spec.capTop) }
        let below = between(0) { CGFloat(spec.rooms[$0].bottom ?? 0) }
        let poseTop = between(full.top) { rooms[$0].top }, under = min(fh - below, poseTop + h * baseK)
        let grow = 1 + 0.06 * CGFloat(framing[seg])
        var k = baseK * grow
        // Grows around the face: a little above the middle
        let anchor = between(fh * 0.42) { (rooms[$0].over + cap) / 2 }
        let center = (left + edge) / 2
        var fx = min(left, max(edge - w * k, center - (follows ? drift(t) : middle) * w * k))
        var top = min(above, anchor - (anchor - poseTop) * grow)
        let sizeCap = between(min(fh * 0.5, 0.68 * cap)) { 0.66 * (cap - rooms[$0].over) }, widthCap = min(0.66 * (edge - left), fh > fw * 1.5 || p > 0 ? sizeCap : 10 * fh)
        func limit(_ z: CGFloat, _ f: CGFloat) -> CGFloat { f > 0 ? min(z, max(p > 0 ? 1.05 : 1.2, widthCap / (f * h * baseK))) : z }   // always a zoom that's seen
        let eyes = between(min(fh * 0.48, cap - sizeCap / 2)) { (rooms[$0].over + cap) / 2 }
        func closer(_ z: CGFloat, _ p: CGFloat, _ face: CGPoint?) {
            // No face to be seen: closer, where a face usually is
            let ck = baseK * z, at = face ?? CGPoint(x: 0.5, y: 0.6)
            let cx = min(left, max(edge - w * ck, center - at.x * w * ck))
            let cy = min(above, max(under - h * ck, eyes - (1 - at.y) * h * ck))
            // The closeness grows at an even pace, as the eye sees it; the place, with it
            let lk: CGFloat = log(k), lc: CGFloat = log(ck)
            let k1: CGFloat = p >= 1 ? ck : exp(lk + (lc - lk) * p)
            let u: CGFloat = abs(ck - k) > 1e-6 ? (k1 - k) / (ck - k) : p
            k = k1; fx += (cx - fx) * u; top += (cy - top) * u
        }
        let stay = stayed(spec.stays, t)
        // How much of what's seen is exactly as close as told
        var told = stay > 1.0001 ? stayedExact(spec.stays, t) : 0
        if stay > 1.0001 {
            let c = held.first { t >= $0.a - 0.01 && t <= $0.b + 0.01 } ?? held.last
            let z = max(stay, k / baseK), most = limit(z, c?.h ?? 0)
            closer(most + (z - most) * told, min(1, (stay - 1) / 0.3), c?.face(t, seg, 0.35))
        }
        if let c = covers.first(where: { t > $0.a && t < $0.b + coverOut }) {
            closer(limit(max(coverZ, k / baseK * 1.1), c.h), covered(c, t), c.face(t, seg, 0.3))
        }
        let live = closes.filter { t > $0.a && t < $0.b + $0.back }
        for (i, c) in live.enumerated() where i == 0 || c.on {
            let q = closeness(c, t)
            told += ((c.exact == nil ? 0 : 1) - told) * q
            // As many times as they said: the closer, the steadier
            if let z = c.exact { closer(z, q, c.face(t, seg, 0.14 * Double(max(1, z / 1.6)))); continue }
            // The face, half the frame tall; never so close that the camera's grain shows
            var z = (c.h > 0 ? min(1.9, max(1.4, min(fh * 0.5, 0.68 * cap) / (c.h * h * baseK))) : 1.5) * CGFloat(pow(1.2, Double(min(2, c.power))))
            z = c.style.near(z)
            var most = limit(stay > 1.0001 ? max(z, stay * 1.15) : z, c.h)
            // Dramatic: closer than any other, past the face's half
            most = c.style.most(most)
            closer(most, q, c.face(t, seg, c.style.follow))
        }
        // A shake: hard at first, gone in a moment
        if let c = live.first(where: { $0.style.shakes }) {
            let d = shaken(t - c.a, fw); fx += d.x; top += d.y
        }
        // In a frame of their own: the face in its middle, and all of the head, wherever the frame is going
        let m = CGFloat(min(1, max(0, boxed.x))), R = frameAt.rect
        var low = fh - below
        if m > 0.001 {
            let c = mine.first { t >= $0.a - 0.3 && t <= $0.b + 0.3 } ?? mine.first
            let f = c?.face(t, seg, 0.3) ?? CGPoint(x: middle, y: 0.6), tall = (c?.h ?? 0) > 0 ? c!.h : 0.3
            let rel = k / full.k, seenTop = max(CGFloat(headAt.x), R.minY), seenTall = max(40, min(CGFloat(footAt.x), R.maxY) - seenTop)
            let cover = max(R.width / w, R.height / h)
            // So low or so high in the take that it can't reach the middle: a little closer, to bring it there
            let y = c.map { c in c.path.isEmpty ? f.y : c.path.reduce(0) { $0 + $1.y } / CGFloat(c.path.count) } ?? f.y
            let mid = seenTop + 0.5 * seenTall, spare = max(0, R.maxY - CGFloat(footAt.x)), reach = max((R.maxY - spare - mid) / max(0.08, y), (mid - R.minY) / max(0.08, 1 - y)) / h
            let base = max(cover, min(cover * 1.9, 0.42 * seenTall / (tall * h), max(0.3 * seenTall / (tall * h), reach)))
            let fit = min(rel, max(1.04 + 0.16 * CGFloat(nearAt.x), (0.52 + 0.08 * CGFloat(nearAt.x)) * seenTall / (tall * h * base)))
            let kr = base * (fit + (rel - fit) * told)
            let gap = max(0, fh - (top + h * k))
            let kk = max(exp(log(k) + (log(kr) - log(k)) * m), min(k, cover) + (cover - min(k, cover)) * m)
            let sx = fx + f.x * w * k, sy = top + (1 - f.y) * h * k
            let tx = R.midX, ty = seenTop + 0.46 * seenTall + 0.2 * tall * h * base * fit
            let px = sx + (tx - sx) * m, py = sy + (ty - sy) * m
            fx = min(R.minX + left * (1 - m), max(R.maxX - (fw - edge) * (1 - m) - w * kk, px - f.x * w * kk))
            top = min(R.minY + above * (1 - m), max(R.maxY - gap * (1 - m) - spare * m - h * kk, py - (1 - f.y) * h * kk))
            k = kk; low = R.maxY - below * (1 - m)
        }
        // On all the screen, the picture always fills it: never a gap under (or over) it
        if m < 0.001, p < 0.001 { top = max(min(top, 0), fh - h * k) }
        let foot = top + h * k
        let place = CGRect(x: left * (1 - m), y: below * (1 - m), width: fw - (left + fw - edge) * (1 - m), height: fh - (above + below) * (1 - m))
        let around = p > 0
        var fills = [Fill]()
        if around { for i in ins.indices where ins[i] > 0.001 { if let c = spec.rooms[i].fill { fills.append(Fill(colour: c, a: Double(ins[i] / max(p, 0.001)))) } } }
        let cam = CamSketch(k: k, fx: fx, foot: foot, place: place, around: around, fills: fills)

        /// An image as it's drawn in this frame
        func sketched(_ p: Pic) -> PicSketch {
            var a = p.at.rect
            if p.stick.x > 0.001, let g = p.held, let f = onFaceAt(t, seg) {
                // Where the face is in this frame, however close the camera is
                let tall = f.height * h * k, w2 = CGFloat(g[0]) * tall, h2 = CGFloat(g[1]) * tall, cx = fx + f.midX * w * k, cy = top + (1 - f.midY) * h * k + CGFloat(g[2]) * tall, q = CGFloat(p.stick.x)
                let b = CGRect(x: cx - w2 / 2, y: cy - h2 / 2, width: w2, height: h2)
                a = CGRect(x: a.minX + (b.minX - a.minX) * q, y: a.minY + (b.minY - a.minY) * q, width: a.width + (b.width - a.width) * q, height: a.height + (b.height - a.height) * q)
            }
            // The corners go with it
            let wider = p.key.face != nil && p.key.at[3] > 1 ? a.height / CGFloat(p.key.at[3]) : 1
            let s = CGFloat(p.pop.x), rise = CGFloat(p.leaving || p.key.in != "appear" ? 0 : (1 - p.a.x) * 36)
            let r = CGRect(x: a.midX - a.width * s / 2, y: fh - a.midY - a.height * s / 2 - rise, width: a.width * s, height: a.height * s), round = CGFloat(p.r.x) * min(1, s) * wider, o = p.a.x * p.key.o
            let cut = p.key.cut == true
            let crop = p.key.crop == nil && p.part.map(\.x) == Pic.all ? nil : p.part.map { CGFloat($0.x) }
            let mask = !cut && p.r.x > 0.5 ? p.pop.x < 0.93 ? round : CGFloat(p.r.x) * wider : nil
            return PicSketch(id: p.name, r: r, round: round, o: o, cut: cut, fill: cut ? p.key.fill : nil, shadow: p.key.sh > 0, ring: p.key.ring, crop: crop, mask: mask)
        }
        /// Images and drawings, from the furthest to the nearest
        func layers(_ take: (Double) -> Bool) -> [Layer] {
            var out = [Layer]()
            let zs = Set(pics.map(\.key.z) + spec.under.map(\.z)).filter(take).sorted()
            for z in zs {
                for p in pics where p.key.z == z { out.append(.pic(sketched(p))) }
                for s in spec.under where s.z == z { if let one = placed(s, t, fh) { out.append(.art(one)) } }
            }
            return out
        }
        var boxSketch: BoxSketch?
        if m > 0.001 {
            let stays = backs.contains { !$0.leaving }
            let seenAs = here.x * clear.x
            let on = CGRect(x: R.minX, y: fh - R.maxY, width: R.width, height: R.height), lift = min(1, max(0, round.x / 44)) * seenAs * shadeAt.x
            boxSketch = BoxSketch(soft: backs.isEmpty || backs.contains(where: { $0.a.x < 0.999 }), backs: backs.map { BackSketch(name: $0.name, a: $0.leaving && stays ? 1 : $0.a.x) },
                below: layers { $0 < 0 }, on: on, round: CGFloat(round.x), lift: lift > 0.02 ? lift : 0,
                ring: !ring.isEmpty && m > 0.02 ? ring : "", grow: !ring.isEmpty && m > 0.02 ? m : 0, seen: seenAs, cam: here.x > 0.004)
        }
        let above0 = layers { $0 >= 0 }
        let over = art.sprites.compactMap { placed($0, t, fh) }
        while si < shots.count && shots[si].e <= t + 1e-6 { si += 1 }
        let shot = si < shots.count && shots[si].s <= t + 1e-6 ? ShotSketch(png: shots[si].png, y: CGFloat(shots[si].y ?? 0)) : nil
        sketches.append(Sketch(take: take, grade: grader.at(t), cam: cam, box: boxSketch, layers: above0, over: over, shot: shot, fades: fader.at(t, n)))
    }
    }
    return Story(sketches: sketches, times: times, size: size, turn: turn, art: art)
}
