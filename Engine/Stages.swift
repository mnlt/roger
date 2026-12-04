import Foundation

/// How long each stage of a render takes, added up: what Apple asks to look at before making anything faster.
/// Only when ROGER_TIMING is set; it's written to stderr at the end ("stage seconds share"). Stages may run at once
/// (a video in pieces makes its sound while its pictures are drawn): the sums are kept under a lock
final class Stages: @unchecked Sendable {
    static let on = ProcessInfo.processInfo.environment["ROGER_TIMING"] != nil
    private var spent: [String: Double] = [:], order: [String] = [], from = DispatchTime.now().uptimeNanoseconds
    private let lock = NSLock()
    @discardableResult func time<T>(_ name: String, _ work: () throws -> T) rethrows -> T {
        guard Stages.on else { return try work() }
        let a = DispatchTime.now().uptimeNanoseconds; defer { add(name, a) }
        return try work()
    }
    func time<T>(_ name: String, _ work: () async throws -> T) async rethrows -> T {
        guard Stages.on else { return try await work() }
        let a = DispatchTime.now().uptimeNanoseconds; defer { add(name, a) }
        return try await work()
    }
    private func add(_ name: String, _ a: UInt64) {
        lock.lock(); defer { lock.unlock() }
        if spent[name] == nil { order.append(name) }
        spent[name, default: 0] += Double(DispatchTime.now().uptimeNanoseconds - a) / 1e9
    }
    func report(_ what: String) {
        guard Stages.on else { return }
        lock.lock(); defer { lock.unlock() }
        let all = Double(DispatchTime.now().uptimeNanoseconds - from) / 1e9
        var s = "\(what): \(String(format: "%.2f", all)) s\n"
        for n in order { s += String(format: "  %-10@ %6.2f s  %3.0f%%\n", n as NSString, spent[n]!, 100 * spent[n]! / all) }
        FileHandle.standardError.write(s.data(using: .utf8)!)
    }
}
