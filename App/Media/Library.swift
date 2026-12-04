import AVFoundation

/// One of their videos, as it's listed
struct Entry: Identifiable, Equatable, Sendable {
    var id: String; var title: String; var auto: String; var date: Date; var length: Double; var net: String; var polished: Bool; var bytes: Int; var stamp: Date
    var dir: URL { Take.dir(id) }
    /// The name they gave it; nil: its first words
    private static func named(_ d: URL) -> String? { (try? String(contentsOf: d.appendingPathComponent("title.txt"), encoding: .utf8)).flatMap { $0.trimmed.isEmpty ? nil : $0.trimmed } }
    func name(_ t: String) throws {
        let f = dir.appendingPathComponent("title.txt")
        if t.isEmpty || t == auto { if FM.fileExists(atPath: f.path) { try FM.removeItem(at: f) } } else { try write(t, f) }
    }
    /// The newest first. keep: the one being recorded or polished, whatever there is of it
    static func all(_ keep: [String]) -> [Entry] {
        let dirs = (try? FM.contentsOfDirectory(at: Home.takes, includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { d -> Entry? in
            let id = d.lastPathComponent
            guard id.hasPrefix("t"), let ms = Double(id.dropFirst()) else { return nil }
            let whole = there(d.appendingPathComponent("original.mp4"))
            guard whole || there(d.appendingPathComponent("part000.mp4")) else { return nil }
            let edit = try? Engine.edit(d.appendingPathComponent("edit.json")), done = there(d.appendingPathComponent("polished.mp4")) && edit != nil
            let words = (edit?.words ?? []).prefix(12).map(\.text).joined(separator: " ")
            let look = (try? Data(contentsOf: d.appendingPathComponent("look.json"))).flatMap { try? JSONDecoder().decode(Look.self, from: $0) }
            let files = FM.enumerator(at: d, includingPropertiesForKeys: [.fileSizeKey])?.compactMap { try? ($0 as? URL)?.resourceValues(forKeys: [.fileSizeKey]).fileSize } ?? []
            let film = d.appendingPathComponent(done ? "polished.mp4" : "original.mp4"), stamp = (try? film.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let auto = words.isEmpty ? (done ? "No words" : "Not edited yet") : words
            return Entry(id: id, title: named(d) ?? auto, auto: auto, date: Date(timeIntervalSince1970: ms / 1000), length: done ? edit!.out : 0, net: FORMATS[look?.net ?? ""]?.name ?? "", polished: done, bytes: files.reduce(0, +), stamp: stamp)
        }.sorted { $0.date > $1.date }
    }
    /// A frame of it, kept beside it
    func poster() async -> CGImage? {
        let jpg = dir.appendingPathComponent("poster.jpg")
        if let d = (try? jpg.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate, d >= stamp, let s = CGImageSourceCreateWithURL(jpg as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) { return i }
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: dir.appendingPathComponent(polished ? "polished.mp4" : "original.mp4")))
        g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 240, height: 240)
        guard let i = try? await g.image(at: CMTime(seconds: min(1, length / 2), preferredTimescale: 600)).image else { return nil }
        if let o = CGImageDestinationCreateWithURL(jpg as CFURL, "public.jpeg" as CFString, 1, nil) { CGImageDestinationAddImage(o, i, nil); CGImageDestinationFinalize(o) }
        return i
    }
}
