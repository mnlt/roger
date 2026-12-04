import AVFoundation
import CoreImage
import Foundation
import NaturalLanguage
import Speech
import Vision

// MARK: rendering

let FPS = 30


/// Goes to where it's told, and from wherever it is when told another thing: never a jump, never a bounce
struct Spring {
    var x: Double, v = 0.0
    init(_ x: Double) { self.x = x }
    mutating func step(_ to: Double, _ w: Double) {
        let dt = 1 / Double(FPS), d = x - to, c = (v + w * d) * dt, e = exp(-w * dt)
        x = to + (d + c) * e; v = (v - w * c) * e
        if abs(x - to) < 1e-4 && abs(v) < 1e-3 { x = to; v = 0 }
    }
}
/// The two axes a hair apart: the corner draws an arc, not a straight line
struct Moving {
    var e: [Spring]
    init(_ r: [Double]) { e = [r[0], r[1], r[0] + r[2], r[1] + r[3]].map { Spring($0) } }
    mutating func step(_ r: [Double], _ f: Double) { for (i, to) in [r[0], r[1], r[0] + r[2], r[1] + r[3]].enumerated() { e[i].step(to, (i % 2 == 0 ? 13 : 11.5) * f) } }
    /// From the top left
    var rect: CGRect { CGRect(x: e[0].x, y: e[1].x, width: max(2, e[2].x - e[0].x), height: max(2, e[3].x - e[1].x)) }
}
/// Pictures read and decoded once, before the frames start (prepare): when one came in mid-video, its file was read
/// and decoded inside that frame, and the frame waited for it
nonisolated(unsafe) private var decoded: [String: CIImage] = [:]
func forgetDecoded() { decoded = [:] }
/// How frames are read: in this format and always in ordinary colour (Rec.709). An iPhone records HDR (HLG, 10 bits):
/// asked like this, AVFoundation tone-maps it to SDR as it decodes, before the 10 to 8 bits that would band it
/// (Apple, "Incorporating HDR video with Dolby Vision into your apps"). Read as it was, it came out dark and flat
func sdrFrames(_ format: OSType, _ size: CGSize? = nil) -> [String: Any] {
    var o: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: format,
        AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]]
    if let s = size { o[kCVPixelBufferWidthKey as String] = Int(s.width); o[kCVPixelBufferHeightKey as String] = Int(s.height) }
    return o
}
func load(_ file: URL) throws -> CIImage {
    if let d = decoded[file.path] { return d }
    guard let img = CIImage(contentsOf: file, options: [.applyOrientationProperty: true]) else { throw Fail("one of the images is missing") }
    let at0 = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
    // At the picture's own depth: a PNG is 8 bits, and kept at 16 it was twice the memory for nothing
    let made = kept(at0, at0.extent, .RGBA8)
    decoded[file.path] = made; return made
}
func colour(_ hex: String) -> CIColor {
    let v = Int(hex.dropFirst(), radix: 16) ?? 0
    return CIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255)
}
/// What's around everything: a colour, or an image dark and out of focus. How clear it is, as it comes and goes;
/// its picture is made once (image)
final class Back {
    let name: String
    var a: Spring, leaving = false
    nonisolated(unsafe) private static var made: [String: CIImage] = [:]
    static func forget() { made = [:] }
    init(_ name: String, _ bare: Bool) { self.name = name; a = Spring(bare ? 1 : 0) }
    static func image(_ name: String, _ folder: URL, _ box: CGRect) throws -> CIImage {
        let key = "\(folder.path)|\(name)|\(box)"
        if let m = made[key] { return m }
        let img = try make(name, folder, box)
        made[key] = img
        return img
    }
    private static func make(_ name: String, _ folder: URL, _ box: CGRect) throws -> CIImage {
        if name.hasPrefix("#") { return CIImage(color: colour(name)).cropped(to: box) }
        let whole = try load(folder.appendingPathComponent("pic-\(name.dropFirst(4)).png"))
        let w = whole.extent.width, h = whole.extent.height
        // A background they asked for (pic:): itself, sharp, filling the screen. Otherwise (img:), behind a picture, dimmed and soft
        if name.hasPrefix("pic:") {
            let s = max(box.width / w, box.height / h)
            return whole.transformed(by: CGAffineTransform(scaleX: s, y: s), highQualityDownsample: true).transformed(by: CGAffineTransform(translationX: (box.width - w * s) / 2, y: (box.height - h * s) / 2)).cropped(to: box)
        }
        let k = max(box.width / w, box.height / h) / 16
        let small = whole.transformed(by: CGAffineTransform(scaleX: k, y: k), highQualityDownsample: true)
        let set = small.transformed(by: CGAffineTransform(translationX: (box.width / 16 - w * k) / 2, y: (box.height / 16 - h * k) / 2))
        let dark = set.composited(over: CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: set.extent)).clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 5])
            .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0.34, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0.34, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: 0.34, w: 0)])
        // Made once: before, its shrinking and blurring were worked out again for every frame it was seen
        let small16 = CGRect(x: 0, y: 0, width: box.width / 16, height: box.height / 16).insetBy(dx: -2, dy: -2).integral
        return kept(dark, small16).clampedToExtent().transformed(by: CGAffineTransform(scaleX: 16, y: 16)).cropped(to: box)
    }
}
/// An image as it comes, moves and goes (its picture is drawn from the sketch: drawn(_:_:_:))
final class Pic {
    let name: String
    var key: PicKey, at: Moving, r: Spring, a: Spring, pop: Spring, leaving = false
    /// 1 on the face, 0 in its place; where on it
    var stick: Spring, held: [Double]?
    func stepStick() { if let f = key.face { held = f }; stick.step(key.face == nil ? 0 : 1, 11 * key.w) }
    /// The part that's seen, as it moves from one to another
    var part: [Spring]
    static let all = [0.0, 0, 1, 1]
    func stepPart() { for (i, to) in (key.crop ?? Pic.all).enumerated() { part[i].step(to, 9 * key.w) } }
    /// Out of the frame, by the side it says (or the nearest)
    static func off(_ r: [Double], _ how: String, _ box: CGRect) -> [Double] {
        let W = Double(box.width), H = Double(box.height), cx = r[0] + r[2] / 2, cy = r[1] + r[3] / 2
        var side = how.split(separator: " ").dropFirst().first.map(String.init) ?? ""
        if side.isEmpty { side = abs(cx - W / 2) > abs(cy - H / 2) ? (cx < W / 2 ? "left" : "right") : cy < H / 2 - 1 ? "top" : cy > H / 2 + 1 ? "bottom" : "right" }
        switch side {
        case "left": return [-r[2] - 60, r[1], r[2], r[3]]
        case "top", "up": return [r[0], -r[3] - 60, r[2], r[3]]
        case "bottom", "down": return [r[0], H + 60, r[2], r[3]]
        default: return [W + 60, r[1], r[2], r[3]]
        }
    }
    init(_ k: PicKey, _ box: CGRect, _ bare: Bool, _ first: Bool) {
        key = k; name = k.id
        stick = Spring(k.face == nil ? 0 : 1); held = k.face
        r = Spring(k.r); part = (k.crop ?? Pic.all).map { Spring($0) }
        if first || k.in == "cut" { at = Moving(k.at); a = Spring(1); pop = Spring(1) }
        else if k.in.hasPrefix("slide") { at = Moving(Pic.off(k.at, k.in, box)); a = Spring(1); pop = Spring(1) }
        else if k.in == "grow" { at = Moving(k.at); a = Spring(0); pop = Spring(0.3) }
        // Under them as they move away, or over the one before
        else { at = Moving(k.at); a = Spring(bare ? 1 : 0); pop = Spring(bare ? 1.08 : 0.94) }
    }
    func step(_ box: CGRect) {
        let f = key.w
        if leaving && key.out.hasPrefix("slide") { at.step(Pic.off(key.at, key.out, box), f); return }
        a.step(leaving ? 0 : 1, leaving && key.out == "cut" ? 200 : 14 * f)
        pop.step(leaving ? (key.out == "grow" ? 0.3 : 0.96) : 1, 8 * f)
    }
    func gone(_ box: CGRect) -> Bool { leaving && (a.x < 0.01 || (key.out.hasPrefix("slide") && !at.rect.intersects(CGRect(x: 0, y: 0, width: box.width, height: box.height)))) }
}
/// An image put in r, never stretched: what's seen covers it. crop: the part of it seen (nil: all of it)
func drawn(_ whole: CIImage, _ r: CGRect, _ crop: [CGFloat]?) -> CIImage {
    let e = whole.extent
    guard let p = crop else { return whole.transformed(by: CGAffineTransform(a: r.width / e.width, b: 0, c: 0, d: r.height / e.height, tx: r.minX, ty: r.minY), highQualityDownsample: true) }
    let s = CGRect(x: p[0] * e.width, y: (1 - p[1] - p[3]) * e.height, width: max(1, p[2] * e.width), height: max(1, p[3] * e.height)), k = max(r.width / s.width, r.height / s.height)
    return whole.transformed(by: CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: r.midX - s.midX * k, ty: r.midY - s.midY * k), highQualityDownsample: true).cropped(to: r)
}
func rounded(_ r: CGRect, _ radius: CGFloat, _ color: CIColor = CIColor(red: 1, green: 1, blue: 1)) -> CIImage {
    CIFilter(name: "CIRoundedRectangleGenerator", parameters: ["inputExtent": CIVector(cgRect: r), "inputRadius": max(0.01, radius), "inputColor": color])!.outputImage!
}
/// A soft shadow, worked out at a quarter of its size and made big again: as soft to the eye, a sixteenth of the memory.
/// At full size, a blur on a box that changes size every frame took the render from 150 to 700 MB (an iPhone has little)
/// Worked out on a canvas that's always the same size (a quarter of the frame): Core Image keeps the surfaces it works on
/// and reuses one only for the same size, so a box that grows every frame was leaving a new one behind every frame
func softShadow(_ shape: CIImage, _ radius: CGFloat, _ within: CGRect) -> CIImage { softShadow(radius, within) { s in shape.transformed(by: CGAffineTransform(scaleX: s, y: s)) } }
/// The same, with the shape made small from the start: a rounded box drawn big and then shrunk was another
/// surface of a new size every frame
func softShadow(_ r: CGRect, _ round: CGFloat, _ color: CIColor, _ radius: CGFloat, _ within: CGRect) -> CIImage {
    softShadow(radius, within) { s in rounded(r.applying(CGAffineTransform(scaleX: s, y: s)), round * s, color) }
}
private func softShadow(_ radius: CGFloat, _ within: CGRect, _ shape: (CGFloat) -> CIImage) -> CIImage {
    let s: CGFloat = 0.25, canvas = within.applying(CGAffineTransform(scaleX: s, y: s)).integral
    let small = shape(s).composited(over: CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: canvas))
    return small.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius * s]).cropped(to: canvas)
        .transformed(by: CGAffineTransform(scaleX: 1 / s, y: 1 / s)).cropped(to: within)
}
/// Worked out once and kept, at half-float so a dark blur made big again doesn't band: what never changes
/// isn't worked out again every frame
private let keeper = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, .cacheIntermediates: false])
func kept(_ img: CIImage, _ r: CGRect, _ format: CIFormat = .RGBAh) -> CIImage {
    let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let cg = keeper.createCGImage(img, from: r, format: format, colorSpace: srgb) else { return img.cropped(to: r) }
    return CIImage(cgImage: cg).transformed(by: CGAffineTransform(translationX: r.minX, y: r.minY))
}
func masked(_ img: CIImage, _ r: CGRect, _ radius: CGFloat) -> CIImage { img.applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: rounded(r, radius)]) }
func faded(_ img: CIImage, _ a: Double) -> CIImage { a >= 0.999 ? img : img.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(max(0, a)))]) }
/// What's drawn over it: captions and lists
struct Overlay: Codable { var shots: [Shot]; var sprites: [Sprite] }
let moveTime = 0.4
func smooth(_ v: Double) -> CGFloat { let x = min(1, max(0, v)); return CGFloat(x * x * (3 - 2 * x)) }
func inside(_ r: Room, _ t: Double) -> CGFloat { min(smooth((t - r.t) / moveTime), r.stays ? 1 : 1 - smooth((t - r.e) / moveTime)) }
/// A drawing as it is at a moment, as the page draws it (nil: not there)
func placed(_ s: Sprite, _ t: Double, _ fh: CGFloat) -> SpriteSketch? {
    var dx: CGFloat = 0, dy: CGFloat = 0, k: CGFloat = 1, a = CGFloat(s.o)
    for m in s.anim {
        let p = min(smooth((t - m.t) / m.d), m.e.map { 1 - smooth((t - $0) / (m.od ?? m.d)) } ?? 1)
        if p <= 0 { return nil }
        dx += (1 - p) * CGFloat(m.dx); dy += (1 - p) * CGFloat(m.dy); k *= CGFloat(m.k) + (1 - CGFloat(m.k)) * p; a *= CGFloat(m.a) + (1 - CGFloat(m.a)) * p
    }
    let w = CGFloat(s.box[2]), h = CGFloat(s.box[3]), x = CGFloat(s.box[0]) + dx + w * (1 - k) / 2, y = fh - CGFloat(s.box[1]) - dy - h + h * (1 - k) / 2
    return SpriteSketch(png: s.png, k: k, x: x, y: y, a: a)
}
func drawn(_ img: CIImage, _ s: SpriteSketch) -> CIImage {
    let one = img.transformed(by: CGAffineTransform(a: s.k, b: 0, c: 0, d: s.k, tx: s.x, ty: s.y))
    return s.a < 0.9999 ? one.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: s.a)]) : one
}

