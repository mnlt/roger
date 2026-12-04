import AVFoundation
import CryptoKit
import Foundation

// A video made in pieces, each kept by what it is: the frames in it, every one of them worked out first (its
// sketch: Sketch.swift). A change to the video makes only the pieces whose frames changed; the others are found as
// they were made before, wherever they now fall, and the pieces are joined without encoding them again. As Nuke and
// After Effects keep a frame: by a hash of everything it's made of, never by being told what changed (Blender's
// sequencer was told, and spent years on stale frames it wasn't told about).
//
// What a piece is: the sketches of its frames, and the ground they stand on: the engine itself and the system it
// runs on (Core Image and the encoder change with it), the take (which file, as it is), the size of the video, and
// every picture any frame names (what's in its file). Where a piece ends is decided by its frames too (where a
// frame's print says so, a few seconds apart): a cut moves the frames after it, and their pieces end where they
// ended before, so they're found again.
//
// It also survives being stopped: on an iPhone the encoder is taken away when the app goes to the background, and
// "there is no way to reliably pick up where you left off" (Apple Media Engineer, forums 672056). A piece is written
// aside and named only once it's whole: run again, what's whole is kept. The sound is made once, whole (AAC can't
// be joined without gaps or clicks: each encode carries 2112 priming samples, TN2258), and encoded in the joining.
// iOS 27 writes in pieces itself (AVAssetWritingPlanner), but in order and to resume, not to keep pieces by what
// they are.

/// What everything made from a take stands on: the engine, as built, and the system under it (Core Image and the
/// encoder change with it); and the take: this file, as it is now (another file, or this one written again, is
/// another take; the same file moved keeps what it is)
func origin(_ src: URL) throws -> Data {
    var h = SHA256()
    func add(_ s: String) { h.update(data: Data((s + "\n").utf8)) }
    add(try engineItself())
    var st = stat()
    guard stat(src.path, &st) == 0 else { throw Fail("no-video") }
    add("\(st.st_dev) \(st.st_ino) \(st.st_size) \(st.st_mtimespec.tv_sec) \(st.st_mtimespec.tv_nsec)")
    return Data(h.finalize())
}
/// The engine as built (inside an app on an iPhone: the app), read once, and the system under it
private let builtAs: Result<String, Error> = Result {
    let me = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
    return SHA256.hash(data: try Data(contentsOf: me, options: .mappedIfSafe)).description + " " + ProcessInfo.processInfo.operatingSystemVersionString
}
private func engineItself() throws -> String { try builtAs.get() }
/// The ground every piece stands on: what would make the same sketches draw something else in every frame (the
/// pictures a frame names are in its own print: one image added to the video changed the ground of all, and every
/// piece was made again for one emoji)
func ground(_ src: URL, _ spec: Spec, _ story: Story) throws -> Data {
    var h = SHA256()
    h.update(data: try origin(src))
    h.update(data: Data("\(spec.w)x\(spec.h) \(story.size) \(story.turn)\n".utf8))
    return Data(h.finalize())
}
/// What the pictures a frame names are made of: each file's content, read once
final class Contents {
    let folder: URL, captions: URL?
    private var known = [String: String]()
    init(_ src: URL, _ captions: URL?) { folder = src.deletingLastPathComponent(); self.captions = captions }
    private func of(_ f: URL) -> String {
        if let k = known[f.path] { return k }
        let k = (try? Data(contentsOf: f, options: .mappedIfSafe)).map { SHA256.hash(data: $0).description } ?? "none"
        known[f.path] = k; return k
    }
    /// The files a frame draws, with what's in each, in one order
    func of(_ s: Sketch) -> String {
        var files = Set<URL>()
        func layers(_ l: [Layer]) {
            for x in l {
                switch x {
                case .pic(let p): files.insert(folder.appendingPathComponent("pic-\(p.id).png"))
                case .art(let a): files.insert(folder.appendingPathComponent("art/" + a.png))
                }
            }
        }
        layers(s.layers); layers(s.box?.below ?? [])
        for b in s.box?.backs ?? [] where b.name.hasPrefix("img:") || b.name.hasPrefix("pic:") { files.insert(folder.appendingPathComponent("pic-\(b.name.dropFirst(4)).png")) }
        if let c = captions { for a in s.over { files.insert(c.appendingPathComponent(a.png)) }; if let shot = s.shot { files.insert(c.appendingPathComponent(shot.png)) } }
        return files.sorted { $0.path < $1.path }.map { $0.lastPathComponent + " " + of($0) }.joined(separator: "\n")
    }
}
/// Each frame's print: its sketch, whole, and what the pictures it names are made of (a dissolve names the frame it
/// starts from by that frame's print, not by where it falls)
func prints(_ story: Story, _ contents: Contents) throws -> [Data] {
    let json = JSONEncoder()
    json.outputFormatting = .sortedKeys
    var out = [Data]()
    out.reserveCapacity(story.sketches.count)
    for var s in story.sketches {
        var h = SHA256()
        h.update(data: Data(contents.of(s).utf8))
        s.fades = s.fades.map { f in
            guard case .dissolve(let from, let x) = f else { return f }
            h.update(data: out[from])
            return .dissolve(from: -1, x: x)
        }
        h.update(data: try json.encode(s))
        out.append(Data(h.finalize()))
    }
    return out
}
/// Where pieces end: where a frame's print says so (about every size frames), never shorter than a third of that nor
/// longer than twice. The same frames end their pieces in the same places, wherever they fall in the video
func cuts(_ prints: [Data], _ size: Int) -> [Range<Int>] {
    let least = max(1, size / 3), most = max(least + 1, size * 2), spread = UInt64(max(1, size - least))
    var out = [Range<Int>](), a = 0
    for i in prints.indices where i > a {
        let n = i - a, v = prints[i].prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        if n >= most || (n >= least && v % spread == 0) { out.append(a..<i); a = i }
    }
    if a < prints.count { out.append(a..<prints.count) }
    return out
}

