import CoreImage
import CoreVideo
import Foundation

// The effects, each on its own: how every kind of zoom moves, the grades, the fades.
// What they're called is in Shared/Catalog.swift: a kind there that isn't drawn here doesn't build.

// MARK: zooms

extension ZoomStyle {
    /// How close, from what the face asks for
    func near(_ z: CGFloat) -> CGFloat {
        switch self {
        case .normal, .dramatic, .punch: return z
        case .gentle: return 1 + (z - 1) * 0.55
        case .strong: return z * 1.18
        case .push: return 1.14
        case .shake: return 1.06
        }
    }
    /// Dramatic goes past what the face would ask, but never so close that the camera's grain shows
    func most(_ m: CGFloat) -> CGFloat { self == .dramatic ? min(2.5, max(m * 1.35, 2.1)) : m }
    /// How softly the face is followed: slow ones, slowly
    var follow: Double { self == .gentle || self == .push ? 0.3 : 0.14 }
    /// The way in, of 1: dramatic goes a little past and back; a push slows down as it gets there
    func goIn(_ x: Double) -> CGFloat {
        let v = min(1, max(0, x))
        switch self {
        case .dramatic: let y = v - 1, s = 2.2; return x > 0 ? CGFloat(1 + (s + 1) * y * y * y + s * y * y) : 0
        case .push: return CGFloat(v * (2 - v))
        default: return CGFloat(v * v * (3 - 2 * v))
        }
    }
    var shakes: Bool { self == .shake }
}
/// A shake: hard at first, gone in a moment
func shaken(_ x: Double, _ fw: CGFloat) -> CGPoint {
    let fade = exp(-max(0, x) / 0.22) * min(1, max(0, x) / 0.03), amp = 0.016 * Double(fw) * fade
    let a = sin(2 * Double.pi * 11 * x) * 0.7 + sin(2 * Double.pi * 17.3 * x + 1.3) * 0.3
    let b = cos(2 * Double.pi * 9.4 * x + 0.4) * 0.7 + sin(2 * Double.pi * 15.1 * x + 2.1) * 0.3
    return CGPoint(x: amp * a, y: amp * b)
}
func closeness(_ c: Close, _ t: Double) -> CGFloat {
    func ease(_ v: Double) -> CGFloat { let x = min(1, max(0, v)); return CGFloat(x * x * (3 - 2 * x)) }
    let x = (t - c.a) / c.into
    // Dramatic: past where it goes, a little, and back
    return min(c.style.goIn(x), ease((c.b + c.back - t) / c.back))
}

// MARK: grades

