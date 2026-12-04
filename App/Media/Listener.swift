import AVFoundation
import Speech

/// What they say holding Space: the words as they're heard, until it's let go.
final class Listener: @unchecked Sendable {
    private let engine = AVAudioEngine(), lock = NSLock()
    private var input: AsyncStream<AnalyzerInput>.Continuation?, analyzer: SpeechAnalyzer?, stopped = false, fed = false, heard = ""
    var level: (Double) -> Void = { _ in }, hearing: (String) -> Void = { _ in }
    /// Kept, while editing: what they said, as it sounded (for the making of), and when each word sounds in it
    var keep: URL?
    private var file: AVAudioFile?
    private(set) var words: [MakingWord] = []
    private func locked<T>(_ f: () throws -> T) rethrows -> T { lock.lock(); defer { lock.unlock() }; return try f() }

    func listen(_ lang: String) async throws -> String {
        guard await Camera.allowed(.audio) else { throw Fail("the microphone isn’t allowed") }
        // On a Mac that hasn't the new one, the one there always was
        let wanted = Locale(identifier: lang)
        var new: SpeechTranscriber?, old: DictationTranscriber?
        if SpeechTranscriber.isAvailable, let l = await SpeechTranscriber.supportedLocale(equivalentTo: wanted) { new = SpeechTranscriber(locale: l, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [.audioTimeRange]) }
        else if let l = await DictationTranscriber.supportedLocale(equivalentTo: wanted) { old = DictationTranscriber(locale: l, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [.volatileResults], attributeOptions: [.audioTimeRange]) }
        guard let module: any SpeechModule = new ?? old else { throw Fail("this Mac can’t hear \(lang)") }
        // The language's model, downloaded by the Mac the first time
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [module]) { try await install.downloadAndInstall() }
        let analyzer = SpeechAnalyzer(modules: [module]), mic = engine.inputNode.outputFormat(forBus: 0)
        guard mic.sampleRate > 0, mic.channelCount > 0 else { throw Fail("no microphone") }
        let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: mic.sampleRate, channels: 1, interleaved: false)!
        let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module], considering: mono) ?? mono
        let (stream, feed) = AsyncStream<AnalyzerInput>.makeStream()
        let started = try locked { () -> Bool in
            if stopped { return false }
            var converter: AVAudioConverter?
            // Its own format, whatever it is now: asking for another (headphones just plugged) is an exception
            engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: nil) { [weak self] b, _ in
                self?.loud(b); self?.locked { self?.fed = true }
                guard let first = b.floatChannelData?[0], let m = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: b.format.sampleRate, channels: 1, interleaved: false), let one = AVAudioPCMBuffer(pcmFormat: m, frameCapacity: b.frameLength) else { return }
                one.frameLength = b.frameLength
                one.floatChannelData![0].update(from: first, count: Int(b.frameLength))
                self?.write(one)
                if converter?.inputFormat != m { converter = AVAudioConverter(from: m, to: format) }
                guard let converter, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * format.sampleRate / m.sampleRate) + 32) else { return }
                var given = false
                converter.convert(to: out, error: nil) { _, s in if given { s.pointee = .noDataNow; return nil }; given = true; s.pointee = .haveData; return one }
                if out.frameLength > 0 { feed.yield(AnalyzerInput(buffer: out)) }
            }
            engine.prepare()
            do { try engine.start() } catch { engine.inputNode.removeTap(onBus: 0); throw error }
            input = feed; self.analyzer = analyzer
            return true
        }
        if !started { return "" }
        let limit = Task { try await Task.sleep(for: .seconds(120)); self.stop() }
        defer { limit.cancel() }
        return try await withThrowingTaskGroup(of: String.self) { g in
            g.addTask { [self] in
                var settled = ""
                func take(_ piece: String, _ final: Bool) { let now = (settled + piece).trimmed; locked { heard = now }; hearing(now); if final { settled += piece } }
                // Each word said, when it sounds (from the first sound heard: where the kept sound starts)
                func timed(_ text: AttributedString) {
                    for run in text.runs {
                        guard let r = run.audioTimeRange else { continue }
                        let parts = String(text[run.range].characters).split(whereSeparator: \.isWhitespace)
                        let total = Double(max(1, parts.reduce(0) { $0 + $1.count })); var at = r.start.seconds
                        for p in parts { locked { words.append(MakingWord(text: String(p), t: at)) }; at += r.duration.seconds * Double(p.count) / total }
                    }
                }
                if let new { for try await r in new.results { take(String(r.text.characters), r.isFinal); if r.isFinal { timed(r.text) } } }
                else if let old { for try await r in old.results { take(String(r.text.characters), r.isFinal); if r.isFinal { timed(r.text) } } }
                return settled.trimmed
            }
            // Never left waiting: with no sound the recognizer may never end
            g.addTask { [self] in
                while !locked({ stopped }) { try await Task.sleep(for: .milliseconds(100)) }
                try await Task.sleep(for: .seconds(locked { fed } ? 15 : 0))
                await analyzer.cancelAndFinishNow()
                return locked { heard }
            }
            try await analyzer.start(inputSequence: stream)
            if locked({ stopped }) { try? await analyzer.finalizeAndFinishThroughEndOfInput() }
            defer { g.cancelAll() }
            return try await g.next()!
        }
    }
    func stop() {
        guard let a = locked({ () -> SpeechAnalyzer? in if stopped { return nil }; stopped = true; return analyzer }) else { return }
        engine.stop(); engine.inputNode.removeTap(onBus: 0)
        input?.finish(); input = nil
        locked { file = nil }   // closed: what was said, whole
        Task { try? await a.finalizeAndFinishThroughEndOfInput() }
    }
    /// What's heard, into the kept sound (when it's kept)
    private func write(_ b: AVAudioPCMBuffer) {
        locked {
            guard let keep else { return }
            if file == nil { file = try? AVAudioFile(forWriting: keep, settings: b.format.settings, commonFormat: .pcmFormatFloat32, interleaved: false) }
            try? file?.write(from: b)
        }
    }
    private func loud(_ b: AVAudioPCMBuffer) {
        guard let s = b.floatChannelData?[0], b.frameLength > 0 else { return }
        var sum: Float = 0
        for i in 0..<Int(b.frameLength) { sum += s[i] * s[i] }
        level(Double(((20 * log10(max((sum / Float(b.frameLength)).squareRoot(), 1e-7)) + 55) / 45)).within(0, 1))   // -55 dB (a quiet room) … -10 dB (a loud voice)
    }
}
