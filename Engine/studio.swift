// The app's engine: hears, polishes and renders. All on this Mac.
//   studio analyze <video> <auto|es|en> <out.json>
//   studio render  <video> <edit.json> <out.mp4> <progress file> [frame.json] [captions dir]
//   studio words   <video> <es|en>                       (a check: what is heard, with times)
import AVFoundation
import CoreImage
import Foundation
import NaturalLanguage
import Speech
import Vision



// MARK: -

@main struct Studio {
    static func main() async {
        let a = CommandLine.arguments
        do {
            switch a.count > 1 ? a[1] : "" {
            case "analyze":
                let asset = AVURLAsset(url: URL(fileURLWithPath: a[2]))
                let length = try await asset.load(.duration).seconds
                let pcm = (try? await loadAudio(asset, rate: 16000)) ?? []
                var edit: Edit
                if pcm.count < 1600 || pcm.allSatisfy({ abs($0) < 0.0005 }) {
                    edit = Edit(language: a[3], duration: length, out: length, fillers: 0, silences: 0, repeats: 0, segments: [Span(s: 0, e: length)], words: [], heard: [], speech: false)
                } else {
                    let (lang, words) = try await hear(pcm, a[3])
                    edit = polish(pcm, lang, cued(words), nil, pausesOf(URL(fileURLWithPath: a[2])))
                }
                if !edit.speech { edit.segments = split(edit.segments, pausesOf(URL(fileURLWithPath: a[2]))) }
                edit.frames = framed(edit)
                edit.duration = max(length, edit.duration)
                try JSONEncoder().encode(edit).write(to: URL(fileURLWithPath: a[4]), options: .atomic)
            case "compare":  // a check: <one.mp4> <other.mp4>: how far each frame is, 0 to 255: the mean, and the worst of a 16×16 patch
                func open(_ p: String) async throws -> AVAssetReaderTrackOutput {
                    let asset = AVURLAsset(url: URL(fileURLWithPath: p)), r = try AVAssetReader(asset: asset)
                    let o = AVAssetReaderTrackOutput(track: try await asset.loadTracks(withMediaType: .video)[0], outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
                    r.add(o); r.startReading(); readers.append(r); return o
                }
                var readers = [AVAssetReader]()
                let one = try await open(a[2]), two = try await open(a[3])
                var n = 0, worst = 0.0, total = 0.0, patch = 0.0, at = 0
                while let x = one.copyNextSampleBuffer(), let y = two.copyNextSampleBuffer() {
                    guard let p = CMSampleBufferGetImageBuffer(x), let q = CMSampleBufferGetImageBuffer(y) else { continue }
                    CVPixelBufferLockBaseAddress(p, .readOnly); CVPixelBufferLockBaseAddress(q, .readOnly)
                    let w = CVPixelBufferGetWidth(p), h = CVPixelBufferGetHeight(p), sp = CVPixelBufferGetBytesPerRowOfPlane(p, 0), sq = CVPixelBufferGetBytesPerRowOfPlane(q, 0)
                    let bp = CVPixelBufferGetBaseAddressOfPlane(p, 0)!.assumingMemoryBound(to: UInt8.self), bq = CVPixelBufferGetBaseAddressOfPlane(q, 0)!.assumingMemoryBound(to: UInt8.self)
                    var sum = 0
                    for by in stride(from: 0, to: h - 15, by: 16) { for bx in stride(from: 0, to: w - 15, by: 16) {
                        var s = 0
                        for yy in stride(from: by, to: by + 16, by: 2) { for xx in stride(from: bx, to: bx + 16, by: 2) { s += abs(Int(bp[yy * sp + xx]) - Int(bq[yy * sq + xx])) } }
                        sum += s; patch = max(patch, Double(s) / 64)
                    } }
                    let mean = Double(sum) / Double((w / 16) * (h / 16) * 64)
                    if mean > worst { worst = mean; at = n }
                    total += mean; n += 1
                    CVPixelBufferUnlockBaseAddress(p, .readOnly); CVPixelBufferUnlockBaseAddress(q, .readOnly)
                }
                let more = (one.copyNextSampleBuffer() != nil) != (two.copyNextSampleBuffer() != nil)
                print(String(format: "%d frames%@, mean %.3f, worst frame %.3f (%d), worst patch %.1f", n, more ? " (not the same)" : "", total / Double(max(1, n)), worst, at, patch))
            case "recut":    // <video> <edit.json>, the choices on stdin: the same take, cut as the editor says
                let file = URL(fileURLWithPath: a[3])
                let was = try JSONDecoder().decode(Edit.self, from: Data(contentsOf: file))
                let choices = try JSONDecoder().decode(Choices.self, from: FileHandle.standardInput.readDataToEndOfFile())
                let pcm = try await loadAudio(AVURLAsset(url: URL(fileURLWithPath: a[2])), rate: 16000)
                var edit = polish(pcm, was.language, was.heard, choices, pausesOf(URL(fileURLWithPath: a[2])))
                if !edit.speech { throw Fail("nothing left") }
                edit.duration = was.duration
                edit.frames = framed(edit, choices.same == true ? was : nil)
                try JSONEncoder().encode(edit).write(to: file, options: .atomic)
            case "stitch":   // <out> <w> <h> <video[@from@to]>…: one after another, each in the frame (whole, or that stretch)
                try await stitch(URL(fileURLWithPath: a[2]), CGSize(width: Double(a[3])!, height: Double(a[4])!), a.dropFirst(5).map { URL(fileURLWithPath: $0) })
            case "join":     // the parts recorded between pauses, as one take
                try await join(URL(fileURLWithPath: a[2]))
            case "ears":     // the voice models it hears with, brought once: prints how much, of 1
                // Each on its own: one that can't be brought never leaves it deaf
                var mods: [any SpeechModule] = [], got = 0, wrong: Error?
                for id in ["es_ES", "en_US"] {
                    if SpeechTranscriber.isAvailable, let l = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: id)) { mods.append(SpeechTranscriber(locale: l, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange, .transcriptionConfidence])) }
                    if let l = await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: id)) { mods.append(DictationTranscriber(locale: l, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [], attributeOptions: [.audioTimeRange, .transcriptionConfidence])) }
                }
                if mods.isEmpty { throw Fail("this Mac can't hear speech") }
                for (i, m) in mods.enumerated() {
                    do {
                        if let r = try await AssetInventory.assetInstallationRequest(supporting: [m]) {
                            let watch = Task { while !Task.isCancelled { print((Double(i) + r.progress.fractionCompleted) / Double(mods.count)); fflush(stdout); try await Task.sleep(for: .milliseconds(300)) } }
                            defer { watch.cancel() }
                            try await r.downloadAndInstall()
                        }
                        got += 1
                    } catch { wrong = error }
                }
                if got == 0, let wrong { throw wrong }
                print(1.0)
            case "devices":  // the cameras and microphones there are, by name
                func names(_ types: [AVCaptureDevice.DeviceType], _ m: AVMediaType) -> [String] { AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: m, position: .unspecified).devices.filter { ![0x76697274, 0x67727570].contains($0.transportType) }.map(\.localizedName) }   // not the ones apps make up
                print(String(data: try JSONEncoder().encode(["video": names([.builtInWideAngleCamera, .external, .continuityCamera], .video), "audio": names([.microphone], .audio)]), encoding: .utf8)!)
            case "plain":    // the whole take, untouched
                let length = try await AVURLAsset(url: URL(fileURLWithPath: a[2])).load(.duration).seconds
                try JSONEncoder().encode(Edit(language: "", duration: length, out: length, fillers: 0, silences: 0, repeats: 0, segments: split([Span(s: 0, e: length)], pausesOf(URL(fileURLWithPath: a[2]))), words: [], heard: [], speech: false)).write(to: URL(fileURLWithPath: a[3]), options: .atomic)
            case "unpack":   // pictures from the page: lines of "name base64"
                while let line = readLine() {
                    let p = line.split(separator: " ")
                    if p.count == 2, let d = Data(base64Encoded: String(p[1])) { try d.write(to: URL(fileURLWithPath: a[2]).appendingPathComponent(String(p[0]))) }
                }
            case "tidy":     // the last three takes stay; older ones go to the Trash
                let takes = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: a[2]), includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix("t") }.sorted { $0.lastPathComponent < $1.lastPathComponent }
                for old in takes.dropLast(3) { try FileManager.default.trashItem(at: old, resultingItemURL: nil) }
            case "words":
                let pcm = try await loadAudio(AVURLAsset(url: URL(fileURLWithPath: a[2])), rate: 16000)
                let words: [Word]
                if a[3].hasPrefix("d:") { words = try await dictate(writeWav(pcm), String(a[3].dropFirst(2))) } else { words = cued(try await hear(pcm, a[3]).1) }
                for w in words { print(String(format: "%.2f %.2f %.2f %@", w.s, w.e, w.c, w.text) + (w.z == true ? " *" : "")) }
            case "cue":      // a check: which words of a sentence count as the cue
                let t = a[2].split(separator: " ").enumerated().map { Word(text: String($1), s: Double($0) * 0.3, e: Double($0) * 0.3 + 0.3, c: 1) }
                print(cued(t).filter { $0.z == true }.map(\.text).joined(separator: " "))
            case "making":   // <spec.json>: the making of a video, each order as a moment (App/Core/Making.swift says what)
                try await making(JSONDecoder().decode(MakingSpec.self, from: Data(contentsOf: URL(fileURLWithPath: a[2]))))
            case "render":
                let edit = try JSONDecoder().decode(Edit.self, from: Data(contentsOf: URL(fileURLWithPath: a[3])))
                let spec = a.count > 6 ? try JSONDecoder().decode(Spec.self, from: Data(contentsOf: URL(fileURLWithPath: a[6]))) : Spec()
                try await render(URL(fileURLWithPath: a[2]), edit, URL(fileURLWithPath: a[4]), URL(fileURLWithPath: a[5]), spec, a.count > 7 ? URL(fileURLWithPath: a[7]) : nil)
            case "prints":   // a check: <video> <edit.json> <frame.json> [captions dir]: each frame's print, a line each
                             // (the same print, the same picture: what decides which pieces of a video are made again).
                             // ROGER_SKETCH=<frame>: that frame's sketch too, on stderr
                let edit = try JSONDecoder().decode(Edit.self, from: Data(contentsOf: URL(fileURLWithPath: a[3])))
                let spec = try JSONDecoder().decode(Spec.self, from: Data(contentsOf: URL(fileURLWithPath: a[4])))
                let caps = a.count > 5 ? URL(fileURLWithPath: a[5]) : nil
                let s = try await story(URL(fileURLWithPath: a[2]), edit, spec, caps, Stages())
                if let n = ProcessInfo.processInfo.environment["ROGER_SKETCH"].flatMap(Int.init) { let j = JSONEncoder(); j.outputFormatting = [.sortedKeys, .prettyPrinted]; FileHandle.standardError.write(try j.encode(s.sketches[n])) }
                for p in try prints(s, Contents(URL(fileURLWithPath: a[2]), caps)) { print(p.map { String(format: "%02x", $0) }.joined()) }
            case "parts":    // <video> <edit.json> <out.mp4> <progress> <frame.json> <pieces dir> [seconds a piece] [captions dir]:
                             // as render, in pieces that are kept; run again with the same dir to go on
                let edit = try JSONDecoder().decode(Edit.self, from: Data(contentsOf: URL(fileURLWithPath: a[3])))
                let spec = try JSONDecoder().decode(Spec.self, from: Data(contentsOf: URL(fileURLWithPath: a[6])))
                try await renderParts(URL(fileURLWithPath: a[2]), edit, URL(fileURLWithPath: a[4]), URL(fileURLWithPath: a[5]), spec, a.count > 9 ? URL(fileURLWithPath: a[9]) : nil,
                    dir: URL(fileURLWithPath: a[7]), seconds: a.count > 8 ? Double(a[8]) ?? 10 : 10)
            case "where":    // <video> <edit.json> <w> <h> <where captions start>: the face in the frame, with nothing put: [[t, x, y, w, h]]
                let edit = try JSONDecoder().decode(Edit.self, from: Data(contentsOf: URL(fileURLWithPath: a[3])))
                print(String(data: try JSONEncoder().encode(try await whereFaces(URL(fileURLWithPath: a[2]), edit, CGFloat(Double(a[4])!), CGFloat(Double(a[5])!), CGFloat(Double(a[6])!))), encoding: .utf8)!)
            case "image":    // <in> <out.png> <small.jpg>: upright, not huge; prints its size and the text in it
                guard let s = CGImageSourceCreateWithURL(URL(fileURLWithPath: a[2]) as CFURL, nil),
                      let big = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 3200] as CFDictionary) else { throw Fail("it isn't an image") }
                let rgb = CGColorSpace(name: CGColorSpace.sRGB)!, one = CIImage(cgImage: big), ci = CIContext()
                try ci.writePNGRepresentation(of: one, to: URL(fileURLWithPath: a[3]), format: .RGBA8, colorSpace: rgb)
                let k = min(1, 1200 / CGFloat(max(big.width, big.height))), small = one.transformed(by: CGAffineTransform(scaleX: k, y: k), highQualityDownsample: true)
                try ci.writeJPEGRepresentation(of: small.composited(over: CIImage(color: CIColor(red: 0.72, green: 0.72, blue: 0.72)).cropped(to: small.extent)), to: URL(fileURLWithPath: a[4]), colorSpace: rgb)
                let read = VNRecognizeTextRequest()
                read.recognitionLanguages = ["es-ES", "en-US"]
                try? VNImageRequestHandler(cgImage: big).perform([read])
                let text = (read.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " · ")
                // See-through: a good part of it really is
                let tw = 96, th = 96
                var bits = [UInt8](repeating: 0, count: tw * th * 4)
                CGContext(data: &bits, width: tw, height: th, bitsPerComponent: 8, bytesPerRow: tw * 4, space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(big, in: CGRect(x: 0, y: 0, width: tw, height: th))
                let holes = stride(from: 3, to: bits.count, by: 4).filter { bits[$0] < 200 }.count
                struct Made: Codable { var w: Int; var h: Int; var text: String; var alpha: Bool }
                print(String(data: try JSONEncoder().encode(Made(w: big.width, h: big.height, text: String(text.prefix(600)), alpha: holes * 100 > tw * th)), encoding: .utf8)!)
            case "see":      // <picture>: where its faces, its texts and what draws the eye are, and what's left without plain borders (of 1, from the top left)
                print(String(data: try JSONEncoder().encode(try see(URL(fileURLWithPath: a[2]))), encoding: .utf8)!)
            case "still":    // a check: <video> <out.png> <t>…: frames side by side; prints the face in each, in pixels from the top left
                let asset = AVURLAsset(url: URL(fileURLWithPath: a[2])), g = AVAssetImageGenerator(asset: asset)
                g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero; g.appliesPreferredTrackTransform = true
                var row = CIImage.empty(), x: CGFloat = 0
                for v in a[4...] {
                    let img = try await g.image(at: CMTime(seconds: Double(v)! + 0.001, preferredTimescale: 600)).image
                    let ask = VNDetectFaceRectanglesRequest()
                    try? VNImageRequestHandler(cgImage: img).perform([ask])
                    let b = ask.results?.max(by: { $0.boundingBox.height < $1.boundingBox.height })?.boundingBox, w = Double(img.width), h = Double(img.height)
                    print(v, img.width, img.height, b.map { [$0.minX * w, (1 - $0.maxY) * h, $0.maxX * w, (1 - $0.minY) * h].map { Int($0) } } ?? [])
                    let k = 640 / CGFloat(img.height), one = CIImage(cgImage: img).transformed(by: CGAffineTransform(scaleX: k, y: k))
                    row = one.transformed(by: CGAffineTransform(translationX: x, y: 0)).composited(over: row); x += one.extent.width + 8
                }
                try CIContext().writePNGRepresentation(of: row, to: URL(fileURLWithPath: a[3]), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
            default: throw Fail("usage")
            }
        } catch {
            FileHandle.standardError.write((error.localizedDescription + "\n").data(using: .utf8)!)
            exit(1)
        }
    }
}
