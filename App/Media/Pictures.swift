import AppKit

// Their images, the ones found on the web, and the part of them that's asked for.

struct Made: Codable { var w: Double; var h: Double; var text: String; var alpha: Bool }
private struct Seen: Codable { struct T: Codable { var t: String; var b: [Double] }; var focus: [Double]; var clean: [Double]; var faces: [[Double]]; var texts: [T] }

enum Pictures {
    static let kinds = ["png", "jpg", "jpeg", "heic", "heif", "webp", "tif", "tiff", "gif", "bmp", "avif"]
    static func read(_ from: URL, _ png: URL, _ jpg: URL) async throws -> Made { try JSONDecoder().decode(Made.self, from: Data(try await Engine.run(["image", from.path, png.path, jpg.path]).utf8)) }
    static func nameOf(_ file: String) -> String {
        let t = (file as NSString).deletingPathExtension.sub("[-_]+", " ").trimmed
        return t.isEmpty || plain(t).has("^(img|image|pasted|screenshot|screen shot|dsc|photo|untitled|whatsapp)\\b|^[\\d\\s.]+$|^[0-9a-f]{8,}") ? "" : t.capitalFirst.upTo(40)
    }
    /// Claude looks at it once: what it's called, and what's in it
    static func look(_ x: Picture) async throws -> (name: String, about: String) {
        guard let s = AI.Shot(Home.small(x.id)) else { throw Fail("the image is missing") }
        let a = try await AI.json("File: \(J.quoted(x.file)). Text that can be read in it: \(J.quoted(x.text))" + AI.shape(#"{"name":"string","about":"string"}"#), stage: "image_look", system: prompt("looker"), images: [s], seconds: 45)
        return ((a["name"]?.text ?? "").trimmed.upTo(40), (a["about"]?.text ?? "").upTo(200))
    }
    private static func see(_ id: String) async throws -> Seen { try JSONDecoder().decode(Seen.self, from: Data(try await Engine.run(["see", Home.picture(id).path]).utf8)) }
    /// Where it may be cropped with nothing said
    static func know(_ x: Picture) async throws -> Picture { let s = try await see(x.id); var y = x; y.focus = s.focus; y.clean = s.clean; return y }

    // MARK: the part they name

    private static func load(_ id: String) throws -> CGImage {
        guard let i = NSImage(contentsOf: Home.small(id))?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { throw Fail("one of the images is missing") }
        return i
    }
    /// The image with a ruler over it, and a frame around a part
    private static func ruled(_ img: CGImage, _ box: R? = nil) -> AI.Shot? {
        let k = min(1.6, 1200 / Double(max(img.width, img.height))), w = (Double(img.width) * k).rounded(), h = (Double(img.height) * k).rounded(), m = 34.0, f = Face(weight: 600)
        return canvas(w + 2 * m, h + 2 * m) { c in
            c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: w + 2 * m, height: h + 2 * m)); c.drawUp(img, CGRect(x: m, y: m, width: w, height: h))
            for v in stride(from: 0.0, through: 100, by: 5) {
                let x = m + w * v / 100, y = m + h * v / 100, big = Int(v) % 10 == 0
                c.setStrokeColor(CGColor(srgbRed: 1, green: 0, blue: 200 / 255, alpha: big ? 0.55 : 0.2)); c.setLineWidth(1)
                c.strokeLineSegments(between: [CGPoint(x: x, y: m), CGPoint(x: x, y: m + h), CGPoint(x: m, y: y), CGPoint(x: m + w, y: y)])
                if !big { continue }
                let t = String(Int(v)), tw = widthOf(t, f, 15) / 2
                for p in [CGPoint(x: x, y: m / 2), CGPoint(x: x, y: h + m * 1.5), CGPoint(x: m / 2, y: y), CGPoint(x: w + m * 1.5, y: y)] { c.put(t, f, 15, p.x - tw, p.y + 5, CGColor(gray: 0, alpha: 1)) }
            }
            if let box { c.setStrokeColor(CGColor(srgbRed: 0, green: 0.82, blue: 0.16, alpha: 1)); c.setLineWidth(5); c.stroke(CGRect(x: m + box[0] * w, y: m + box[1] * h, width: box[2] * w, height: box[3] * h)) }
        }.flatMap { AI.Shot($0) }
    }
    private static func part(_ img: CGImage, _ b: R) -> AI.Shot? {
        let W = Double(img.width), H = Double(img.height)
        guard let c = img.cropping(to: CGRect(x: W * b[0], y: H * b[1], width: W * b[2], height: H * b[3])) else { return nil }
        let k = min(4, 700 / Double(max(c.width, c.height))), w = max(8, Double(c.width) * k), h = max(8, Double(c.height) * k)
        return canvas(w, h) { $0.drawUp(c, CGRect(x: 0, y: 0, width: w, height: h)) }.flatMap { AI.Shot($0) }
    }
    private static func box(_ a: J) -> R? {
        let v = ["left", "top", "right", "bottom"].map { (a[$0]?.n ?? .nan).within(0, 100) / 100 }, b = [v[0], v[1], v[2] - v[0], v[3] - v[1]]
        return isBox(b) ? b : nil
    }
    static func find(_ id: String, _ what: String) async throws -> R? {
        let img = try load(id), s = try await see(id)
        func at(_ b: [Double]) -> String { String(format: "%.0f–%.0f by %.0f–%.0f", b[0] * 100, (b[0] + b[2]) * 100, b[1] * 100, (b[1] + b[3]) * 100) }
        let known = (s.faces.map { "- a face, \(at($0))" } + s.texts.map { "- it reads \(J.quoted($0.t)), \(at($0.b))" }).joined(separator: "\n")
        let shape = AI.shape(#"{"found":"boolean","left":"number","top":"number","right":"number","bottom":"number"}"#)
        let first = try await AI.json("They ask for: \(J.quoted(what)).\(known.isEmpty ? "" : "\nWhat the Mac has already measured (horizontal by vertical; something may be missing):\n\(known)")" + shape, stage: "crop", system: prompt("finder"), images: [ruled(img)].compactMap { $0 })
        guard first["found"] != .bool(false), let b = box(first) else { return nil }
        // Looked at once more, as it would be seen
        do {
            let again = try await AI.json("They ask for: \(J.quoted(what)).\nThe green box is a first attempt (\(String(format: "left %.1f, top %.1f, right %.1f, bottom %.1f", b[0] * 100, b[1] * 100, (b[0] + b[2]) * 100, (b[1] + b[3]) * 100))); the second image is what would be seen with it. Correct each edge that cuts what they ask for or leaves part of it out, and each one that has too much. If it’s right, give the same numbers." + shape, stage: "crop", system: prompt("finder"), images: [ruled(img, b), part(img, b)].compactMap { $0 })
            return again["found"] == .bool(false) ? nil : box(again) ?? b
        } catch is CancellationError { throw CancellationError() } catch { return b }
    }
}

// MARK: a picture on the web: a few open sources, and Claude says which one it is

enum Search {
    struct Found { var url: URL; var or: URL? = nil; var title: String; var from: String }
    struct Got { var found: Found; var made: Made; var png: URL; var jpg: URL; var about = "" }
    /// Only the open web: never this Mac nor its network
    private static func open(_ s: String) -> URL? {
        guard var c = URLComponents(string: s.hasPrefix("//") ? "https:" + s : s), let h = c.host, h.has("\\.[a-z]{2,}$", i: true), !h.has("\\.(local|lan|internal|home|arpa)$", i: true), c.port == nil, c.user == nil else { return nil }
        if c.scheme == "http" { c.scheme = "https" }
        return c.scheme == "https" ? c.url : nil
    }
    private static let net: URLSession = { let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 15; c.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (compatible; PictureFinder/1.0)"]; return URLSession(configuration: c, delegate: OnlyHTTPS(), delegateQueue: nil) }()
    private final class OnlyHTTPS: NSObject, URLSessionTaskDelegate {
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest q: URLRequest) async -> URLRequest? { q.url.flatMap { Search.open($0.absoluteString) } == nil || q.url?.scheme != "https" ? nil : q }
    }
    private static func get(_ u: URL, most: Int) async throws -> Data {
        let (d, r) = try await net.data(from: u)
        guard (r as? HTTPURLResponse)?.statusCode == 200, d.count <= most else { throw Fail("not found") }
        return d
    }
    private static func page(_ s: String) async throws -> String { guard let u = open(s) else { throw Fail("not a page") }; return String(decoding: try await get(u, most: 4_000_000), as: UTF8.self) }
    private static func json(_ s: String) async throws -> J { try J.parse(try await page(s)) }
    private static func q(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }
    private static func pages(_ j: J) -> [J] { (j["query"]?["pages"]?.o?.map(\.1) ?? []).sorted { ($0["index"]?.n ?? 0) < ($1["index"]?.n ?? 0) } }
    private static func unescape(_ s: String) -> String { [("&amp;", "&"), ("&#39;", "'"), ("&quot;", "\""), ("&lt;", "<"), ("&gt;", ">")].reduce(s) { $0.replacingOccurrences(of: $1.0, with: $1.1) } }