/// How the picture is put in the part of the frame it has: its scale, and where its top goes (from the top of the frame)
struct Pose { var k: CGFloat; var top: CGFloat; var left: CGFloat; var over: CGFloat }
/// The whole head between `over` (a list) and the captions; face: its top, its middle and its chin, as a part of the source from its top
func pose(_ w: CGFloat, _ h: CGFloat, _ W: CGFloat, _ H: CGFloat, _ left: CGFloat, _ over: CGFloat, _ cap: CGFloat, _ face: (CGFloat, CGFloat, CGFloat)?, _ whole: Bool, _ x: CGFloat, _ covers: Bool = false) -> Pose {
    // To one side, with nothing to spare across: a little closer, to bring them to the middle
    let half = (W - left) / 2 / w * h / max(0.2, min(x, 1 - x))
    let wide = (W - left) / w * h, full = max(wide, H - over), least = abs(x - 0.5) > 0.03 ? min(full * 1.2, max(full, half)) : full, room = cap - over
    guard let (head, mid, low) = face else { return Pose(k: least / h, top: over - (least - (H - over)) / 2, left: left, over: over) }
    // Alone, the captions may touch the beard; beside a list, nothing is touched
    let chin = min(1, whole ? low : low - 0.15 * (low - mid) * 2)
    for step in 0...14 {
        let s = least * (1 + 0.025 * CGFloat(step)), most = 1 - (H - over) / s
        let need = chin - room / s, high = min(most, max(0, head))
        if need <= high + 0.001 { return Pose(k: s / h, top: over - s * min(high, max(0, need, min(most, mid - 0.45 * (H - over) / s))), left: left, over: over) }
    }
    // Asked to fill its part: as far up as it goes
    if covers { return Pose(k: least / h, top: H - least, left: left, over: over) }
    // So low in the take that the captions would touch the chin even this close: as high as it goes, still filling its
    // part (never a gap under the picture: the captions may touch the chin, as they may touch anything)
    let s = least, most = max(0, 1 - (H - over) / s)
    let o = min(most, max(0, head - 0.02), max(0, chin - room / s))
    return Pose(k: s / h, top: over - o * s, left: left, over: over)
}

