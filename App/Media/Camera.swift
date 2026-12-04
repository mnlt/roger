import AVFoundation

/// The camera, always on while they get ready; the microphone, only while a part is being recorded.
/// Each second goes to disk as it's recorded.
final class Camera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum Trouble: Error { case permission, missing, busy }
    let session = AVCaptureSession()
    private let sound = AVCaptureSession(), queue = DispatchQueue(label: "camera"), videoOut = AVCaptureVideoDataOutput(), audioOut = AVCaptureAudioDataOutput()
    private var part: Part?
    var ended: () -> Void = {}          // it was unplugged, or taken away

    static func devices(_ kind: AVMediaType) -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: kind == .video ? [.builtInWideAngleCamera, .external, .continuityCamera] : [.microphone], mediaType: kind, position: .unspecified).devices
            .filter { ![0x76697274, 0x67727570].contains($0.transportType) }   // not the ones apps make up
    }
    /// The one they chose, or the Mac's if it isn't there
    static func device(_ kind: AVMediaType, _ name: String) -> AVCaptureDevice? { devices(kind).first { plain($0.localizedName) == plain(name) && !name.isEmpty } ?? AVCaptureDevice.default(for: kind) ?? devices(kind).first }
    /// What kind it is, never its name
    static func kind(_ k: AVMediaType, _ name: String) -> String {
        guard let d = device(k, name) else { return "none" }
        if k == .audio { return d.transportType == 0x626c746e ? "builtin" : "other" }
        return d.deviceType == .continuityCamera ? "iphone" : d.deviceType == .builtInWideAngleCamera ? "builtin" : "external"
    }
    static func allowed(_ kind: AVMediaType) async -> Bool { AVCaptureDevice.authorizationStatus(for: kind) == .authorized ? true : await AVCaptureDevice.requestAccess(for: kind) }

    func open(_ name: String) async throws {
        guard await Camera.allowed(.video) else { throw Trouble.permission }
        guard let d = Camera.device(.video, name) else { throw Trouble.missing }
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            queue.async { [self] in
                do {
                    let input = try AVCaptureDeviceInput(device: d)
                    session.beginConfiguration()
                    session.inputs.forEach(session.removeInput)
                    guard session.canAddInput(input) else { session.commitConfiguration(); throw Trouble.busy }
                    session.addInput(input)
                    if session.outputs.isEmpty {
                        videoOut.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
                        videoOut.alwaysDiscardsLateVideoFrames = false
                        videoOut.setSampleBufferDelegate(self, queue: queue)
                        if session.canAddOutput(videoOut) { session.addOutput(videoOut) }
                    }
                    session.sessionPreset = session.canSetSessionPreset(.hd1920x1080) ? .hd1920x1080 : .high
                    session.commitConfiguration()
                    // Exactly one of its own: another is an exception that takes the app down (a webcam at 29.97, or at 30.00003)
                    let thirty = CMTime(value: 1, timescale: 30), ranges = d.activeFormat.videoSupportedFrameRateRanges
                    let wanted = ranges.contains { $0.minFrameDuration <= thirty && thirty <= $0.maxFrameDuration } ? thirty : ranges.filter { $0.maxFrameRate > 23 && $0.maxFrameRate < 31 }.max { $0.maxFrameRate < $1.maxFrameRate }?.minFrameDuration
                    if let wanted, (try? d.lockForConfiguration()) != nil { d.activeVideoMinFrameDuration = wanted; d.activeVideoMaxFrameDuration = wanted; d.unlockForConfiguration() }
                    session.startRunning()
                    guard session.isRunning else { throw Trouble.busy }
                    c.resume()
                } catch { c.resume(throwing: error is Trouble ? error : Trouble.busy) }
            }
        }
        NotificationCenter.default.removeObserver(self)
        NotificationCenter.default.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification, object: d, queue: .main) { [weak self] _ in self?.ended() }
    }
    func close() { queue.async { [self] in session.stopRunning(); session.beginConfiguration(); session.inputs.forEach(session.removeInput); session.commitConfiguration() } }

    /// It says it's recording once it really is: nothing said before would be in it
    func start(_ url: URL, mic name: String) async throws {
        guard await Camera.allowed(.audio) else { throw Trouble.permission }
        guard let d = Camera.device(.audio, name) else { throw Trouble.missing }
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            queue.async { [self] in
                do {
                    let input = try AVCaptureDeviceInput(device: d)
                    sound.beginConfiguration()
                    sound.inputs.forEach(sound.removeInput)
                    guard sound.canAddInput(input) else { sound.commitConfiguration(); throw Trouble.busy }
                    sound.addInput(input)
                    if sound.outputs.isEmpty { // Whatever the microphone (eight channels, 16 kHz over Bluetooth), always the same
                        audioOut.audioSettings = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
                        audioOut.setSampleBufferDelegate(self, queue: queue); if sound.canAddOutput(audioOut) { sound.addOutput(audioOut) } }
                    sound.commitConfiguration()
                    sound.startRunning()
                    guard sound.isRunning else { throw Trouble.busy }
                    let p = try Part(url)
                    var answered = false
                    p.began = { if !answered { answered = true; c.resume() } }
                    p.failed = { if !answered { answered = true; c.resume(throwing: Trouble.busy) } }
                    part = p
                    queue.asyncAfter(deadline: .now() + 8) { [self] in if !answered { answered = true; part?.writer.cancelWriting(); part = nil; sound.stopRunning(); c.resume(throwing: Trouble.busy) } }
                } catch { sound.stopRunning(); c.resume(throwing: error is Trouble ? error : Trouble.busy) }
            }
        }
        NotificationCenter.default.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification, object: d, queue: .main) { [weak self] _ in self?.ended() }
    }
    /// A moment more, so the last syllable is never cut. How long the part is
    func stop(after s: Double) async throws -> Double {
        try? await Task.sleep(for: .seconds(s))
        return try await withCheckedThrowingContinuation { c in
            queue.async { [self] in
                guard let p = part else { c.resume(returning: 0); return }
                part = nil
                sound.stopRunning()
                p.finish { r in c.resume(with: r) }
            }
        }
    }
    /// Asked holding Space while editing: their face, without sound (their voice is kept apart), for the making of
    private var clip: Clip?
    func film(_ url: URL) { queue.async { [self] in clip = try? Clip(url) } }
    /// Done filming: when its first picture was taken (the Mac's clock, seconds); nil: nothing was filmed
    func cut() async -> Double? {
        await withCheckedContinuation { c in
            queue.async { [self] in
                guard let k = clip else { c.resume(returning: nil); return }
                clip = nil
                k.finish { c.resume(returning: $0) }
            }
        }
    }
    func captureOutput(_ output: AVCaptureOutput, didOutput b: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === videoOut, let k = clip {
            let t = CMSyncConvertTime(CMSampleBufferGetPresentationTimeStamp(b), from: session.synchronizationClock ?? CMClockGetHostTimeClock(), to: CMClockGetHostTimeClock())
            k.take(b, t)
        }
        guard let part else { return }
        // Two sessions, each with its clock: both told by the Mac's
        let clock = (output === videoOut ? session : sound).synchronizationClock ?? CMClockGetHostTimeClock()
        let t = CMSyncConvertTime(CMSampleBufferGetPresentationTimeStamp(b), from: clock, to: CMClockGetHostTimeClock())
        part.take(b, t, video: output === videoOut)
    }
}