    private static func source(_ name: String, _ w: Wanted) async throws -> [Found] {
        let what = q(w.search)
        func found(_ url: J?, _ title: String, _ from: String) -> Found? { (url?.s).flatMap(open).map { Found(url: $0, title: title, from: from) } }
        switch name {
        case "memes":
            return try await page("https://imgflip.com/memesearch?q=\(what)").components(separatedBy: "mt-box").dropFirst().compactMap { b in
                guard let m = b.match("i\\.imgflip\\.com/(?:\\d/)?(\\w+)\\.\\w+")?[1], let u = open("https://i.imgflip.com/\(m).jpg") else { return nil }
                let t = b.match("mt-title[^>]*>\\s*<a[^>]*href=\"([^\"]+)\"[^>]*>([^<]*)<")
                return Found(url: u, or: open("https://i.imgflip.com/\(m).png"), title: unescape(t?[2] ?? "").trimmed, from: t?[1].map { "https://imgflip.com" + $0 } ?? "")
            }
        case "wikipedia":
            return pages(try await json("https://en.wikipedia.org/w/api.php?action=query&generator=search&gsrsearch=\(what)&gsrlimit=3&prop=pageimages&piprop=thumbnail&pithumbsize=1280&pilicense=any&format=json"))
                .compactMap { found($0["thumbnail"]?["source"], $0["title"]?.text ?? "", "https://en.wikipedia.org/?curid=\($0["pageid"]?.text ?? "")") }
        case "commons":
            return pages(try await json("https://commons.wikimedia.org/w/api.php?action=query&generator=search&gsrsearch=\(what)&gsrnamespace=6&gsrlimit=6&prop=imageinfo&iiprop=url%7Cmime&iiurlwidth=1280&format=json")).compactMap { p in
                guard let i = p["imageinfo"]?.a.first, i["mime"]?.s?.hasPrefix("image/") == true else { return nil }
                return found(i["thumburl"], (p["title"]?.text ?? "").sub("^File:", ""), i["descriptionurl"]?.text ?? "")
            }
        case "openverse":
            return (try await json("https://api.openverse.org/v1/images/?q=\(what)&page_size=6")["results"]?.a ?? []).compactMap { found($0["url"], $0["title"]?.text ?? "", $0["foreign_landing_url"]?.s ?? $0["url"]?.text ?? "") }
        default:   // Claude's own search of the whole web: slower, when the others don't have it
            let a = try await AI.json("Search the internet for this image: \(J.quoted(w.what)) (\(J.quoted(w.search))). Give up to 6 public web pages where that image is the main one, and if you know them from what you’ve read, direct addresses of the image (.jpg, .png, .webp). Without making any up." + AI.shape(#"{"images":["string"],"pages":["string"]}"#), stage: "image_find", system: prompt("web"), web: true, seconds: 120)
            func list(_ k: String) -> [URL] { Array((a[k]?.a ?? []).compactMap { open($0.text) }.prefix(5)) }
            var out: [Found] = []
            for u in list("pages") {
                guard let h = try? await page(u.absoluteString), let tag = h.match("<meta[^>]*(?:og:image|twitter:image)[^>]*>")?[0], let c = tag.match("content=[\"']([^\"']+)")?[1], let img = URL(string: unescape(c), relativeTo: u).flatMap({ open($0.absoluteString) }) else { continue }
                out.append(Found(url: img, title: unescape(h.match("<title[^>]*>([^<]*)")?[1] ?? "").trimmed.upTo(90), from: u.absoluteString))
            }
            return out + list("images").map { Found(url: $0, title: "", from: $0.absoluteString) }
        }
    }
    private static func fetch(_ f: Found, _ dir: URL, _ name: String) async -> Got? {
        let raw = dir.appendingPathComponent(name + ".raw"), png = dir.appendingPathComponent(name + ".png"), jpg = dir.appendingPathComponent(name + ".jpg")
        for u in [f.url, f.or].compactMap({ $0 }) {
            guard let d = try? await get(u, most: 15_000_000), (try? d.write(to: raw)) != nil else { continue }
            defer { try? FM.removeItem(at: raw) }
            if let m = try? await Pictures.read(raw, png, jpg), min(m.w, m.h) >= 120, max(m.w, m.h) >= 240 { return Got(found: f, made: m, png: png, jpg: jpg) }
        }
        return nil
    }
    private static func choose(_ list: [Got], _ w: Wanted) async throws -> Got? {
        let lines = list.enumerated().map { i, c in "\(i + 1). \(J.quoted(c.found.title)), \(Int(c.made.w))×\(Int(c.made.h))\(c.made.text.isEmpty ? "" : ", pone \(J.quoted(c.made.text.upTo(120)))")" }.joined(separator: "\n")
        let a = try await AI.json("They ask for: \(J.quoted(w.what)). Name: \(J.quoted(w.search)). Kind: \(w.type).\nThe images, in order:\n\(lines)" + AI.shape(#"{"n":"number","about":"string"}"#), stage: "image_choose", system: prompt("chooser"), images: list.compactMap { AI.Shot($0.jpg) })
        guard let n = a["n"]?.int, list.indices.contains(n - 1) else { return nil }
        var g = list[n - 1]; g.about = (a["about"]?.text ?? "").upTo(200)
        return g
    }
    /// skip: the ones already seen for the same
    static func find(_ w: Wanted, skip: [String]) async throws -> Got? {
        for old in (try? FM.contentsOfDirectory(at: Home.found, includingPropertiesForKeys: [.creationDateKey])) ?? [] { if let d = try? old.resourceValues(forKeys: [.creationDateKey]).creationDate, d.timeIntervalSinceNow < -3600 { try? FM.removeItem(at: old) } }
        let dir = Home.found.appendingPathComponent(UUID().uuidString)
        try FM.createDirectory(at: dir, withIntermediateDirectories: true)
        return try await within(170) {
            let first = ["meme": ["memes", "wikipedia"], "logo": ["commons", "wikipedia"], "person": ["wikipedia", "commons"]][w.type] ?? ["wikipedia", "commons", "openverse"]
            for (r, names) in [first, ["web"]].enumerated() {
                let lists = await withTaskGroup(of: (Int, [Found]).self) { g in
                    for (i, n) in names.enumerated() { g.addTask { (i, (try? await source(n, w)) ?? []) } }
                    var all = Array(repeating: [Found](), count: names.count); for await (i, l) in g { all[i] = l }
                    return all
                }
                try Task.checkCancellation()
                // One from each in turn, so no source leaves the others out
                var all: [Found] = []
                for k in 0..<8 { for l in lists where l.indices.contains(k) { let c = l[k]; if !skip.contains(c.from), !all.contains(where: { $0.url == c.url }) { all.append(c) } } }
                for k in stride(from: 0, to: min(10, all.count), by: 5) {
                    let some = Array(all[k..<min(all.count, k + 5)])
                    let got = await withTaskGroup(of: (Int, Got?).self) { g in
                        for (i, c) in some.enumerated() { g.addTask { (i, await fetch(c, dir, "\(r)-\(k + i)")) } }
                        var l: [(Int, Got)] = []; for await (i, x) in g { if let x { l.append((i, x)) } }
                        return l.sorted { $0.0 < $1.0 }.map(\.1)
                    }
                    try Task.checkCancellation()
                    if !got.isEmpty, let pick = try await choose(got, w) { return pick }
                }
            }
            return nil
        }
    }
    /// An emoji of the Mac, as one more image
    static func emoji(_ t: String, _ id: String) async throws -> Got? {
        guard let e = t.first(where: { $0.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.properties.isEmojiModifierBase || $0.value == 0xFE0F || ($0.properties.isEmoji && $0.value > 0x238C) } }),
              let big = canvas(720, 720, { c in c.put(String(e), Face(), 600, 60, 570, CGColor(gray: 0, alpha: 1)) }) else { return nil }
        var px = [UInt8](repeating: 0, count: 720 * 720 * 4), l = 720, t = 720, r = 0, b = 0
        CGContext(data: &px, width: 720, height: 720, bitsPerComponent: 8, bytesPerRow: 2880, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(big, in: CGRect(x: 0, y: 0, width: 720, height: 720))
        for i in 0..<720 * 720 where px[i * 4 + 3] > 8 { l = min(l, i % 720); r = max(r, i % 720); t = min(t, i / 720); b = max(b, i / 720) }
        guard r > l, b > t, let cut = big.cropping(to: CGRect(x: l, y: t, width: r - l + 1, height: b - t + 1)), let d = pngData(cut) else { return nil }
        let dir = Home.found.appendingPathComponent(id), raw = dir.appendingPathComponent("raw.png")
        try FM.createDirectory(at: dir, withIntermediateDirectories: true); try d.write(to: raw)
        let png = dir.appendingPathComponent("e.png"), jpg = dir.appendingPathComponent("e.jpg")
        return Got(found: Found(url: raw, title: String(e), from: ""), made: try await Pictures.read(raw, png, jpg), png: png, jpg: jpg)
    }
}
