import Foundation

/// A process, its answer, and its end: when it takes too long, or when who asked for it was cancelled.
enum Run {
    private final class Job: @unchecked Sendable {
        let p = Process(), lock = NSLock(); var late = false, dead = false, running = false
        func stop(late l: Bool = false) {
            lock.lock(); defer { lock.unlock() }
            if l { late = true }
            dead = true
            if running, p.isRunning { kill(p.processIdentifier, SIGKILL) }
        }
        /// Started, unless it was stopped before
        func start() throws -> Bool { lock.lock(); defer { lock.unlock() }; if dead { return false }; try p.run(); running = true; return true }
        func ended() { lock.lock(); running = false; lock.unlock() }
    }
    @discardableResult
    static func go(_ path: String, _ args: [String], input: Data? = nil, seconds: Double, env: [String: String]? = nil, code: Bool = true, wrong wrongToo: Bool = false, heard: (@Sendable (String) -> Void)? = nil) async throws -> String {
        let job = Job()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<String, Error>) in
                DispatchQueue.global(qos: .userInitiated).async {
                    let p = job.p, out = Pipe(), err = Pipe(), inp = Pipe()
                    p.executableURL = URL(fileURLWithPath: path); p.arguments = args
                    p.currentDirectoryURL = FileManager.default.temporaryDirectory
                    if let env { p.environment = env }
                    p.standardOutput = out; p.standardError = err; p.standardInput = inp
                    do { guard try job.start() else { c.resume(throwing: CancellationError()); return } } catch { c.resume(throwing: error); return }
                    DispatchQueue.global().async { if let input { try? inp.fileHandleForWriting.write(contentsOf: input) }; try? inp.fileHandleForWriting.close() }
                    DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { job.stop(late: true) }
                    var said = Data(), wrong = Data()
                    let g = DispatchGroup()
                    DispatchQueue.global().async(group: g) { wrong = err.fileHandleForReading.readDataToEndOfFile() }
                    if let heard { while true { let d = out.fileHandleForReading.availableData; if d.isEmpty { break }; said += d; heard(String(decoding: d, as: UTF8.self)) } }
                    else { said = out.fileHandleForReading.readDataToEndOfFile() }
                    g.wait(); p.waitUntilExit(); job.ended()
                    if p.terminationReason == .uncaughtSignal { let e: Error = job.late ? Fail("it took too long") as Error : job.dead ? CancellationError() as Error : Fail("engine") as Error; c.resume(throwing: e); return }
                    if code, p.terminationStatus != 0 {
                        let last = String(decoding: wrong, as: UTF8.self).trimmed.components(separatedBy: "\n").last ?? ""
                        c.resume(throwing: Fail(last.isEmpty ? "engine" : last)); return
                    }
                    // Nothing said and something wrong: that is the answer
                    if wrongToo, p.terminationStatus != 0, said.isEmpty { let t = String(decoding: wrong, as: UTF8.self).trimmed; c.resume(throwing: Fail(t.isEmpty ? "The AI didn’t answer" : String(t.prefix(300)))); return }
                    c.resume(returning: String(decoding: said, as: UTF8.self))
                }
            }
        } onCancel: { job.stop() }
    }
}

/// The engine (Engine/studio.swift): a helper of its own, so the speech service or a video that hangs never takes the app with it.
enum Engine {
    static var path: String { Bundle.main.url(forAuxiliaryExecutable: "studio")?.path ?? Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/studio").path }
    /// What writes a video waits its turn: two encodes at once hung an iPhone 16 Pro whole (Apple reproduced it,
    /// FB23045975), and on a Mac they only slow each other. Exporting while the making of is made: one, then the other
    static let encodes: Set<String> = ["render", "parts", "making", "stitch", "join"]
    @discardableResult
    static func run(_ args: [String], input: Data? = nil, seconds: Double = 60, cues: String = "") async throws -> String {
        let go = { try await Run.go(path, args, input: input, seconds: seconds, env: ProcessInfo.processInfo.environment.merging(["ROGER_CUES": cues]) { $1 }) }
        guard let first = args.first, encodes.contains(first) else { return try await go() }
        try await Turn.shared.wait(); defer { Task { await Turn.shared.done() } }
        return try await go()
    }
    static func edit(_ url: URL) throws -> Edit { try JSONDecoder().decode(Edit.self, from: Data(contentsOf: url)) }
}

extension Engine {
    static func ears(_ progress: @escaping @Sendable (Double) -> Void) async throws {
        try await Run.go(path, ["ears"], seconds: 3600, heard: { t in if let l = t.split(separator: "\n").last, let p = Double(l) { progress(p) } })
    }
}
/// Answered once, whoever comes first
final class Once: @unchecked Sendable {
    private var c: CheckedContinuation<Void, Error>?; private let lock = NSLock()
    init(_ c: CheckedContinuation<Void, Error>) { self.c = c }
    func go(_ r: Result<Void, Error>) { lock.lock(); let x = c; c = nil; lock.unlock(); x?.resume(with: r) }
}

/// One at a time, in the order they came; whoever gives up waiting leaves the line
actor Turn {
    static let shared = Turn()
    private var busy = false, line: [(id: UUID, go: CheckedContinuation<Void, Error>)] = []
    func wait() async throws {
        if !busy { busy = true; return }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in line.append((id, c)) }
        } onCancel: { Task { await self.leave(id) } }
    }
    private func leave(_ id: UUID) { if let i = line.firstIndex(where: { $0.id == id }) { line.remove(at: i).go.resume(throwing: CancellationError()) } }
    func done() { if line.isEmpty { busy = false } else { line.removeFirst().go.resume() } }
}
