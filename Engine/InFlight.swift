import AVFoundation
import CoreImage
import CryptoKit

/// Frames drawn while the next is prepared. Each frame is handed to the GPU without waiting for it (CIRenderDestination
/// and startTask: Apple, WWDC20 "Optimize the Core Image pipeline for your video app"); it's waited for only just
/// before it goes to the writer, so the CPU prepares frame n+1 while the GPU draws n. Frames go out in order.
/// depth: how many may be on the GPU at once (1: one at a time, as before)
final class InFlight {
    private var queue: [(task: CIRenderTask, buffer: CVPixelBuffer, at: CMTime)] = []
    private var frames = 0
    var depth: Int
    private let ci: CIContext, stages: Stages, give: (CVPixelBuffer, CMTime) throws -> Void
    init(_ ci: CIContext, depth: Int = 2, _ stages: Stages, give: @escaping (CVPixelBuffer, CMTime) throws -> Void) {
        self.ci = ci; self.depth = depth; self.stages = stages; self.give = give
    }
    /// The device's heat, as Apple's ProcessInfo.thermalState tells it, and what's done about it (Apple's guidance:
    /// serious, cut back; critical, reduce or stop): serious, one frame on the GPU at a time; critical, also a rest
    /// between frames. ROGER_THERMAL=serious|critical pretends, to test it
    private let pretend = ProcessInfo.processInfo.environment["ROGER_THERMAL"]
    private var told = ""
    private func cool() {
        let state: String
        switch pretend ?? "" {
        case "serious": state = "serious"
        case "critical": state = "critical"
        default:
            switch ProcessInfo.processInfo.thermalState { case .serious: state = "serious"; case .critical: state = "critical"; default: state = "" }
        }
        if state != told { told = state; FileHandle.standardError.write("heat: \(state.isEmpty ? "fine" : state)\n".data(using: .utf8)!) }
        if !state.isEmpty { depth = 1 }
        if state == "critical" { stages.time("cooling") { usleep(40_000) } }
    }
    func draw(_ img: CIImage, into b: CVPixelBuffer, _ box: CGRect, _ space: CGColorSpace, at: CMTime) throws {
        if (frames % 15) == 0 { cool() }
        frames += 1
        let d = CIRenderDestination(pixelBuffer: b); d.colorSpace = space
        let task = try stages.time("gpu") { try ci.startTask(toRender: img, from: box, to: d, at: .zero) }
        queue.append((task, b, at))
        // With 2: frame n-1 goes out (the GPU has usually finished it) and n stays on the GPU while n+1 is prepared
        while queue.count >= max(1, depth) { try out() }
    }
    /// Whatever is still on the GPU, out, in order
    func finish() throws { while !queue.isEmpty { try out() } }
    private func out() throws {
        let f = queue.removeFirst()
        _ = try stages.time("gpu wait") { try f.task.waitUntilCompleted() }
        try give(f.buffer, f.at)
    }
}

/// The frames handed to the writer: in the encoder's own format (4:2:0, video range, Rec.709 attached to each buffer).
/// In 32-bit colour the encoder had to convert every frame first, and each buffer was 8.3 MB instead of 3.1
let OUT_FORMAT = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange

/// A check: ROGER_DRAWN=<file> writes, for each frame drawn, its number and a hash of its pixels as they go to the
/// encoder (before it, so two videos can be compared exactly: the encoder never gives the same bytes twice, and its
/// bit budget carries a difference on for seconds)
enum Drawn {
    static let file = ProcessInfo.processInfo.environment["ROGER_DRAWN"]
    nonisolated(unsafe) private static var lines = [String]()
    static func note(_ n: Int, _ b: CVPixelBuffer) {
        guard file != nil else { return }
        CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        var h = SHA256()
        for p in 0..<CVPixelBufferGetPlaneCount(b) {
            guard let base = CVPixelBufferGetBaseAddressOfPlane(b, p) else { continue }
            let row = CVPixelBufferGetBytesPerRowOfPlane(b, p), w = CVPixelBufferGetWidthOfPlane(b, p) * (p == 0 ? 1 : 2)
            for y in 0..<CVPixelBufferGetHeightOfPlane(b, p) { h.update(bufferPointer: UnsafeRawBufferPointer(start: base + y * row, count: w)) }
        }
        lines.append("\(n) \(h.finalize().map { String(format: "%02x", $0) }.joined())")
    }
    static func save() { if let f = file { try? lines.sorted { Int($0.split(separator: " ")[0])! < Int($1.split(separator: " ")[0])! }.map { $0 + "\n" }.joined().write(toFile: f, atomically: true, encoding: .utf8) } }
}
