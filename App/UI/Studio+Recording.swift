import AppKit
import AVFoundation
import NaturalLanguage
import SwiftUI


// The camera, the microphone and recording: parts between pauses, and the take they make
extension Studio {
    // MARK: camera and microphone

    func devicesChanged() { videoNames = unique(Camera.devices(.video).map(\.localizedName)); audioNames = unique(Camera.devices(.audio).map(\.localizedName)) }
    func unique(_ a: [String]) -> [String] { var o: [String] = []; for x in a where !o.contains(x) { o.append(x) }; return o }
    func use(_ kind: AVMediaType, _ name: String) {
        if kind == .audio { kept.audio = name } else { kept.video = name }
        tell(kind == .audio ? "mic" : "camera", name.isEmpty ? (kind == .audio ? "The Mac’s microphone" : "The Mac’s camera") : name, ms: 3000)
        if kind == .video, state == .camera { closeCamera(); cameraError = false; message = nil; openCamera() }
    }
    func openCamera() {
        guard !restoring, !cameraReady, state == .camera || state == .working else { return }
        Task {
            do {
                try await camera.open(kept.video)
                guard state == .camera || state == .working else { camera.close(); return }
                cameraReady = true; cameraError = false; message = nil
                if !kept.video.isEmpty, !videoNames.contains(where: { plain($0) == plain(kept.video) }) { tell("video.slash", "That camera isn’t here · Using the Mac’s", ms: 6000) }
            } catch {
                if state == .working { return }   // it's not needed now: it's said when it is
                cameraError = true
                let trouble = error as? Camera.Trouble
                Measure.problem("camera", trouble == .permission ? "permission" : trouble == .missing ? "no_camera" : "other", recovered: false)
                if error as? Camera.Trouble == .permission { say("A permission is missing", "Recording needs the camera. Turn it on for Roger in System Settings › Privacy & Security › Camera.", "Open Settings", { self.settings("Privacy_Camera") }, "Try again", { self.openCamera() }) }
                else if error as? Camera.Trouble == .missing { say("No camera found", "Connect one and try again.", "Try again", { self.openCamera() }) }
                else { say("The camera isn’t responding", "Another app may be using it. Close it and try again.", "Try again", { self.openCamera() }) }
            }
        }
    }
    func settings(_ pane: String) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!); cameraError = false; message = nil }
    func closeCamera() { camera.close(); cameraReady = false }
    func back() { cameraError = false; message = nil; openCamera() }

    // MARK: recording

    func record() {
        guard state == .camera, cameraReady, holding == nil, !cameraError, message == nil else { return }
        guard adding || freeAllows() else { return }
        busy?.task?.cancel(); busy = nil
        let stamp = Int(Date().timeIntervalSince1970 * 1000), id = "t\(stamp)", s = adding ? Session(take!.id, take!.file("more\(stamp)"), take) : Session(id, Take.dir(id), nil)
        do { try FM.createDirectory(at: s.dir, withIntermediateDirectories: true) } catch { say("The disk is full", "Free up some space and record again.", "Back", back); return }
        session = s; state = .recording; untell(); menuOpen = false; trayOpen = false
        Measure.track("take_started", ["take_id": Measure.id(s.id), "from": adding ? "more" : "camera", "camera": Camera.kind(.video, kept.video), "mic": Camera.kind(.audio, kept.audio)])
        if !adding { Done.add(s.dir) { $0.source = "camera" } }
        part(s)
    }
    func part(_ s: Session) {
        s.opening = true; s.paused = false; tick += 1
        Task {
            await s.closing?.value
            do {
                try await camera.start(s.dir.appendingPathComponent(String(format: "part%03d.mp4", s.parts)), mic: kept.audio)
                s.parts += 1; s.begun = Date(); s.opening = false; tick += 1
                if s.ending || session !== s { _ = try? await camera.stop(after: 0); if s.ending { finish(s) } }
            } catch {
                s.opening = false
                if s.ending { abandon(s); return }
                if s.parts > 0 { s.paused = true; tick += 1; return }
                session = nil; state = .camera; cameraError = true
                try? FM.removeItem(at: s.dir)
                Measure.problem("mic", error as? Camera.Trouble == .permission ? "permission" : "no_mic", recovered: false)
                if error as? Camera.Trouble == .permission { say("A permission is missing", "Recording your voice needs the microphone. Turn it on for Roger in System Settings › Privacy & Security › Microphone.", "Open Settings", { self.settings("Privacy_Microphone") }, "Back", back) }
                else { say("The microphone isn’t responding", "Check that it’s connected and no other app is using it.", "Back", back) }
            }
        }
    }
    func abandon(_ s: Session) { session = nil; state = .camera; if s.parts == 0 { try? FM.removeItem(at: s.dir) } }
    func endPart(_ s: Session, _ more: Double) async {
        guard s.begun != nil else { return }
        s.done = s.elapsed; s.begun = nil
        do { _ = try await camera.stop(after: more) } catch { s.failed = error }
    }
    func pause() {
        guard state == .recording, let s = session, !s.opening, !s.ending else { return }
        if s.paused { part(s); return }
        s.paused = true
        s.closing = Task { await endPart(s, 0.15) }
        tick += 1
    }
    func stop() {
        guard state == .recording, let s = session, !s.ending else { return }
        s.ending = true
        if s.parts == 0 { if !s.opening { abandon(s) }; return }   // the microphone wasn't open yet: there's nothing
        if s.opening { return }
        finish(s)
    }
    func finish(_ s: Session) {
        guard session === s else { return }
        state = .working; working = "Saving…"
        rogerThat = Date().addingTimeInterval(1.2); Task { try? await Task.sleep(for: .milliseconds(1250)); tick += 1 }
        Task {
            if let f = s.from { s.told.append(Span(s: f, e: s.elapsed + 0.15)); s.from = nil }
            if let d = try? JSONEncoder().encode(s.told) { try? d.write(to: s.dir.appendingPathComponent("told.json")) }
            await s.closing?.value
            await endPart(s, 0.4)
            session = nil   // the camera goes on, behind the veil, while it's polished
            Measure.track("take_stopped", ["take_id": Measure.id(s.id), "length": lengthOf(s.done), "ok": s.failed == nil, "seconds": max(0, min(86400, Int(s.done.rounded()))), "pauses": max(0, s.parts - 1)])
            if let e = s.failed { Measure.problem("save", e, recovered: false) }
            let any = ((try? FM.contentsOfDirectory(atPath: s.dir.path)) ?? []).contains { $0.hasPrefix("part") }
            if let t = s.onto {
                adding = false
                if any, s.failed == nil { grow(t, s.dir, s.done); return }
                take = t; present()
                tell("questionmark.circle", s.failed.map(isFull) == true ? "The disk is full · No changes" : "Nothing was recorded · No changes", ms: 8000); return
            }
            if let e = s.failed, !any || isFull(e) { trouble(e, s.id, s.done) } else { if let n = kept.recorded { kept.recorded = n + 1 }; polish(s.id, s.done) }
        }
    }
}
