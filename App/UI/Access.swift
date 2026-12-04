import SwiftUI

// Getting in, with nothing to sign: Roger edits with Claude, and there are two ways to have it. Roger's: this Mac has an
// account of its own, made by itself (API.swift), and it gets free credits to try it. Or their own key to Claude,
// without limits. While Roger is made, Claude Code too (Debug). The welcome says it; Usage shows which one is used.

@MainActor @Observable final class Access {
    static let shared = Access()
    enum Step { case start, key, license }
    var step = Step.start
    var key = ""
    var license = ""
    var busy = false
    var error: String?
    /// The month's free credits, for everyone (nil: not known yet)
    var monthLeft: Int?
    /// This Mac's account: free credits left, plan (nil: not known yet)
    var mine: J?
    /// What Claude answers with, as it is now (changes when they put a key or take it away)
    var brain = AI.brain

    /// The free try (credits): "active" (some left), "over" (spent or expired), "none" (no room this month); nil: not known yet
    var freeState: String? { brain == .roger && !paid ? mine?["free_state"]?.s : nil }
    var freeOn: Bool { freeState == "active" }
    var freeCredits: Int { mine?["free_credits"]?.int ?? 50 }
    var freeCreditsLeft: Int { mine?["free_credits_left"]?.int ?? 0 }
    var freeMinutes: Int { mine?["free_minutes"]?.int ?? 0 }
    /// When the free credits expire, as it's said: in 3 days, in 2 days, in 1 day
    var expireLine: String? {
        guard freeOn, let d = (mine?["free_expires_at"]?.s).flatMap({ try? Date($0, strategy: .iso8601) }) else { return nil }
        let n = max(1, Int((d.timeIntervalSinceNow / 86400).rounded(.up)))
        return n == 1 ? "Expire in 1 day" : "Expire in \(n) days"
    }
    /// The way on when there's no free try: Starter or their own key
    static let wayOn = "Get Starter or bring your own Claude key"
    var plan: String { mine?["plan"]?.s ?? "free" }
    var paid: Bool { brain == .roger && plan != "free" }
    /// Starter's credits a month, and how many are left (rounded down: never more than there is), and how much is used, of 1
    var credits: Int { mine?["credits"]?.int ?? 100 }
    var creditsLeft: Int? { paid ? mine?["credits_left"]?.int : nil }
    var creditsUsed: Double { min(1, max(0, mine?["credits_used"]?.n ?? 0)) }
    /// When they're back: the same day as they bought, next month
    var creditsBack: String { (mine?["credits_back"]?.s).flatMap { try? Date($0, strategy: .iso8601) }.map { $0.formatted(.dateTime.month(.wide).day()) } ?? backOn }
    /// The longest a video records with Roger's Claude: what its credits can edit (nil: no limit; Starter is limited by its credits)
    /// The longest a recording can be: what the credits left can edit (free or Starter); nil: no limit (their own key)
    var limit: Double? { brain != .roger ? nil : paid ? (mine?["plan_minutes"]?.n).map { $0 * 60 } : Double(freeMinutes) * 60 }
    /// The 1st of next month, as it's said
    var backOn: String { let c = Calendar.current, d = c.date(byAdding: .month, value: 1, to: c.date(from: c.dateComponents([.year, .month], from: Date()))!)!; return d.formatted(.dateTime.month(.wide).day()) }

