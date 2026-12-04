import AVFoundation

/// A video they already have, made into a take: H.264, 1080p at most, in the usual colours
enum Import {
    static let kinds = ["mov", "mp4", "m4v"]
    /// How long it is
    static func bring(_ from: URL, to out: URL, progress: @escaping @MainActor (Double) -> Void) async throws -> Double {
        let asset = AVURLAsset(url: from)
        guard let v = try? await asset.loadTracks(withMediaType: .video).first else { throw Fail("no picture in it") }
        let long = try await asset.load(.duration).seconds
        if !(long > 0.3) { throw Fail("it’s empty") }
        if long > 3600 { throw Fail("too long: an hour at most") }
        let size = try await v.load(.naturalSize), formats = try await v.load(.formatDescriptions), hdr = try await v.load(.mediaCharacteristics).contains(.containsHDRVideo)
        let plain = formats.allSatisfy { CMFormatDescriptionGetMediaSubType($0) == kCMVideoCodecType_H264 } && max(size.width, size.height) <= 1920 && !hdr
        guard let e = AVAssetExportSession(asset: asset, presetName: plain ? AVAssetExportPresetPassthrough : AVAssetExportPreset1920x1080) else { throw Fail("it can’t be read") }
        try? FM.removeItem(at: out)
        let watch = Task { for await s in e.states(updateInterval: 0.25) { if case .exporting(let p) = s { await progress(p.fractionCompleted) } } }
        defer { watch.cancel() }
        try await e.export(to: out, as: .mp4)
        return long
    }
}