/// A moment close to the face: in as the word starts, a while there, and back. Where the face is, as a part of the source (from the bottom left)
struct Seen { var t: Double; var seg: Int; var x: CGFloat; var y: CGFloat; var h: CGFloat = 0 }
struct Close {
    var a: Double; var b: Double; var h: CGFloat; var power = 0; var path = [Seen](); var into = closeIn; var back = closeOut; var exact: CGFloat? = nil; var on = false; var style = ZoomStyle.normal
    /// Follows the face as a cameraman would: softly, and from scratch after each cut
    func face(_ t: Double, _ seg: Int, _ soft: Double = 0.14) -> CGPoint? {
        var near = path.filter { $0.seg == seg }
        if near.isEmpty { near = path }
        guard let closest = near.map({ abs($0.t - t) }).min() else { return nil }
        var x: CGFloat = 0, y: CGFloat = 0, sum: CGFloat = 0
        for p in near {
            let d = (abs(p.t - t) - closest) / soft, g = CGFloat(exp(-0.5 * d * d))
            x += p.x * g; y += p.y * g; sum += g
        }
        return CGPoint(x: x / sum, y: y / sum)
    }
}
let closeIn = 0.22, closeOut = 0.45
let stayEase = 0.6, coverIn = 0.5, coverOut = 0.9, coverZ: CGFloat = 1.16
func stayed(_ list: [Stay], _ t: Double) -> CGFloat {
    guard let s = list.last(where: { $0.t <= t }) else { return 1 }
    let x = CGFloat(min(1, (t - s.t) / stayEase))
    return CGFloat(s.from) + CGFloat(s.z - s.from) * x * x * (3 - 2 * x)
}
/// 1 while it stays exactly as close as told, whatever the face takes
func stayedExact(_ list: [Stay], _ t: Double) -> CGFloat {
    guard let i = list.lastIndex(where: { $0.t <= t }) else { return 0 }
    let from: CGFloat = i > 0 && list[i - 1].x == true ? 1 : 0, to: CGFloat = list[i].x == true ? 1 : 0
    return from + (to - from) * smooth((t - list[i].t) / stayEase)
}
func covered(_ c: Close, _ t: Double) -> CGFloat {
    func ease(_ v: Double) -> CGFloat { let x = min(1, max(0, v)); return CGFloat(x * x * (3 - 2 * x)) }
    return min(ease((t - c.a) / coverIn), ease((c.b + coverOut - t) / coverOut))
}
/// The soft moments over a change of order
func coversOf(_ edit: Edit) -> [Close] {
    var covers = [Close]()
    for j in edit.joins ?? [] {
        let t = edit.segments[..<j].reduce(0) { $0 + $1.e - $1.s }
        if let l = covers.last, t - coverIn < l.b + coverOut { covers[covers.count - 1].b = t + 0.2 }
        else { covers.append(Close(a: t - coverIn, b: t + 0.2, h: 0)) }
    }
    return covers
}
/// Where the face was found in the take, each tenth of a second: looked for once
actor Faces {
    let file: URL; var known = [String: [Double]](), fresh = false
    init(_ f: URL) { file = f; known = (try? JSONDecoder().decode([String: [Double]].self, from: Data(contentsOf: f))) ?? [:] }
    func at(_ t: Double, _ frames: AVAssetImageGenerator) async -> CGRect? {
        let key = String(Int((t * 10).rounded()))
        if let k = known[key] { return k.count == 4 ? CGRect(x: k[0], y: k[1], width: k[2], height: k[3]) : nil }
        guard let img = try? await frames.image(at: CMTime(value: CMTimeValue((t * 10).rounded()), timescale: 10)).image else { return nil }
        let ask = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cgImage: img).perform([ask])
        // The one speaking: the biggest
        let f = ask.results?.max(by: { $0.boundingBox.height < $1.boundingBox.height })?.boundingBox
        known[key] = f.map { [$0.minX, $0.minY, $0.width, $0.height] } ?? []; fresh = true
        return f
    }
    func save() { if fresh { try? JSONEncoder().encode(known).write(to: file, options: .atomic); fresh = false } }
}
func findFaces(_ asset: AVAsset, _ edit: Edit, _ list: [Close], _ faces: Faces, _ step: Double = 0.1, _ tail: Double = closeOut) async -> [Close] {
    var out = list
    if out.isEmpty { return out }
    let frames = AVAssetImageGenerator(asset: asset)
    frames.appliesPreferredTrackTransform = true
    // At full size on purpose: measured on a 4K take, Vision places a face about 2% of the frame differently at any
    // smaller size (720 to 1920), which would move every zoom's framing; full size gives the same answer every time.
    // The saving was small (0.9 s per 40 looks, once per take: they're kept in faces.json) and the frame is let go at once
    frames.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 20); frames.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 20)
    func source(_ t: Double) -> (Double, Int) {
        var at = 0.0
        for (n, g) in edit.segments.enumerated() { if t < at + g.e - g.s { return (g.s + t - at, n) }; at += g.e - g.s }
        return (edit.segments.last?.e ?? t, edit.segments.count - 1)
    }
    for i in out.indices {
        var tall = [CGFloat]()
        for t in stride(from: max(0, out[i].a), to: min(edit.out, out[i].b + tail), by: step) {
            let (at, seg) = source(t)
            if let f = await faces.at(at, frames) {
                tall.append(f.height)
                out[i].path.append(Seen(t: t + (at * 10).rounded() / 10 - at, seg: seg, x: f.midX, y: f.midY, h: f.height))
            }
        }
        if tall.isEmpty { continue }
        out[i].h = tall.sorted()[tall.count / 2]
    }
    return out
}