    func load() async {
        brain = AI.brain
        defer { Measure.way = brain == .code ? "code" : brain == .key ? "key" : brain == .roger ? (paid ? "starter" : "free") : "none" }
        if brain == .roger, let s = try? await Account.status() { mine = s; monthLeft = s["free_left_this_month"]?.int }
        else if let (s, j) = try? await Account.call("functions/v1/account/month"), s == 200 { monthLeft = J(j)["free_left_this_month"]?.int }
        #if DEBUG
        // To see it as someone would: ROGER_FREE_STATE=none (no tries left when they came) or over (theirs used)
        if let f = ProcessInfo.processInfo.environment["ROGER_FREE_STATE"], brain == .roger, var m = mine { m["free_state"] = .str(f); m["free_credits_left"] = .num(0); mine = m; monthLeft = 0 }
        #endif
    }
    func saveKey(_ then: @escaping () -> Void) {
        let k = key.trimmed
        guard k.hasPrefix("sk-ant-") else { error = "A Claude key starts with sk-ant-"; return }
        guard !busy else { return }
        busy = true; error = nil
        Task {
            do {
                // Asked once, for free, whether it opens Claude (the list of models costs nothing)
                var r = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models")!); r.timeoutInterval = 20
                r.setValue(k, forHTTPHeaderField: "x-api-key"); r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
                let (_, res) = try await URLSession.shared.data(for: r)
                guard (res as? HTTPURLResponse)?.statusCode == 200 else { throw Fail("Claude didn’t take that key") }
                AI.key = k; key = ""; step = .start; await load(); Measure.track("access", ["did": "key_saved"]); then()
            } catch { self.error = error.localizedDescription; Measure.track("access", ["did": "key_failed"]) }
            busy = false
        }
    }
    func removeKey() { AI.key = nil; Task { await load() } }
    func buy(from: String = "app") { Measure.track("access", ["did": "buy_opened", "from": from]); Task { await Account.buy() } }
    /// The subscription, as it is: what's said under Starter in Usage
    var renewal: String {
        let end = (mine?["ends_at"]?.s).flatMap { try? Date($0, strategy: .iso8601) } ?? (mine?["ends_at"]?.s).flatMap { s in ISO8601DateFormatter().date(from: String(s.prefix(19)) + "Z") }
        switch mine?["subscription"]?.s {
        case "cancelled": return end.map { "Cancelled · Starter until \($0.formatted(.dateTime.month(.wide).day()))" } ?? "Cancelled · Starter until the end of what’s paid"
        case "past_due", "unpaid": return "The last payment didn’t go through"
        case "paused": return "Paused"
        default: return "Back to \(credits) on \(creditsBack) · Cancel anytime"
        }
    }
    /// Cancel, change the card, invoices: their page at Lemon Squeezy, opened for them
    func manage() {
        guard !busy else { return }
        busy = true; error = nil; Measure.track("access", ["did": "manage_opened"])
        Task { do { try await Account.manage() } catch { Studio.shared.tell("exclamationmark.circle", "Roger’s server didn’t answer", act: "Try again", ms: 6000) { self.manage() } }; busy = false }
    }
    /// Back from paying: what they have now, said
    func boughtBack() {
        if paid { Measure.track("access", ["did": "bought"]); Studio.shared.tell("checkmark", "You’re on Starter · \(creditsLeft ?? credits) credits this month", ms: 8000) }
    }
    func linkLicense(_ then: @escaping () -> Void) {
        let k = license.trimmed
        guard !k.isEmpty, !busy else { return }
        busy = true; error = nil
        Task {
            do { mine = try await Account.link(k); license = ""; step = .start; await load(); Measure.track("access", ["did": "license_ok"]); then(); boughtBack() }
            catch {
                Measure.track("access", ["did": "license_failed"])
                let t = error.localizedDescription
                self.error = t.contains("license_limit") ? "That key is already on 2 Macs" : t.contains("license_expired") ? "That subscription has ended" : t.contains("license_") ? "That key isn’t right" : "Roger’s server didn’t answer"
            }
            busy = false
        }
    }
}

