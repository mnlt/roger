import Foundation

// What the whole engine shares. The engine is Engine/ and Shared/, nothing else: the Mac app runs it as a helper
// (studio.swift is only its command line), and an iPhone app compiles these same folders into itself and calls
// render, renderParts, making… directly (an iPhone can't run a helper). Nothing here may need AppKit or a command line.

typealias Spec = FrameSpec
typealias Sprite = SpriteSpec
struct Fail: LocalizedError { let m: String; init(_ m: String) { self.m = m }; var errorDescription: String? { m } }
struct Shot: Codable { var s: Double; var e: Double; var png: String; var y: Double? = nil }

/// What a render keeps while it runs (decoded pictures, made backgrounds), let go when it ends: in a helper the
/// process ending did it; in an app that lives for hours it would only grow
func forgetPictures() { forgetDecoded(); Back.forget() }