/// Pictures only, small: a few seconds of their face while they ask
final class Clip {
    let writer: AVAssetWriter
    private var input: AVAssetWriterInput?, from: CMTime?
    init(_ url: URL) throws { try? FileManager.default.removeItem(at: url); writer = try AVAssetWriter(url: url, fileType: .mov) }
    func take(_ b: CMSampleBuffer, _ t: CMTime) {
        if from == nil {
            guard let f = CMSampleBufferGetFormatDescription(b) else { return }
            let size = CMVideoFormatDescriptionGetDimensions(f), k = min(1, 720 / Double(max(size.width, size.height)))
            let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(Double(size.width) * k) / 2 * 2, AVVideoHeightKey: Int(Double(size.height) * k) / 2 * 2,
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 3_000_000, AVVideoExpectedSourceFrameRateKey: 30, AVVideoMaxKeyFrameIntervalKey: 30]])
            v.expectsMediaDataInRealTime = true
            guard writer.canAdd(v) else { return }
            writer.add(v)
            guard writer.startWriting() else { return }
            writer.startSession(atSourceTime: t); input = v; from = t
        }
        guard let input, writer.status == .writing, input.isReadyForMoreMediaData else { return }
        let d = t - CMSampleBufferGetPresentationTimeStamp(b)
        if d == .zero { input.append(b); return }
        var info = CMSampleTimingInfo(duration: CMSampleBufferGetDuration(b), presentationTimeStamp: t, decodeTimeStamp: .invalid), out: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: b, sampleTimingEntryCount: 1, sampleTimingArray: &info, sampleBufferOut: &out)
        if let out { input.append(out) }
    }
    func finish(_ done: @escaping (Double?) -> Void) {
        guard let from, writer.status == .writing else { writer.cancelWriting(); done(nil); return }
        input?.markAsFinished()
        writer.finishWriting { [writer] in done(writer.status == .completed ? from.seconds : nil) }
    }
}

