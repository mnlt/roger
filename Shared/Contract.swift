import Foundation

// What the app and the engine hand each other, in files: one definition, so neither can read the other wrong.

struct Word: Codable, Equatable {
    var text: String; var s: Double; var e: Double; var c: Double
    var p: Bool? = nil; var f: Bool? = nil; var z: Bool? = nil
    var x: String? = nil; var j: Bool? = nil; var n: Int? = nil; var k: Int? = nil
    var no: Int { n ?? -1 }
    var zoom: Bool { z ?? false }
}
struct Span: Codable, Equatable { var s: Double; var e: Double }
struct Edit: Codable {
    var language: String; var duration: Double; var out: Double
    var fillers: Int; var silences: Int; var repeats: Int
    var segments: [Span]; var words: [Word]; var heard: [Word]; var speech: Bool
    var slips: Int? = nil; var ai: Bool? = nil
    var joins: [Int]? = nil; var asides: Int? = nil; var frames: [Int]? = nil
    /// Where the face is, by the shape of the video: [t, x, y, w, h]
    var `where`: [String: [[Double]]]? = nil
    var failed: Bool? = nil
}
struct Cut: Codable { var a: Int; var b: Int; var k: String }
/// Said once, seen twice: words a to b again before word at (-1: at the start, -2: at the end)
struct Copy: Codable, Equatable { var a: Int; var b: Int; var at: Int }
/// order: the words that stay, as they go in the video (nil: as said); zooms and moves: by word
struct Choices: Codable { var cuts: [Cut]; var fixes: [String: String]; var order: [Int]? = nil; var zooms: [Int]? = nil; var moves: [String: String]? = nil
    /// Brought back: words the hum rule leaves alone, and the silences before these words (hush: every silence stays)
    var keep: [Int]? = nil; var gaps: [Int]? = nil; var hush: Bool? = nil
    /// still: the key word without its zoom; power: how much closer a zoom goes
    var still: [Int]? = nil; var power: [String: Int]? = nil
    /// The edit changes a little: what it doesn't touch keeps its framing
    var same: Bool? = nil
    /// Said once, seen twice: words a to b again before word at (-1: at the start, -2: at the end)
    var copies: [Copy]? = nil
    func kept(_ i: Int) -> Bool { keep?.contains(i) ?? false }
}
/// The room something takes of a picture that fills it, from each side (cap: down to where the face may go); asked for: the picture fills all the rest; fill: its colour (nil: the picture, out of focus)
struct Room: Codable, Equatable { var t = 0.0; var s = 0.0; var e = 0.0; var stays = false; var left: Double; var right: Double; var top: Double; var cap: Double?; var bottom: Double?; var free: Bool?; var fill: String? }
/// An image at a moment, as the engine takes it
struct PicKey: Codable, Equatable {
    var id: String; var at: [Double]; var crop: [Double]?; var r: Double; var z: Double; var o: Double; var sh: Double; var ring: String; var `in`: String; var out: String; var w: Double
    var cut: Bool?; var fill: String?; var face: [Double]?
}
/// A drawing, and how it moves: in from t for d seconds, back from e for od; from how far, how big and how clear
struct Motion: Codable, Equatable { var t = 0.0; var d: Double; var e: Double? = nil; var od: Double? = nil; var dx = 0.0; var dy = 0.0; var k = 1.0; var a = 1.0 }
struct Stay: Codable { var t: Double; var z: Double; var from: Double; var x: Bool? = nil }
struct Nearer: Codable { var a: Double; var b: Double; var power: Int; var `in`: Double? = nil; var out: Double? = nil; var z: Double? = nil; var on: Bool? = nil; var style: String? = nil }
struct Grade: Codable, Equatable { var t: Double; var look: String; var k: Double }
struct Fade: Codable, Equatable { var t: Double; var d: Double; var look: String; var side: String }
/// How every piece is from a moment on (rects: x, y, w, h from the top left). cam: box 1 in a frame of their own, 0 all the screen; head and foot: from where to where they're seen; w: how fast it moves; near: how close it may get in its box
struct Key: Codable { var t: Double; var box: Double; var cam: [Double]; var r: Double; var a: Double; var head: Double; var foot: Double; var back: String; var pics: [PicKey]; var sh: Double; var ring: String; var o: Double; var w: Double; var near: Double }
struct SpriteSpec: Codable { var png: String; var box: [Double]; var z: Double; var o: Double; var anim: [Motion] }
struct FrameSpec: Codable { var w = 1080; var h = 1350; var capTop = 1004.0; var rooms = [Room](); var closes = [Nearer](); var stays = [Stay](); var under = [SpriteSpec](); var grades: [Grade]? = nil; var fades: [Fade]? = nil; var stage = [Key]() }

// The making of a video (App/Core/Making.swift decides it, Engine/Making.swift draws it)
/// What the engine needs to draw it: the final with its captions, the take, and each piece
struct MakingSpec: Codable, Equatable {
    var final = "", raw = "", out = "", progress = ""
    var pieces: [MakingPiece] = []
}
/// play: the final from f0 to f1 (after: just after an order, the change pointed at); hold: stopped at f0, the order heard
struct MakingPiece: Codable, Equatable {
    var kind: String; var f0: Double; var f1: Double = 0
    /// The take's frame the little window rests on (the end of the last order)
    var idle: Double = 0.1
    /// The order: its stretches of the take, and when each of its words sounds once they're put together
    var spans: [[Double]]? = nil; var words: [MakingWord]? = nil
    /// Where the change landed, to point at it (x0, y0, x1, y1 from the top left); after: this one plays just after an order
    var ring: [Double]? = nil; var after: Bool? = nil
    /// Asked while editing: its sound is a file of its own (not the take's), and the window says so
    var voice: String? = nil
    /// Asked while editing: their face then (pictures only), and how far into the voice it begins
    var film: String? = nil; var filmAt: Double? = nil
    /// Which video it shows: nil, the finished one; else the video as it was at that point (before a change asked while editing)
    var video: String? = nil
}
struct MakingWord: Codable, Equatable { var text: String; var t: Double }