/// dir keeps the pieces between runs (those of the last five videos made there); seconds: about how long a piece is
func renderParts(_ src: URL, _ edit: Edit, _ out: URL, _ progress: URL, _ spec: Spec, _ captions: URL?, dir: URL, seconds: Double = 10) async throws {
    let stages = Stages()
    defer { stages.report("parts"); forgetPictures() }
    let fm = FileManager.default
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    let asset = AVURLAsset(url: src)
    guard let vt = try await asset.loadTracks(withMediaType: .video).first else { throw Fail("no-video") }
    // Its first progress once the face has been looked for (the app waits longer for that: it comes before any frame)
    let story = try await story(src, edit, spec, captions, stages)
    try? "0.01".write(to: progress, atomically: true, encoding: .utf8)
    let frames = story.sketches.count
    let (base, all) = try stages.time("prints") { (try ground(src, spec, story), try prints(story, Contents(src, captions))) }
    let pieces = cuts(all, max(FPS, Int(seconds * Double(FPS))))
    func name(_ r: Range<Int>) -> String {
        var h = SHA256(); h.update(data: base); h.update(data: Data("\(r.count)".utf8)); for i in r { h.update(data: all[i]) }
        return Data(h.finalize()).map { String(format: "%02x", $0) }.joined()
    }
    let names = pieces.map(name)
    // Written aside, named once whole: what's left aside was stopped halfway
    for f in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where f.hasPrefix(".") { try? fm.removeItem(at: dir.appendingPathComponent(f)) }
    // The sound, by what it's made of (the engine, the take, its stretches, its fades, how long: not the pictures),
    // made meanwhile when it isn't there
    let order = JSONEncoder(); order.outputFormatting = .sortedKeys
    var h = SHA256(); h.update(data: try origin(src))
    h.update(data: try order.encode(edit.segments)); h.update(data: try order.encode(spec.fades ?? [])); h.update(data: Data("\(frames)".utf8))
    let soundName = "sound-" + Data(h.finalize()).map { String(format: "%02x", $0) }.joined() + ".f32", sound = dir.appendingPathComponent(soundName)
    let made = Task {
        if fm.fileExists(atPath: sound.path) { return }
        let aside = dir.appendingPathComponent("." + soundName)
        try await stages.time("sound") { try await writeSound(src, edit, spec, frames, aside) }
        try fm.moveItem(at: aside, to: sound)
    }
    defer { made.cancel() }
    let missing = pieces.indices.filter { !fm.fileExists(atPath: dir.appendingPathComponent(names[$0] + ".mp4").path) }
    let todo = Dictionary(missing.map { (names[$0], pieces[$0].count) }) { a, _ in a }.values.reduce(0, +)
    FileHandle.standardError.write("pieces: \(missing.count) of \(pieces.count) to make, \(todo) of \(frames) frames\n".data(using: .utf8)!)

    if !missing.isEmpty {
        let painter = Painter(story, spec, src.deletingLastPathComponent(), captions)
        try stages.time("prepare") { try painter.prepare() }
        let ci = renderContext(), box = CGRect(x: 0, y: 0, width: spec.w, height: spec.h)
        let take = Frames(asset, vt, story.times), frozen = Frozen(story, ci, bt709)
        var done = 0, whole = Set<String>()
        // The same piece twice in a video (the same words said twice): made once
        for i in missing where whole.insert(names[i]).inserted {
            let r = pieces[i], final = dir.appendingPathComponent(names[i] + ".mp4"), aside = dir.appendingPathComponent("." + names[i] + ".mp4")
            let (writer, vin, pool) = try pictureWriter(aside, spec)
            guard writer.startWriting() else { throw Fail("write: \(writer.error?.localizedDescription ?? "?")") }
            writer.startSession(atSourceTime: .zero)
            // A dissolve in it that starts from a frame before it: that frame is drawn first, to be remembered, not written
            for j in Set(r.flatMap { n in story.sketches[n].fades.compactMap { f -> Int? in if case .dissolve(let from, _) = f, from < r.lowerBound { return from }; return nil } }).sorted() {
                let s = story.sketches[j], d = try poolFrame(pool)
                try autoreleasepool { try stages.time("gpu") { ci.render(try painter.draw(s, try take.frame(s.take), frozen.frame), to: d, bounds: box, colorSpace: bt709) } }
                frozen.keep(j, d)
            }
            let flight = InFlight(ci, stages) { b, at in
                Drawn.note(r.lowerBound + Int(at.value), b)
                try stages.time("writer") { try waitFor(vin, writer) }
                if !pool.append(b, withPresentationTime: at) { throw Fail("write: \(writer.error?.localizedDescription ?? "?")") }
            }
            for n in r {
                let s = story.sketches[n]
                let px = try stages.time("decode") { try take.frame(s.take) }
                try autoreleasepool {
                    let img = try painter.draw(s, px, frozen.frame)
                    let d = try poolFrame(pool)
                    try flight.draw(img, into: d, box, bt709, at: CMTime(value: CMTimeValue(n - r.lowerBound), timescale: CMTimeScale(FPS)))
                    if frozen.needed.contains(n) { try flight.finish(); frozen.keep(n, d) }
                }
                done += 1
                if done % 8 == 0 { try? String(0.02 + 0.93 * Double(done) / Double(todo)).write(to: progress, atomically: true, encoding: .utf8) }
            }
            try flight.finish()
            vin.markAsFinished()
            writer.endSession(atSourceTime: CMTime(value: CMTimeValue(r.count), timescale: CMTimeScale(FPS)))
            await writer.finishWriting()
            if writer.status != .completed { throw Fail("write: \(writer.error?.localizedDescription ?? "?")") }
            try? fm.removeItem(at: final)
            try fm.moveItem(at: aside, to: final)
        }
    }
    try await made.value
    try? "0.96".write(to: progress, atomically: true, encoding: .utf8)
    try await stages.time("join") { try await joinPieces(names.map { dir.appendingPathComponent($0 + ".mp4") }, sound, frames, out) }
    keepRecent(dir, names + [soundName])
    Drawn.save()
    try? "1".write(to: progress, atomically: true, encoding: .utf8)
}

