import Foundation

/// A JSON value whose objects keep the order of their keys.
enum J: Equatable {
    case null, bool(Bool), num(Double), str(String), arr([J]), obj(Obj)

    init(_ v: Any?) {
        switch v {
        case let j as J: self = j
        case let s as String: self = .str(s)
        case let n as NSNumber: self = CFGetTypeID(n) == CFBooleanGetTypeID() ? .bool(n.boolValue) : .num(n.doubleValue)
        case let a as [Any]: self = .arr(a.map { J($0) })
        case let d as [String: Any]: var o = Obj(); for k in d.keys.sorted() { o[k] = J(d[k]) }; self = .obj(o)
        default: self = .null
        }
    }
    /// What a text says; the model's answers and the files of a take both come through here.
    static func parse(_ text: String) throws -> J {
        guard let v = try? JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed]) else { throw Fail("unreadable answer") }
        return J(v)
    }

    var s: String? { if case .str(let s) = self { return s }; return nil }
    var a: [J] { if case .arr(let a) = self { return a }; return [] }
    var o: Obj? { if case .obj(let o) = self { return o }; return nil }
    var isNull: Bool { self == .null }
    var isObject: Bool { o != nil }
    var flag: Bool { self == .bool(true) }
    /// As text, the way a label would show it
    var text: String {
        switch self {
        case .null: return ""
        case .bool(let b): return b ? "true" : "false"
        case .num(let n): return n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n)
        case .str(let s): return s
        default: return ""
        }
    }
    /// A number, or a text that is one
    var n: Double? {
        switch self {
        case .num(let n): return n
        case .str(let s): return Double(s.trimmingCharacters(in: .whitespaces))
        case .bool(let b): return b ? 1 : 0
        default: return nil
        }
    }
    var int: Int? { guard let n, n == n.rounded(), abs(n) < 1e9 else { return nil }; return Int(n) }
    subscript(k: String) -> J? {
        get { o?[k] }
        set { var x = o ?? Obj(); x[k] = newValue; self = .obj(x) }
    }
    var any: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let b): return b
        case .num(let n): return n == n.rounded() && abs(n) < 1e15 ? NSNumber(value: Int(n)) : NSNumber(value: n)
        case .str(let s): return s
        case .arr(let a): return a.map(\.any)
        case .obj(let o): return Dictionary(uniqueKeysWithValues: o.map { ($0.0, $0.1.any) })
        }
    }
    /// Written out, in the order of its keys
    var json: String {
        switch self {
        case .obj(let o): return "{" + o.map { J.quoted($0.0) + ":" + $0.1.json }.joined(separator: ",") + "}"
        case .arr(let a): return "[" + a.map(\.json).joined(separator: ",") + "]"
        case .str(let s): return J.quoted(s)
        case .null: return "null"
        default: return text
        }
    }
    static func quoted(_ s: String) -> String {
        let d = (try? JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed, .withoutEscapingSlashes])) ?? Data("\"\"".utf8)
        return String(decoding: d, as: UTF8.self)
    }
}

struct Obj: Equatable, Sequence {
    private(set) var keys: [String] = []
    private var d: [String: J] = [:]
    init() {}
    init(_ pairs: [(String, J)]) { for (k, v) in pairs { self[k] = v } }
    static func == (a: Obj, b: Obj) -> Bool { a.d == b.d }
    subscript(k: String) -> J? {
        get { d[k] }
        set {
            if let newValue { if d.updateValue(newValue, forKey: k) == nil { keys.append(k) } }
            else if d.removeValue(forKey: k) != nil { keys.removeAll { $0 == k } }
        }
    }
    func makeIterator() -> IndexingIterator<[(String, J)]> { keys.map { ($0, d[$0]!) }.makeIterator() }
    var isEmpty: Bool { keys.isEmpty }
    var count: Int { keys.count }
    /// Its value, or nothing when it isn't a text
    func s(_ k: String) -> String { d[k]?.s ?? "" }
    func on(_ k: String) -> Bool { d[k]?.flag ?? false }
    func has(_ k: String) -> Bool { d[k] != nil }
    mutating func merge(_ o: Obj?) { if let o { for (k, v) in o { self[k] = v } } }
    func with(_ o: Obj?) -> Obj { var x = self; x.merge(o); return x }
    func without(_ ks: String...) -> Obj { var x = self; for k in ks { x[k] = nil }; return x }
}

struct Fail: LocalizedError { let m: String; init(_ m: String) { self.m = m }; var errorDescription: String? { m } }

// MARK: patterns

private var known: [String: NSRegularExpression] = [:]
private let patternLock = NSLock()
private func pattern(_ p: String, _ i: Bool) -> NSRegularExpression {
    patternLock.lock(); defer { patternLock.unlock() }
    let key = (i ? "i" : "c") + p
    if let r = known[key] { return r }
    let r = try! NSRegularExpression(pattern: p, options: i ? [.caseInsensitive] : [])
    known[key] = r
    return r
}
extension String {
    /// The groups of the first place it's found, whole match first
    func match(_ p: String, i: Bool = false) -> [String?]? {
        let ns = self as NSString
        guard let m = pattern(p, i).firstMatch(in: self, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? nil : ns.substring(with: m.range(at: $0)) }
    }
    func has(_ p: String, i: Bool = false) -> Bool { match(p, i: i) != nil }
    func sub(_ p: String, _ with: String, i: Bool = false) -> String {
        pattern(p, i).stringByReplacingMatches(in: self, range: NSRange(location: 0, length: (self as NSString).length), withTemplate: with)
    }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var words: [String] { split(whereSeparator: \.isWhitespace).map(String.init) }
    var capitalFirst: String { prefix(1).uppercased() + dropFirst() }
    func upTo(_ n: Int) -> String { String(prefix(n)) }
}
extension Comparable { func within(_ a: Self, _ b: Self) -> Self { min(b, max(a, self)) } }
func tenth(_ v: Double, _ digits: Int) -> Double { let k = pow(10, Double(digits)); return (v * k).rounded(.toNearestOrAwayFromZero) / k }