/// How a frame looks in a grade: k, how much of it
func graded(_ img: CIImage, _ look: String, _ k: Double) -> CIImage {
    let e = img.extent
    func controls(_ i: CIImage, sat: Double = 1, contrast: Double = 1, bri: Double = 0) -> CIImage { i.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: sat, kCIInputContrastKey: contrast, kCIInputBrightnessKey: bri]) }
    func matrix(_ i: CIImage, _ r: Double, _ g: Double, _ b: Double, lift: Double = 0) -> CIImage {
        i.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: r, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: g, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0),
            "inputBiasVector": CIVector(x: lift, y: lift, z: lift, w: 0)])
    }
    func vignette(_ i: CIImage, _ a: Double) -> CIImage { i.applyingFilter("CIVignette", parameters: [kCIInputIntensityKey: a, kCIInputRadiusKey: 1.6]) }
    func mixed(_ a: CIImage, _ b: CIImage, _ x: Double) -> CIImage { x >= 0.999 ? b : b.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: a, kCIInputTimeKey: 1 - min(1, max(0, x))]) }
    let s = min(1.6, max(0.3, k))
    var o: CIImage
    guard let g = GradeLook(rawValue: look) else { return img }
    switch g {
    case .plain: return img
    case .blackAndWhite: o = controls(img.applyingFilter("CIPhotoEffectMono"), contrast: 1 + 0.06 * s)
    case .noir: o = vignette(img.applyingFilter("CIPhotoEffectNoir"), 0.5 * s)
    case .sepia: o = img.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: min(1, 0.8 * s)])
    case .warm: o = controls(matrix(img, 1 + 0.07 * s, 1 + 0.01 * s, 1 - 0.12 * s, lift: 0.01 * s), sat: 1 + 0.05 * s)
    case .cool: o = controls(matrix(img, 1 - 0.08 * s, 1, 1 + 0.07 * s, lift: 0.005 * s), sat: 1 - 0.05 * s)
    case .vintage:
        let warm = img.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: 0.3 * s])
        o = vignette(matrix(controls(warm, sat: 1 - 0.2 * s, contrast: 1 - 0.1 * s), 1, 0.98, 0.92, lift: 0.04 * s), 0.6 * s)
    case .cinema:
        // Teal in the shadows, orange in the light, a little more contrast and dark corners
        let base = controls(img, sat: 1 - 0.08 * s, contrast: 1 + 0.1 * s)
        let tone = base.applyingFilter("CIFalseColor", parameters: ["inputColor0": CIColor(red: 0.02, green: 0.2, blue: 0.26), "inputColor1": CIColor(red: 1, green: 0.8, blue: 0.6)])
        o = vignette(mixed(base, tone.applyingFilter("CISoftLightBlendMode", parameters: [kCIInputBackgroundImageKey: base]), 0.55 * s), 0.7 * s)
    case .vivid: o = controls(img.applyingFilter("CIVibrance", parameters: ["inputAmount": 0.6 * s]), sat: 1 + 0.1 * s, contrast: 1 + 0.04 * s)
    case .muted: o = controls(img, sat: 1 - 0.4 * s, contrast: 1 - 0.06 * s)
    case .contrast: o = controls(img, contrast: 1 + 0.18 * s)
    case .soft: o = controls(img.clampedToExtent().applyingFilter("CIBloom", parameters: [kCIInputRadiusKey: 14, kCIInputIntensityKey: 0.45 * s]).cropped(to: e), contrast: 1 - 0.05 * s)
    }
    o = o.cropped(to: e)
    return k < 0.999 && [.blackAndWhite, .noir, .sepia].contains(g) ? mixed(img, o, k) : o
}
/// The grade there is at each moment; from one to the next, in half a second
struct Grader {
    let grades: [Grade]
    init(_ g: [Grade]) { grades = g.sorted { $0.t < $1.t } }
    /// What's drawn, not what was asked: a grade that changes nothing is no grade (a frame with "none" from the start
    /// is the same frame as one with no grade at all, and must be known as the same)
    func at(_ t: Double) -> GradeSketch? {
        guard let i = grades.lastIndex(where: { $0.t <= t + 1e-6 }) else { return nil }
        func seen(_ g: Grade) -> Graded? { GradeLook(rawValue: g.look).map { $0 == .plain } == false ? Graded(look: g.look, k: g.k) : nil }
        let g = grades[i], x = (t - g.t) / 0.5, now = seen(g)
        if x >= 1 || g.t <= 0 { return now.map { GradeSketch(now: $0, from: nil, mix: nil) } }
        let from = i > 0 ? seen(grades[i - 1]) : nil
        if now == nil && from == nil { return nil }
        return GradeSketch(now: now, from: from, mix: smooth(x))
    }
}
func graded(_ img: CIImage, _ g: GradeSketch) -> CIImage {
    let now = g.now.map { graded(img, $0.look, $0.k) } ?? img
    guard let mix = g.mix else { return now }
    let was = g.from.map { graded(img, $0.look, $0.k) } ?? img
    return was.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: now, kCIInputTimeKey: mix]).cropped(to: img.extent)
}

// MARK: fades

/// From and to a colour, through one, out of focus, or from the frame before into this one
struct Fader {
    let fades: [Fade], length: Double
    init(_ fades: [Fade], _ length: Double) { self.fades = fades; self.length = length }
    /// The first frame of each dissolve, as it's met (its frame before is the one it starts from)
    private var firsts = [Int: Int]()
    /// The fades over the frame n, at t, in order
    mutating func at(_ t: Double, _ n: Int) -> [FadeSketch] {
        var out = [FadeSketch]()
        for (i, f) in fades.enumerated() {
            guard let side = FadeSide(rawValue: f.side), let look = FadeLook(rawValue: f.look) else { continue }
            var a = 0.0
            switch side {
            case .in: a = t < f.d ? 1 - Double(smooth(t / f.d)) : 0
            case .out: a = t > length - f.d ? Double(smooth((t - (length - f.d)) / f.d)) : 0
            case .mid:
                if look == .crossfade {
                    guard t >= f.t - 1e-6, t < f.t + f.d else { continue }
                    let first = firsts[i] ?? n; firsts[i] = first
                    // Into this one from the frame before it began (at the very first frame there's none)
                    if first > 0 { out.append(.dissolve(from: first - 1, x: smooth((t - f.t) / f.d))) }
                    continue
                }
                a = abs(t - f.t) < f.d / 2 ? Double(smooth(1 - abs(t - f.t) / (f.d / 2))) : 0
            }
            if a < 0.002 { continue }
            // As it's drawn: a crossfade from or to the start or the end is black
            out.append(.cover(look: look == .blur ? "blur" : look == .white ? "white" : "black", a: a))
        }
        return out
    }
}
/// The fades drawn over a frame. frozen: a frame drawn before, as it was (its own copy: Paint keeps it)
func faded(_ img0: CIImage, _ fades: [FadeSketch], _ fw: CGFloat, _ box: CGRect, _ frozen: (Int) throws -> CIImage) rethrows -> CIImage {
    var img = img0
    for f in fades {
        switch f {
        case .dissolve(let from, let x):
            img = try frozen(from).applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: img, kCIInputTimeKey: x]).cropped(to: box)
        case .cover(let name, let a):
            if name == "blur" { img = img.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 34 * a * Double(fw) / 1080]).cropped(to: box); continue }
            let white: CGFloat = name == "white" ? 1 : 0
            img = faded(CIImage(color: CIColor(red: white, green: white, blue: white)).cropped(to: box), a).composited(over: img)
        }
    }
    return img
}