/// As render frames it when nothing is put
func whereFaces(_ src: URL, _ edit: Edit, _ fw: CGFloat, _ fh: CGFloat, _ capTop: CGFloat) async throws -> [[Double]] {
    let asset = AVURLAsset(url: src)
    guard let vt = try await asset.loadTracks(withMediaType: .video).first else { throw Fail("no-video") }
    let size = try await vt.load(.naturalSize).applying(try await vt.load(.preferredTransform)), w = abs(size.width), h = abs(size.height)
    let faces = Faces(src.deletingLastPathComponent().appendingPathComponent("faces.json"))
    let seen = await findFaces(asset, edit, [Close(a: 0, b: edit.out, h: 0)], faces, max(0.5, edit.out / 240), 0)[0].path
    await faces.save()
    if seen.isEmpty { return [] }
    func pick(_ v: [CGFloat], _ q: Double) -> CGFloat { let s = v.sorted(); return s[min(s.count - 1, Int(Double(s.count) * q))] }
    let middle = pick(seen.map(\.x), 0.5)
    let full = pose(w, h, fw, fh, 0, 0, capTop, (pick(seen.map { 1 - $0.y - $0.h * 0.9 }, 0.15), pick(seen.map { 1 - $0.y }, 0.5), pick(seen.map { 1 - $0.y + $0.h / 2 }, 0.85)), false, middle)
    func drift(_ t: Double) -> CGFloat {
        var x: CGFloat = 0, sum: CGFloat = 0, closest = Double.infinity
        for p in seen { closest = min(closest, abs(p.t - t)) }
        for p in seen { let d = (abs(p.t - t) - closest) / 1.2, g = CGFloat(exp(-0.5 * d * d)); x += p.x * g; sum += g }
        return sum > 0 ? x / sum : 0.5
    }
    let follows = seen.contains { abs(drift($0.t) - middle) * w * full.k > 0.06 * fw }
    return seen.map { p in
        let fx = min(0, max(fw - w * full.k, fw / 2 - (follows ? drift(p.t) : middle) * w * full.k)), tall = p.h * h * full.k, wide = tall * 0.95
        return [p.t, Double(fx + p.x * w * full.k - wide / 2), Double(full.top + (1 - p.y) * h * full.k - tall / 2), Double(wide), Double(tall)].map { ($0 * 100).rounded() / 100 }
    }
}

