import AVFoundation
import CoreImage
import Foundation
import NaturalLanguage
import Speech
import Vision

// MARK: what's in a picture

struct SeenText: Codable { var t: String; var b: [Double] }
struct InPicture: Codable { var focus: [Double]; var clean: [Double]; var faces: [[Double]]; var texts: [SeenText] }
func see(_ file: URL) throws -> InPicture {
    let whole = try load(file), k = min(1, 1200 / max(whole.extent.width, whole.extent.height)), w = Int((whole.extent.width * k).rounded()), h = Int((whole.extent.height * k).rounded())
    let flat = whole.transformed(by: CGAffineTransform(scaleX: CGFloat(w) / whole.extent.width, y: CGFloat(h) / whole.extent.height), highQualityDownsample: true).composited(over: CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: CGRect(x: 0, y: 0, width: w, height: h)))
    guard let img = CIContext().createCGImage(flat, from: CGRect(x: 0, y: 0, width: w, height: h)) else { throw Fail("it isn't an image") }
    func box(_ b: CGRect) -> [Double] { [b.minX, 1 - b.maxY, b.width, b.height].map { (Double($0) * 10000).rounded() / 10000 } }
    let faces = VNDetectFaceRectanglesRequest(), read = VNRecognizeTextRequest(), eye = VNGenerateAttentionBasedSaliencyImageRequest()
    read.recognitionLanguages = ["es-ES", "en-US"]
    for ask in [faces, read, eye] as [VNRequest] { try? VNImageRequestHandler(cgImage: img).perform([ask]) }
    let found = (faces.results ?? []).map(\.boundingBox)
    var focus = found.reduce(CGRect.null) { $0.union($1) }
    if focus.isNull { focus = (eye.results?.first?.salientObjects ?? []).reduce(CGRect.null) { $0.union($1.boundingBox) } }
    if focus.isNull { focus = CGRect(x: 0, y: 0, width: 1, height: 1) }
    // Rows and columns of one colour, from each side in
    var px = [UInt8](repeating: 0, count: w * h * 4)
    CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    func plain(_ first: Int, _ next: Int, _ n: Int, _ ref: Int) -> Bool {
        var off = 0
        for i in 0..<n { let p = first + i * next; if abs(Int(px[p]) - Int(px[ref])) > 16 || abs(Int(px[p + 1]) - Int(px[ref + 1])) > 16 || abs(Int(px[p + 2]) - Int(px[ref + 2])) > 16 { off += 1 } }
        return off * 250 <= n
    }
    var top = 0, left = 0, low = h, right = w
    while top < h, plain(top * w * 4, 4, w, 0) { top += 1 }
    while low > top, plain((low - 1) * w * 4, 4, w, (h - 1) * w * 4) { low -= 1 }
    let rows = max(1, low - top)
    while left < w, plain((min(top, h - 1) * w + left) * 4, w * 4, rows, (min(top, h - 1) * w) * 4) { left += 1 }
    while right > left, plain((min(top, h - 1) * w + right - 1) * 4, w * 4, rows, (min(top, h - 1) * w + w - 1) * 4) { right -= 1 }
    let clean = right - left > w / 12 && low - top > h / 12 ? [Double(left) / Double(w), Double(top) / Double(h), Double(right - left) / Double(w), Double(low - top) / Double(h)] : Pic.all
    return InPicture(focus: box(focus), clean: clean, faces: found.map(box), texts: (read.results ?? []).prefix(40).compactMap { r in r.topCandidates(1).first.map { SeenText(t: String($0.string.prefix(60)), b: box(r.boundingBox)) } })
}
