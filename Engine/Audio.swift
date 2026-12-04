import AVFoundation
import CoreImage
import Foundation
import NaturalLanguage
import Speech
import Vision

// MARK: audio

func loadAudio(_ asset: AVAsset, rate: Double) async throws -> [Float] {
    guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw Fail("no-audio") }
    let reader = try AVAssetReader(asset: asset)
    let out = AVAssetReaderTrackOutput(track: track, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false])
    reader.add(out)
    guard reader.startReading() else { throw Fail("read: \(reader.error?.localizedDescription ?? "?")") }
    var pcm = [Float]()
    while let b = out.copyNextSampleBuffer() {
        guard let block = CMSampleBufferGetDataBuffer(b) else { continue }
        let n = CMBlockBufferGetDataLength(block) / 4
        if n == 0 { continue }
        var part = [Float](repeating: 0, count: n)
        CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: n * 4, destination: &part)
        // Keep the recording's clock: a hole in the sound stays a hole
        let at = Int((CMSampleBufferGetPresentationTimeStamp(b).seconds * rate).rounded())
        if at - pcm.count > Int(rate / 50) { pcm.append(contentsOf: [Float](repeating: 0, count: at - pcm.count)) }
        pcm.append(contentsOf: part)
    }
    if reader.status == .failed { throw Fail("read: \(reader.error?.localizedDescription ?? "?")") }
    return pcm
}

/// The take's sound from sample a to b (at rate), read only there and handed over a piece at a time: nothing else of the
/// take is ever in memory. Each piece goes where the recording's clock puts it; a hole in the sound stays a hole (silence)
func readSpan(_ asset: AVAsset, _ track: AVAssetTrack, _ a: Int, _ b: Int, rate: Double, _ take: ([Float]) throws -> Void) throws {
    guard b > a else { return }
    let reader = try AVAssetReader(asset: asset)
    let out = AVAssetReaderTrackOutput(track: track, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false])
    out.alwaysCopiesSampleData = false
    reader.add(out)
    // A little either side: the decoder hands over whole packets, and the clock says which samples are ours
    let r = CMTimeScale(rate)
    reader.timeRange = CMTimeRange(start: CMTime(value: CMTimeValue(max(0, a - Int(rate / 10))), timescale: r), end: CMTime(value: CMTimeValue(b + Int(rate / 10)), timescale: r))
    guard reader.startReading() else { throw Fail("read: \(reader.error?.localizedDescription ?? "?")") }
    var at = a
    while at < b, let buf = out.copyNextSampleBuffer() {
        guard let block = CMSampleBufferGetDataBuffer(buf) else { continue }
        let n = CMBlockBufferGetDataLength(block) / 4
        if n == 0 { continue }
        let p0 = Int((CMSampleBufferGetPresentationTimeStamp(buf).seconds * rate).rounded())
        let from = max(at, p0), to = min(b, p0 + n)
        if to <= from { continue }
        if from > at { try take([Float](repeating: 0, count: from - at)) }
        var part = [Float](repeating: 0, count: to - from)
        part.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(block, atOffset: (from - p0) * 4, dataLength: (to - from) * 4, destination: $0.baseAddress!) }
        try take(part); at = to
    }
    if reader.status == .failed { throw Fail("read: \(reader.error?.localizedDescription ?? "?")") }
    if at < b { try take([Float](repeating: 0, count: b - at)) }
}
/// The same, all at once: for short stretches (a making of's pieces)
func readSpan(_ asset: AVAsset, _ track: AVAssetTrack?, _ a: Int, _ b: Int, rate: Double) throws -> [Float] {
    // No sound in it: nothing, as a take with no sound always gave
    guard let t = track, b > a else { return [] }
    var all = [Float](); all.reserveCapacity(b - a)
    try readSpan(asset, t, a, b, rate: rate) { all += $0 }
    return all
}

/// How many frames a video of these stretches has
func framesOf(_ edit: Edit) -> Int { max(1, Int((edit.segments.reduce(0) { $0 + $1.e - $1.s } * Double(FPS)).rounded())) }

/// The video's sound: each stretch that stays, with its 10 ms fades, and the whole from and to black where it's asked;
/// as long as the picture, never longer. Made a piece at a time as it's read (readSpan), handed over with its place
struct CutSound {
    let spans: [(a: Int, b: Int)], heard: Int, fades: [Fade], rate: Double
    private let fade = 480
    init(_ edit: Edit, _ all: [Fade], _ frames: Int, _ rate: Double) {
        self.rate = rate; fades = all.filter { $0.side != "mid" }
        spans = edit.segments.map { (a: Int(($0.s * rate).rounded()), b: Int(($0.e * rate).rounded())) }
        heard = min(spans.reduce(0) { $0 + $1.b - $1.a }, frames * Int(rate) / FPS)
    }
    func each(_ asset: AVAsset, _ track: AVAssetTrack, _ put: ([Float], Int) throws -> Void) throws {
        var o = 0
        for g in spans where o < heard {
            let len = g.b - g.a, f = min(fade, len / 2)
            var k = 0
            try readSpan(asset, track, g.a, g.b, rate: rate) { piece in
                var part = piece
                for i in part.indices {
                    let j = k + i, e = len - 1 - j, out = o + j
                    if j < f { part[i] *= Float(j) / Float(f) }
                    if e < f { part[i] *= Float(e) / Float(f) }
                    for x in fades {
                        let n = min(heard, Int(x.d * rate))
                        if x.side == "in", out < n { part[i] *= Float(smooth(Double(out) / Double(max(1, n)))) }
                        if x.side != "in", heard - 1 - out < n, heard - 1 - out >= 0 { part[i] *= Float(smooth(Double(heard - 1 - out) / Double(max(1, n)))) }
                    }
                }
                let room = max(0, heard - (o + k)), keep = min(room, part.count)
                if keep > 0 { try put(keep == part.count ? part : Array(part[0..<keep]), o + k) }
                k += piece.count
            }
            o += len
        }
    }
}
/// Samples into a writer's sound input, at their place, in pieces it can take
final class SoundIn {
    private let input: AVAssetWriterInput, ready: () throws -> Void
    private var fmt: CMAudioFormatDescription?
    init(_ input: AVAssetWriterInput, _ rate: Double, ready: @escaping () throws -> Void) {
        self.input = input; self.ready = ready
        var asbd = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &fmt)
    }
    func put(_ s: [Float], _ at: Int) throws {
        var i = 0
        while i < s.count {
            let n = min(4800, s.count - i)
            try ready()
            var block: CMBlockBuffer?
            CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: n * 4, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: n * 4, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
            s.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress! + i * 4, blockBuffer: block!, offsetIntoDestination: 0, dataLength: n * 4) }
            var sb: CMSampleBuffer?
            CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block!, formatDescription: fmt!, sampleCount: n, presentationTimeStamp: CMTime(value: CMTimeValue(at + i), timescale: 48000), packetDescriptions: nil, sampleBufferOut: &sb)
            if !input.append(sb!) { throw Fail("write: the sound") }
            i += n
        }
    }
}