/// What's kept: the pieces of the last five videos made here (changes undone and changed again find their pieces;
/// they share most of their pieces, so it's little more than one video); the rest goes
func keepRecent(_ dir: URL, _ now: [String]) {
    let list = dir.appendingPathComponent("recent.json"), fm = FileManager.default
    var recent = (try? JSONDecoder().decode([[String]].self, from: Data(contentsOf: list))) ?? []
    recent = Array(([now] + recent).prefix(5))
    try? JSONEncoder().encode(recent).write(to: list, options: .atomic)
    let keep = Set(recent.flatMap { $0 }.map { $0.hasSuffix(".f32") ? $0 : $0 + ".mp4" })
    for f in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where (f.hasSuffix(".mp4") || f.hasSuffix(".f32")) && !keep.contains(f) && !f.hasPrefix(".") {
        try? fm.removeItem(at: dir.appendingPathComponent(f))
    }
}

/// The video's sound alone, whole, as render would put it, kept raw (32-bit float, 48 kHz): encoded once, into the
/// final file, by joinPieces. Kept as AAC and joined, it came 2111 samples late: its encoder's priming became sound
func writeSound(_ src: URL, _ edit: Edit, _ spec: Spec, _ frames: Int, _ out: URL) async throws {
    let asset = AVURLAsset(url: src), rate = 48000.0
    try? FileManager.default.removeItem(at: out)
    let cut = CutSound(edit, spec.fades ?? [], frames, rate)
    FileManager.default.createFile(atPath: out.path, contents: nil)
    guard let track = try await asset.loadTracks(withMediaType: .audio).first, cut.heard > 0 else { return }
    let h = try FileHandle(forWritingTo: out)
    defer { try? h.close() }
    try cut.each(asset, track) { samples, _ in samples.withUnsafeBytes { h.write(Data($0)) } }
}