/// A writer for frames of this size, as the engine writes them (H.264, Rec.709, 4:2:0 in), and its pool of frames.
/// Every piece of a video made in pieces is written alike, so they join as they are
func pictureWriter(_ out: URL, _ spec: Spec) throws -> (AVAssetWriter, AVAssetWriterInput, AVAssetWriterInputPixelBufferAdaptor) {
    let W = spec.w, H = spec.h
    try? FileManager.default.removeItem(at: out)
    let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
    let vin = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
        AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: W * H * 48 / 7, AVVideoExpectedSourceFrameRateKey: FPS, AVVideoMaxKeyFrameIntervalKey: FPS * 2, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel]])
    vin.expectsMediaDataInRealTime = false
    let pool = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vin, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: OUT_FORMAT, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H,
        kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]])
    writer.add(vin)
    return (writer, vin, pool)
}
/// A frame from the writer's pool, in Rec.709 like every frame written
func poolFrame(_ pool: AVAssetWriterInputPixelBufferAdaptor) throws -> CVPixelBuffer {
    var dst: CVPixelBuffer?
    if let p = pool.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, p, &dst) }
    guard let d = dst else { throw Fail("memory") }
    CVBufferSetAttachment(d, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
    CVBufferSetAttachment(d, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, .shouldPropagate)
    CVBufferSetAttachment(d, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
    return d
}
func waitFor(_ i: AVAssetWriterInput, _ writer: AVAssetWriter) throws {
    while !i.isReadyForMoreMediaData { if writer.status == .failed { throw Fail("write: \(writer.error?.localizedDescription ?? "?")") }; usleep(1500) }
}
/// As the browser blends: in sRGB, not in linear light
func renderContext() -> CIContext { CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, .cacheIntermediates: false, .name: "render"]) }
let bt709 = CGColorSpace(name: CGColorSpace.itur_709)!