/// A stretch between pauses: a file of its own
final class Part {
    let writer: AVAssetWriter
    private var video: AVAssetWriterInput?, audio: AVAssetWriterInput?, from: CMTime?, last = CMTime.zero, heard: CMFormatDescription?
    var began: () -> Void = {}, failed: () -> Void = {}
    init(_ url: URL) throws { writer = try AVAssetWriter(url: url, fileType: .mov)   // QuickTime inside: the only one that can be read when it was cut short
        writer.movieFragmentInterval = CMTime(value: 1, timescale: 1); writer.shouldOptimizeForNetworkUse = false }
    func take(_ b: CMSampleBuffer, _ t: CMTime, video isVideo: Bool) {
        guard let format = CMSampleBufferGetFormatDescription(b) else { return }
        if !isVideo { heard = format }
        // Ready once both the sound and the picture come
        if isVideo, from == nil, let heard {
            let size = CMVideoFormatDescriptionGetDimensions(format)
            let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 16_000_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel, AVVideoExpectedSourceFrameRateKey: 30, AVVideoMaxKeyFrameIntervalKey: 30]])
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 192_000], sourceFormatHint: heard)
            v.expectsMediaDataInRealTime = true; a.expectsMediaDataInRealTime = true
            guard writer.canAdd(v), writer.canAdd(a) else { failed(); return }
            writer.add(v); writer.add(a)
            guard writer.startWriting() else { failed(); return }
            writer.startSession(atSourceTime: t)
            video = v; audio = a; from = t; began()
        }
        guard let from, t >= from, writer.status == .writing, let input = isVideo ? video : audio, input.isReadyForMoreMediaData, let moved = at(b, t) else { return }
        if input.append(moved), isVideo { last = t }
    }
    private func at(_ b: CMSampleBuffer, _ t: CMTime) -> CMSampleBuffer? {
        let d = t - CMSampleBufferGetPresentationTimeStamp(b)
        if d == .zero { return b }
        var n: CMItemCount = 0
        CMSampleBufferGetSampleTimingInfoArray(b, entryCount: 0, arrayToFill: nil, entriesNeededOut: &n)
        var info = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(), count: n)
        CMSampleBufferGetSampleTimingInfoArray(b, entryCount: n, arrayToFill: &info, entriesNeededOut: &n)
        for i in info.indices { info[i].presentationTimeStamp = info[i].presentationTimeStamp + d; if info[i].decodeTimeStamp.isValid { info[i].decodeTimeStamp = info[i].decodeTimeStamp + d } }
        var out: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: b, sampleTimingEntryCount: n, sampleTimingArray: &info, sampleBufferOut: &out)
        return out
    }
    func finish(_ done: @escaping (Result<Double, Error>) -> Void) {
        guard let from, writer.status == .writing else { done(writer.error.map { .failure($0) } ?? .success(0)); return }
        video?.markAsFinished(); audio?.markAsFinished()
        let long = (last - from).seconds
        writer.finishWriting { [writer] in done(writer.status == .completed ? .success(long) : .failure(writer.error ?? Fail("the recording couldn’t be saved"))) }
    }
}