/// The pieces one after another, as they are (not encoded again), and the sound under them, encoded once: a writer,
/// as a render's, so the sound is placed exactly as when it's made in one go
func joinPieces(_ pieces: [URL], _ sound: URL, _ frames: Int, _ out: URL) async throws {
    let rate = 48000.0
    let part = out.deletingLastPathComponent().appendingPathComponent("." + out.lastPathComponent)
    try? FileManager.default.removeItem(at: part)
    let writer = try AVAssetWriter(outputURL: part, fileType: .mp4)
    // The first piece says what the pictures are (they're all made alike)
    guard let first = pieces.first, let t0 = try await AVURLAsset(url: first).loadTracks(withMediaType: .video).first,
          let hint = try await t0.load(.formatDescriptions).first else { throw Fail("join: no pictures") }
    let vin = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: hint)
    vin.expectsMediaDataInRealTime = false
    writer.add(vin)
    let samples = (try? FileManager.default.attributesOfItem(atPath: sound.path)[.size] as? Int).map { ($0 ?? 0) / 4 } ?? 0
    let ain = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 160_000])
    ain.expectsMediaDataInRealTime = false
    if samples > 0 { writer.add(ain) }
    guard writer.startWriting() else { throw Fail("write: \(writer.error?.localizedDescription ?? "?")") }
    writer.startSession(atSourceTime: .zero)
    func wait(_ i: AVAssetWriterInput) throws { while !i.isReadyForMoreMediaData { if writer.status == .failed { throw Fail("write: \(writer.error?.localizedDescription ?? "?")") }; usleep(1500) } }
    // The sound, beside: from the raw file, a piece at a time
    let soundDone = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var soundError: Error?
    Thread.detachNewThread {
        defer { if samples > 0 { ain.markAsFinished() }; soundDone.signal() }
        guard samples > 0, let h = try? FileHandle(forReadingFrom: sound) else { return }
        defer { try? h.close() }
        let into = SoundIn(ain, rate) { try wait(ain) }
        var at = 0
        do {
            while let d = try h.read(upToCount: 48000 * 4), !d.isEmpty {
                let f = d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
                try into.put(f, at); at += f.count
            }
        } catch { soundError = error }
    }
    // The pictures, piece after piece, each moved to where it goes
    var offset = CMTime.zero
    for p in pieces {
        let a = AVURLAsset(url: p)
        guard let t = try await a.loadTracks(withMediaType: .video).first else { throw Fail("join: a piece has no picture") }
        let r = try AVAssetReader(asset: a), o = AVAssetReaderTrackOutput(track: t, outputSettings: nil)
        o.alwaysCopiesSampleData = false; r.add(o)
        guard r.startReading() else { throw Fail("read: \(r.error?.localizedDescription ?? "?")") }
        // A piece's first picture is shown a little after its first is decoded (H.264 reorders frames): each piece
        // is placed by when its first picture shows, or every frame after it came 2 frames late
        var start: CMTime?
        while let b = o.copyNextSampleBuffer() {
            if CMSampleBufferGetNumSamples(b) == 0 { continue }
            var timing = CMSampleTimingInfo()
            CMSampleBufferGetSampleTimingInfo(b, at: 0, timingInfoOut: &timing)
            let s0 = start ?? timing.presentationTimeStamp; start = s0
            let shift = offset - s0
            timing.presentationTimeStamp = timing.presentationTimeStamp + shift
            if timing.decodeTimeStamp.isValid { timing.decodeTimeStamp = timing.decodeTimeStamp + shift }
            var moved: CMSampleBuffer?
            CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: b, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &moved)
            try wait(vin)
            if let m = moved, !vin.append(m) { throw Fail("write: \(writer.error?.localizedDescription ?? "?")") }
        }
        if r.status == .failed { throw Fail("read: \(r.error?.localizedDescription ?? "?")") }
        offset = offset + (try await t.load(.timeRange)).duration
    }
    vin.markAsFinished()
    while soundDone.wait(timeout: .now()) == .timedOut { try await Task.sleep(nanoseconds: 2_000_000) }
    if let e = soundError { throw e }
    writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frames), timescale: CMTimeScale(FPS)))
    await writer.finishWriting()
    if writer.status != .completed { throw Fail("write: \(writer.error?.localizedDescription ?? "?")") }
    try? FileManager.default.removeItem(at: out)
    try FileManager.default.moveItem(at: part, to: out)
}