/// The whole video in one go, picture and sound: each frame worked out first (story), then drawn from that (Painter)
func render(_ src: URL, _ edit: Edit, _ out: URL, _ progress: URL, _ spec: Spec, _ captions: URL?) async throws {
    let stages = Stages()
    defer { stages.report("render"); forgetPictures() }
    let asset = AVURLAsset(url: src)
    guard let vt = try await asset.loadTracks(withMediaType: .video).first else { throw Fail("no-video") }
    let story = try await story(src, edit, spec, captions, stages)
    let painter = Painter(story, spec, src.deletingLastPathComponent(), captions)
    try stages.time("prepare") { try painter.prepare() }

    // The sound, with its cuts and 10 ms fades. Only the stretches that stay are read, as they're written
    // (AVFoundation's guide: pull-based, a piece at a time): the take's whole sound was in memory before, twice
    let rate = 48000.0
    let soundTrack = try? await asset.loadTracks(withMediaType: .audio).first
    let frames = story.sketches.count
    let cut = CutSound(edit, (spec.fades ?? []).sorted { $0.t < $1.t }, frames, rate), heard = cut.heard
    let part = out.deletingLastPathComponent().appendingPathComponent("." + out.lastPathComponent)
    let (writer, vin, pool) = try pictureWriter(part, spec)
    let ain = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 160_000])
    ain.expectsMediaDataInRealTime = false
    if soundTrack != nil && heard > 0 { writer.add(ain) }
    guard writer.startWriting() else { throw Fail("write: \(writer.error?.localizedDescription ?? "?")") }
    writer.startSession(atSourceTime: .zero)
    let soundDone = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var soundError: Error?
    Thread.detachNewThread {
        guard let track = soundTrack, heard > 0 else { soundDone.signal(); return }
        defer { ain.markAsFinished(); soundDone.signal() }
        do {
            let into = SoundIn(ain, rate) { try waitFor(ain, writer) }
            try cut.each(asset, track) { try into.put($0, $1) }
        } catch { soundError = error }
    }

    let ci = renderContext(), box = CGRect(x: 0, y: 0, width: spec.w, height: spec.h)
    let flight = InFlight(ci, stages) { b, at in
        Drawn.note(Int(at.value), b)
        try stages.time("writer") { try waitFor(vin, writer) }
        if !pool.append(b, withPresentationTime: at) { throw Fail("write: \(writer.error?.localizedDescription ?? "?")") }
    }
    let take = Frames(asset, vt, story.times), frozen = Frozen(story, ci, bt709)
    for n in 0..<frames {
        let s = story.sketches[n]
        let px = try stages.time("decode") { try take.frame(s.take) }
        try autoreleasepool {
            let img = try painter.draw(s, px, frozen.frame)
            let d = try poolFrame(pool)
            // On the GPU while the next frame is prepared; it reaches the writer once drawn, in order
            try flight.draw(img, into: d, box, bt709, at: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(FPS)))
            if frozen.needed.contains(n) { try flight.finish(); frozen.keep(n, d) }
        }
        if n % 8 == 0 { try? String(Double(n) / Double(frames)).write(to: progress, atomically: true, encoding: .utf8) }
    }
    try flight.finish()
    vin.markAsFinished()
    while soundDone.wait(timeout: .now()) == .timedOut { try await Task.sleep(nanoseconds: 2_000_000) }
    if let e = soundError { throw e }
    writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frames), timescale: CMTimeScale(FPS)))
    await writer.finishWriting()
    if writer.status != .completed { throw Fail("write: \(writer.error?.localizedDescription ?? "?")") }
    try? FileManager.default.removeItem(at: out)
    try FileManager.default.moveItem(at: part, to: out)
    Drawn.save()
    try? "1".write(to: progress, atomically: true, encoding: .utf8)
}
