import CoreGraphics
let id = Int(CommandLine.arguments[1])!
let l = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(id)) as! [[String: Any]]
if let b = l.first?[kCGWindowBounds as String] as? [String: Double] { print("\(Int(b["X"]!)),\(Int(b["Y"]!)),\(Int(b["Width"]!)),\(Int(b["Height"]!))") }
