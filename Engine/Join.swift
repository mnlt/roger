import AVFoundation
import CoreImage
import Foundation
import NaturalLanguage
import Speech
import Vision

// MARK: pauses

/// Each part keeps its own clock, picture and sound together: nothing drifts from one to the next
func join(_ dir: URL) async throws {
    let all = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix("part") && $0.pathExtension == "mp4" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    let whole = dir.appendingPathComponent("original.mp4")
    var good = [(URL, AVURLAsset, AVAssetTrack, CMTimeRange)]()
    for f in all {
        // Paused as soon as it started: there's nothing in it
        let asset = AVURLAsset(url: f)
        guard let v = try? await asset.loadTracks(withMediaType: .video).first, let r = try? await v.load(.timeRange), r.duration.seconds > 0.1 else { continue }
        good.append((f, asset, v, r))
    }
    guard let first = good.first else { throw Fail("empty") }
    if good.count == 1 { try FileManager.default.moveItem(at: first.0, to: whole) } else {
        let comp = AVMutableComposition()
        guard let vt = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid), let at = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw Fail("memory") }
        vt.preferredTransform = try await first.2.load(.preferredTransform)
        var now = CMTime.zero, pauses = [Double]()
        for (_, asset, v, r) in good {
            if now > .zero { pauses.append(now.seconds) }
            try vt.insertTimeRange(r, of: v, at: now)
            if let a = try await asset.loadTracks(withMediaType: .audio).first {
                let both = try await a.load(.timeRange).intersection(r)
                if both.duration.seconds > 0.02 { try at.insertTimeRange(both, of: a, at: now + (both.start - r.start)) }
            }
            now = now + r.duration
        }
        let part = dir.appendingPathComponent(".original.mp4")
        try? FileManager.default.removeItem(at: part)
        // Recorded with another camera: all of it the size of the first
        let size = try await first.2.load(.naturalSize)
        var mixed = false
        for g in good where try await g.2.load(.naturalSize) != size { mixed = true }
        guard let out = AVAssetExportSession(asset: comp, presetName: mixed ? AVAssetExportPresetHighestQuality : AVAssetExportPresetPassthrough) else { throw Fail("write") }
        if mixed {
            let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: vt), all = AVMutableVideoCompositionInstruction(), vc = AVMutableVideoComposition()
            var at = CMTime.zero
            for g in good {
                let s = try await g.2.load(.naturalSize), k = max(size.width / s.width, size.height / s.height)
                layer.setTransform(CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: (size.width - s.width * k) / 2, ty: (size.height - s.height * k) / 2), at: at)
                at = at + g.3.duration
            }
            all.timeRange = CMTimeRange(start: .zero, duration: at); all.layerInstructions = [layer]
            vc.renderSize = size; vc.frameDuration = CMTime(value: 1, timescale: 30); vc.instructions = [all]
            out.videoComposition = vc
        }
        try await out.export(to: part, as: .mp4)
        try JSONEncoder().encode(pauses).write(to: dir.appendingPathComponent("pauses.json"), options: .atomic)
        try FileManager.default.moveItem(at: part, to: whole)
    }
    for f in all { try? FileManager.default.removeItem(at: f) }
}

/// Videos one after another, each whole in a frame of this size (on black where it doesn't fill it)
func stitch(_ out: URL, _ size: CGSize, _ files: [URL]) async throws {
    let comp = AVMutableComposition()
    guard let vt = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid), let at = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw Fail("write") }
    let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: vt)
    var now = CMTime.zero
    for f0 in files {
        // A stretch of it: file@from@to, in seconds (to empty: to its end)
        let bits = f0.path.components(separatedBy: "@"), f = URL(fileURLWithPath: bits[0])
        let asset = AVURLAsset(url: f)
        guard let v = try await asset.loadTracks(withMediaType: .video).first else { throw Fail("no video in \(f.lastPathComponent)") }
        var r = try await v.load(.timeRange)
        if bits.count == 3 {
            let a = CMTime(seconds: Double(bits[1]) ?? 0, preferredTimescale: 600), b = Double(bits[2]).map { CMTime(seconds: $0, preferredTimescale: 600) } ?? r.end
            r = CMTimeRange(start: a, end: b).intersection(r)
            if r.duration.seconds < 0.05 { continue }
        }
        let turn = try await v.load(.preferredTransform), n = try await v.load(.naturalSize)
        try vt.insertTimeRange(r, of: v, at: now)
        if let a = try await asset.loadTracks(withMediaType: .audio).first { let both = try await a.load(.timeRange).intersection(r); if both.duration.seconds > 0.02 { try at.insertTimeRange(both, of: a, at: now + (both.start - r.start)) } }
        let box = CGRect(origin: .zero, size: n).applying(turn), k = min(size.width / box.width, size.height / box.height)
        let upright = turn.concatenating(CGAffineTransform(translationX: -box.minX, y: -box.minY))
        layer.setTransform(upright.concatenating(CGAffineTransform(scaleX: k, y: k)).concatenating(CGAffineTransform(translationX: (size.width - box.width * k) / 2, y: (size.height - box.height * k) / 2)), at: now)
        now = now + r.duration
    }
    let all = AVMutableVideoCompositionInstruction(), vc = AVMutableVideoComposition()
    all.timeRange = CMTimeRange(start: .zero, duration: now); all.layerInstructions = [layer]; all.backgroundColor = CGColor(gray: 0, alpha: 1)
    vc.renderSize = size; vc.frameDuration = CMTime(value: 1, timescale: 30); vc.instructions = [all]
    guard let x = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality) else { throw Fail("write") }
    x.videoComposition = vc
    try? FileManager.default.removeItem(at: out)
    try await x.export(to: out, as: .mp4)
}