/// The way in, for the welcome and for Usage: Roger's free credits, or their own key
struct AccessBlock: View {
    @State private var a = Access.shared
    @FocusState private var focus: Bool
    var start: (() -> Void)?
    var body: some View {
        if start != nil { welcome } else { steps }
    }
    // MARK: in the welcome: one thing to do, and two other ways in, alike, one open at a time
    private var welcome: some View {
        VStack(spacing: 0) {
            // One thing to do at a time: Record (or Starter, the free credits used), or the key they're putting in
            if a.step != .start { form(a.step) }
            else {
                if a.freeState != nil, !a.freeOn { Button { a.buy(from: "welcome") } label: { Text("Get Starter · \(a.credits) credits a month") }.buttonStyle(Big()) }
                else { Button { Measure.track("access", ["did": "free_start"]); start?() } label: {
                    HStack(spacing: 10) {
                        Label("Record", systemImage: "circle.fill")
                        // What's free, inside the action: as + Video · 3 left
                        if let free = freeBadge { Text(free).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 8).frame(height: 24).background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.08))) }
                    }
                }.buttonStyle(Big()).disabled(Studio.shared.starting) }
                Text(freeLine).font(.system(size: 13)).foregroundStyle(Color.quiet).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            }
            if let e = a.error { Text(e).font(.system(size: 13)).foregroundStyle(Color.notice).multilineTextAlignment(.center).padding(.top, 8).transition(.opacity) }
            HStack(spacing: 6) {
                if a.step != .start { Button { a.error = nil; a.step = .start } label: { Label("Back", systemImage: "chevron.left") }.buttonStyle(.plain); Text("·").accessibilityHidden(true) }
                if a.step != .license { link(.license, "I have a license key") }
                if a.step == .start { Text("·").accessibilityHidden(true) }
                if a.step != .key { link(.key, "Use my own Claude key") }
            }.font(.system(size: 13, weight: .medium)).foregroundStyle(Color.quiet).padding(.top, 16)
        }
        .animation(.soft, value: a.step).animation(.soft, value: a.error)
        .task { if a.monthLeft == nil { await a.load() } }
    }
    private var freeLine: String {
        if a.freeState != nil, !a.freeOn { return Access.wayOn }
        return "No account, no card" + (a.expireLine.map { " · " + $0 } ?? "")
    }
    /// In the button: the free credits, and about how many minutes of video they edit
    private var freeBadge: String? {
        guard a.freeOn else { return nil }
        return "\(a.freeCreditsLeft) free credits · about \(a.freeMinutes) min"
    }
    private func link(_ step: Access.Step, _ title: String) -> some View {
        Button { a.error = nil; a.step = a.step == step ? .start : step } label: { Text(title).underline(a.step == step) }.buttonStyle(.plain).foregroundStyle(a.step == step ? Color.onGlass : Color.quiet)
    }
    private func form(_ step: Access.Step) -> some View {
        let key = step == .key
        return VStack(spacing: 10) {
            Group {
                if key { SecureField("Your Claude key: sk-ant-…", text: $a.key).onSubmit { a.saveKey { start?() } } }
                else { TextField("Paste your license key", text: $a.license).onSubmit { a.linkLicense { start?() } } }
            }
            .textFieldStyle(.plain).font(.system(size: 15)).focused($focus).padding(.horizontal, 20).frame(height: 50)
            .background(Capsule().fill(Color.white.opacity(0.1))).onAppear { focus = true }
            Button { key ? a.saveKey { start?() } : a.linkLicense { start?() } } label: { Text(a.busy ? "Checking…" : key ? "Connect my key" : "Use this license") }
                .buttonStyle(Big()).disabled(a.busy || (key ? a.key : a.license).trimmed.isEmpty)
            HStack(spacing: 4) {
                if key { Text("No limits: Anthropic bills you ·"); Link(destination: URL(string: "https://platform.claude.com/settings/keys")!) { Text("Get a key").underline() } }
                else { Text("It’s in the email from your purchase ·"); Button { a.buy(from: "welcome") } label: { Text("Get Starter").underline() }.buttonStyle(.plain) }
            }.font(.system(size: 13)).foregroundStyle(Color.quiet)
        }.transition(.opacity)
    }
    // MARK: elsewhere (Usage): the step asked for, alone
    private var steps: some View {
        VStack(spacing: 0) {
            switch a.step {
            case .start: free
            case .key: keyStep
            case .license: licenseStep
            }
            if let e = a.error { Text(e).font(.system(size: 13)).foregroundStyle(Color.notice).padding(.top, 10).transition(.opacity) }
        }
        .animation(.soft, value: a.step).animation(.soft, value: a.error)
        .task { if a.monthLeft == nil { await a.load() } }
    }

    private var free: some View {
        VStack(spacing: 0) {
            Text(a.freeOn ? "\(a.freeCreditsLeft) free credits · about \(a.freeMinutes) min" : a.freeState == "over" ? "Your free credits are used" : "Try Roger").font(.system(size: 16, weight: .semibold))
            Text(a.freeOn ? "No account, no card" + (a.expireLine.map { " · " + $0 } ?? "") : a.freeState == nil ? " " : Access.wayOn)
                .font(.system(size: 13)).foregroundStyle(Color.quiet).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            if a.freeState != nil, !a.freeOn { Button { a.buy(from: "usage") } label: { Text("Get Starter · \(a.credits) credits a month").frame(minWidth: 200) }.buttonStyle(Pill()).padding(.top, 18) }
            else if let start { Button { start() } label: { Text("Start").frame(minWidth: 120) }.buttonStyle(Pill()).padding(.top, 18) }
            HStack(spacing: 18) {
                Button { a.error = nil; a.step = .key } label: { Text("Use my own Claude key").underline() }.buttonStyle(.plain)
                Button { a.error = nil; a.step = .license } label: { Text("I have a license key").underline() }.buttonStyle(.plain)
            }.font(.system(size: 13, weight: .medium)).foregroundStyle(Color.quiet).padding(.top, 14)
        }
    }
    private var licenseStep: some View {
        VStack(spacing: 0) {
            Text("Your license key").font(.system(size: 16, weight: .semibold))
            Text("It’s in Usage, on the Mac you bought Starter with.\nThis Mac joins your account").font(.system(size: 13)).lineSpacing(3).foregroundStyle(Color.quiet).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            TextField("XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX", text: $a.license).onSubmit { a.linkLicense { start?() } }
                .textFieldStyle(.plain).font(.system(size: 14).monospaced()).focused($focus).padding(.horizontal, 14).frame(width: 340, height: 44)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.1))).padding(.top, 16).onAppear { focus = true }
            HStack(spacing: 10) {
                Button("Back") { a.error = nil; a.step = .start }.buttonStyle(Pill(quiet: true))
                Button { a.linkLicense { start?() } } label: { Text(a.busy ? "Checking…" : "Use this key") }.buttonStyle(Pill()).disabled(a.busy || a.license.trimmed.isEmpty)
            }.padding(.top, 14)
        }
    }
    private var keyStep: some View {
        VStack(spacing: 0) {
            Text("Your own Claude key").font(.system(size: 16, weight: .semibold))
            Text("No limits: Anthropic charges you for what Roger uses.\nIt stays in your Mac’s Keychain").font(.system(size: 13)).lineSpacing(3).foregroundStyle(Color.quiet).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            SecureField("sk-ant-…", text: $a.key).onSubmit { a.saveKey { start?() } }
                .textFieldStyle(.plain).font(.system(size: 15)).focused($focus).padding(.horizontal, 14).frame(width: 290, height: 44)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.1))).padding(.top, 16).onAppear { focus = true }
            HStack(spacing: 10) {
                Button("Back") { a.error = nil; a.step = .start }.buttonStyle(Pill(quiet: true))
                Button { a.saveKey { start?() } } label: { Text(a.busy ? "Checking…" : "Use this key") }.buttonStyle(Pill()).disabled(a.busy || a.key.trimmed.isEmpty)
            }.padding(.top, 14)
            Link(destination: URL(string: "https://platform.claude.com/settings/keys")!) { Text("Get a key").underline() }.font(.system(size: 13, weight: .medium)).foregroundStyle(Color.quiet).padding(.top, 12)
        }
    }
}
