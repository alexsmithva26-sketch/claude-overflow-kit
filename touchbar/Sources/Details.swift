import Cocoa

/// What we know about one Claude Code session, read from its transcript (.jsonl).
/// Anything that isn't known for sure stays empty, and the details view hides it.
struct SessionDetails: Equatable {
    var model = ""            // e.g. "claude-opus-5-5", from the latest reply
    var effort = ""           // e.g. "medium", from the latest reply
    var contextTokens = 0     // tokens in the context window as of the latest reply
    var lastReply: Date?
    var project = ""
    var branch = ""

    var modelName: String { Self.prettyModel(model) }

    /// The model id without its "[1m]" marker or release date ("-20251001", or "@20251001" on Vertex).
    static func baseModel(_ id: String) -> String {
        id.replacingOccurrences(of: "[1m]", with: "")
            .replacingOccurrences(of: "[-@][0-9]{8}$", with: "", options: .regularExpression)
    }

    static func prettyModel(_ id: String) -> String {
        guard id.hasPrefix("claude-") else { return id }
        // The family may come before or after the version: claude-opus-5-5, claude-3-5-sonnet.
        let parts = baseModel(id).dropFirst(7).split(separator: "-").map(String.init)
        let isNumber = { (p: String) in p.allSatisfy { $0.isNumber || $0 == "." } }
        guard let family = parts.first(where: { !isNumber($0) }) else { return id }
        let version = parts.filter { isNumber($0) && $0.count <= 3 }.joined(separator: ".")
        return family.prefix(1).uppercased() + family.dropFirst() + (version.isEmpty ? "" : " " + version)
    }
}

/// Reads transcripts incrementally (only the bytes appended since the last read).
final class TranscriptReader {
    private struct Cache {
        var offset: UInt64 = 0
        var details = SessionDetails()
        var tail = Data()
    }
    private var cache: [String: Cache] = [:]
    private let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    /// nil until the session's first message, when its transcript is created.
    func details(transcript path: String) -> SessionDetails? {
        guard let fh = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? fh.close() }
        var c = cache[path] ?? Cache()
        let size = (try? fh.seekToEnd()) ?? 0
        if size < c.offset { c = Cache() }   // file was rewritten
        if size > c.offset {
            try? fh.seek(toOffset: c.offset)
            let new = fh.readDataToEndOfFile()
            c.offset += UInt64(new.count)
            var lines = (c.tail + new).split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
            c.tail = Data(lines.removeLast())   // keep any half-written last line for next time
            for line in lines where !line.isEmpty { apply(Data(line), to: &c) }
        }
        cache[path] = c
        return c.details
    }

    private func apply(_ line: Data, to c: inout Cache) {
        guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return }
        if (obj["isSidechain"] as? Bool) == true { return }   // subagent traffic: not the main context
        if obj["subtype"] as? String == "compact_boundary" { c.details.contextTokens = 0 }   // unknown until the next reply
        guard obj["type"] as? String == "assistant", let msg = obj["message"] as? [String: Any],
              let model = msg["model"] as? String, model != "<synthetic>" else { return }   // synthetic: error notices, not replies
        let u = msg["usage"] as? [String: Any] ?? [:]
        let n = { (k: String) in (u[k] as? Int) ?? 0 }
        c.details.model = model
        c.details.effort = obj["effort"] as? String ?? ""
        c.details.lastReply = (obj["timestamp"] as? String).flatMap(iso.date)
        let ctx = n("input_tokens") + n("cache_read_input_tokens") + n("cache_creation_input_tokens")
        if ctx > 0 { c.details.contextTokens = ctx }
    }
}

func compactTokens(_ n: Int) -> String {
    if n >= 1_000_000 { return String(format: n % 1_000_000 == 0 ? "%.0fM" : "%.1fM", Double(n) / 1_000_000) }
    if n >= 1000 { return "\(Int((Double(n) / 1000).rounded()))k" }
    return "\(n)"
}

/// Plan usage and context limit for one session, captured by the Touchbar Claude status line.
/// Only Claude Code in Terminal runs a status line, so other sessions have none of this.
struct Limits {
    static let freshFor: Double = 5 * 60   // plan usage is account-wide, so it goes out of date while you work elsewhere

    var fiveHour: Double?, fiveReset: Double?
    var week: Double?, weekReset: Double?
    var contextLimit: Int?

    static func read(sessionId: String, details d: SessionDetails, now: Date = Date(),
                     dir: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/claudebar/status")) -> Limits? {
        let url = dir.appendingPathComponent("\(sessionId).json")
        guard let reply = d.lastReply,
              let saved = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date,
              saved > reply.addingTimeInterval(-10),   // else left over from before the session moved elsewhere
              let data = try? Data(contentsOf: url),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var l = Limits()
        if let w = o["context_window"] as? [String: Any], !(w["current_usage"] is NSNull),
           let id = (o["model"] as? [String: Any])?["id"] as? String,
           SessionDetails.baseModel(id) == SessionDetails.baseModel(d.model) {
            l.contextLimit = (w["context_window_size"] as? Int).flatMap { $0 > 0 ? $0 : nil }
        }
        // Plan usage is account-wide, so take the newest numbers any session has reported.
        if let u = latestPlanUsage(now: now) {
            l.fiveHour = u.fiveHour; l.fiveReset = u.fiveReset
            l.week = u.week; l.weekReset = u.weekReset
        }
        return l
    }

    /// The newest 5-hour / weekly usage reported by any Claude Code session's status line.
    /// Always shown (no freshness cut-off); a window is dropped only once it has reset.
    static func latestPlanUsage(now: Date = Date(),
                                dir: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/claudebar/status")) -> Limits? {
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.pathExtension == "json" }
            .map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
            .sorted { $0.1 > $1.1 }
        for (url, _) in files {
            guard let data = try? Data(contentsOf: url),
                  let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rl = o["rate_limits"] as? [String: Any] else { continue }
            func window(_ key: String) -> (Double, Double)? {
                guard let w = rl[key] as? [String: Any], let used = (w["used_percentage"] as? NSNumber)?.doubleValue,
                      let reset = (w["resets_at"] as? NSNumber)?.doubleValue, reset > now.timeIntervalSince1970 else { return nil }
                return (used, reset)
            }
            var l = Limits()
            if let (used, reset) = window("five_hour") { l.fiveHour = used; l.fiveReset = reset }
            if let (used, reset) = window("seven_day") { l.week = used; l.weekReset = reset }
            if l.fiveHour != nil || l.week != nil { return l }
        }
        return nil
    }
}

/// Which claude-overflow account Claude Code is running on, and the one it moves to next when a
/// usage limit is hit (github.com/alexsmithva26-sketch/claude-overflow). Nil when claude-overflow
/// has no extra accounts, so the chip only appears for people who use it.
struct OverflowAccounts: Equatable {
    var active: String
    var next: String?

    private static var cache: (at: Double, value: OverflowAccounts?)?

    /// Re-read at most once a second; it's two tiny file reads.
    static func current() -> OverflowAccounts? {
        let now = Date().timeIntervalSince1970
        if let c = cache, now - c.at < 1 { return c.value }
        let v = read()
        cache = (now, v)
        return v
    }

    static func read() -> OverflowAccounts? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let env = ProcessInfo.processInfo.environment
        let data = env["XDG_DATA_HOME"].map { URL(fileURLWithPath: $0) } ?? home.appendingPathComponent(".local/share")
        let state = env["XDG_STATE_HOME"].map { URL(fileURLWithPath: $0) } ?? home.appendingPathComponent(".local/state")
        let accountsDir = data.appendingPathComponent("claude-overflow/accounts")
        let names = ((try? fm.contentsOfDirectory(at: accountsDir, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .map { $0.lastPathComponent }
            .sorted()
        guard !names.isEmpty else { return nil }
        // Same order claude-overflow switches in: main, then added accounts alphabetically.
        let chain = ["main"] + names
        let last = (try? String(contentsOf: state.appendingPathComponent("claude-overflow/last-mode"), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if last == "api" { return OverflowAccounts(active: "api", next: nil) }
        let active = chain.contains(last) ? last : "main"
        let i = chain.firstIndex(of: active)!
        return OverflowAccounts(active: active, next: i + 1 < chain.count ? chain[i + 1] : nil)
    }
}

enum DetailsRenderer {
    private static let labelFont = NSFont.systemFont(ofSize: 9, weight: .semibold)
    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)

    static func draw(_ c: CGContext, bounds: CGRect, details d: SessionDetails?, limits l: Limits?) {
        var x = bounds.minX + 54
        guard let d, d != SessionDetails() else {
            text("No details for this session yet", NSFont.systemFont(ofSize: 12), .init(white: 1, alpha: 0.6),
                 at: NSPoint(x: x, y: bounds.midY - 8))
            return
        }
        var first = true
        func chip(_ label: String, _ value: String, gauge pct: Double? = nil, gaugeWidth: CGFloat = 32,
                  joined: Bool = false, maxWidth: CGFloat = .greatestFiniteMagnitude) {
            let room = min(maxWidth, bounds.maxX - 4 - x - (first ? 0 : joined ? 14 : 17))
            guard room > (pct == nil ? 24 : gaugeWidth + 6 + width(value, valueFont)) else { return }
            if joined && !first {   // same group as the previous one: no divider
                x += 14
            } else if !first {
                c.setFillColor(CGColor(gray: 1, alpha: 0.15))
                c.fill(CGRect(x: x + 8, y: bounds.minY + 5, width: 1, height: bounds.height - 10))
                x += 17
            }
            first = false
            let vx = x + (pct == nil ? 0 : gaugeWidth + 6)
            text(label, labelFont, NSColor(white: 1, alpha: 0.45), at: NSPoint(x: x, y: bounds.minY + 1), maxWidth: room)
            if let pct { gauge(c, x: x, y: bounds.minY + 18, pct: pct, width: gaugeWidth) }
            text(value, valueFont, .white, at: NSPoint(x: vx, y: bounds.minY + 13), maxWidth: room - (vx - x))
            x += min(room, ceil(max(width(label, labelFont), vx - x + width(value, valueFont))))
        }

        if !d.model.isEmpty { chip(d.effort.isEmpty ? "MODEL" : "MODEL · \(d.effort.uppercased())", d.modelName, maxWidth: 110) }
        if d.contextTokens > 0 {
            if let limit = l?.contextLimit {
                chip("CONTEXT", "\(compactTokens(d.contextTokens))/\(compactTokens(limit))",
                     gauge: Double(d.contextTokens) / Double(limit))
            } else {
                chip("CONTEXT", compactTokens(d.contextTokens))
            }
        }
        // Plan limits: one group, each a progress bar with its label and reset time on top.
        func limit(_ name: String, _ used: Double, _ reset: Double, joined: Bool) {
            let label = "\(name) ↻\(resetIn(reset))", value = "\(Int(used.rounded()))%"
            let bar = max(44, ceil(width(label, labelFont) - width(value, valueFont)) - 6)
            chip(label, value, gauge: used / 100, gaugeWidth: bar, joined: joined)
        }
        if let used = l?.fiveHour, let reset = l?.fiveReset { limit("5 HOURS", used, reset, joined: false) }
        if let used = l?.week, let reset = l?.weekReset { limit("WEEK", used, reset, joined: l?.fiveHour != nil) }
        if !d.project.isEmpty { chip("PROJECT", d.project + (d.branch.isEmpty ? "" : " (\(d.branch))")) }
    }

    /// Width the always-on usage block needs on the main bar.
    static let usageWidth: CGFloat = 150

    /// Width of the claude-overflow account chip that sits left of the usage gauges.
    static let accountWidth: CGFloat = 122

    /// Everything right-aligned on the main bar: usage gauges, plus the account chip when shown.
    static func mainBarRightWidth(_ accounts: OverflowAccounts?) -> CGFloat {
        usageWidth + (accounts == nil ? 0 : accountWidth)
    }

    private static let pillFont = NSFont.systemFont(ofSize: 10, weight: .bold)
    private static let nextFont = NSFont.systemFont(ofSize: 10.5, weight: .semibold)

    /// Reads on its own:   SWITCHES AT LIMIT
    ///                     [MAIN] → PRO
    /// The filled badge is the account Claude runs on now; the arrow points at the one it moves
    /// to when the 5-hour or weekly limit runs out. From 85% the label says how close it is and
    /// the badge turns amber, red from 95%.
    static func drawAccount(_ c: CGContext, bounds: CGRect, accounts a: OverflowAccounts, limits l: Limits?) {
        var x = bounds.maxX - usageWidth - accountWidth + 4
        let maxX = x + accountWidth - 12
        c.setFillColor(CGColor(gray: 1, alpha: 0.15))
        c.fill(CGRect(x: x - 8, y: bounds.minY + 5, width: 1, height: bounds.height - 10))

        let used = max(l?.fiveHour ?? 0, l?.week ?? 0)
        let near = a.next != nil && used >= 85
        let warn = used >= 95 ? NSColor(srgbRed: 0.91, green: 0.40, blue: 0.36, alpha: 1)
                              : NSColor(srgbRed: 0.95, green: 0.76, blue: 0.31, alpha: 1)
        let label = a.next == nil ? "LAST ACCOUNT · NO SWITCH"
            : near ? "SWITCH SOON · \(Int(used.rounded()))%" : "SWITCHES AT LIMIT"
        text(label, labelFont, near ? warn : NSColor(white: 1, alpha: 0.45),
             at: NSPoint(x: x, y: bounds.minY + 1), maxWidth: accountWidth - 12)

        // Badge for the account in use.
        let name = a.active.uppercased()
        let pw = ceil(width(name, pillFont)) + 10, ph: CGFloat = 14, py = bounds.minY + 13
        let fill = near ? warn.cgColor : CGColor(gray: 1, alpha: 0.92)
        c.setFillColor(fill)
        c.addPath(CGPath(roundedRect: CGRect(x: x, y: py, width: pw, height: ph), cornerWidth: 4, cornerHeight: 4, transform: nil))
        c.fillPath()
        text(name, pillFont, .black, at: NSPoint(x: x + 5, y: py), maxWidth: pw - 6)
        x += pw + 5

        // Arrow and the next account, dimmer: it's where you go, not where you are.
        if let next = a.next {
            text("→", nextFont, NSColor(white: 1, alpha: 0.55), at: NSPoint(x: x, y: py - 1))
            x += ceil(width("→", nextFont)) + 4
            text(next.uppercased(), nextFont, NSColor(white: 1, alpha: 0.7), at: NSPoint(x: x, y: py), maxWidth: max(10, maxX - x))
        }
    }

    /// Draws compact 5-hour and weekly gauges right-aligned in `bounds` (the main bar, always on).
    static func drawUsage(_ c: CGContext, bounds: CGRect, limits l: Limits?) {
        var items: [(String, Double, Double)] = []
        if let u = l?.fiveHour, let r = l?.fiveReset { items.append(("5H ↻\(resetIn(r))", u, r)) }
        if let u = l?.week, let r = l?.weekReset { items.append(("WK ↻\(resetIn(r))", u, r)) }
        guard !items.isEmpty else {
            text("USAGE", labelFont, NSColor(white: 1, alpha: 0.45), at: NSPoint(x: bounds.maxX - 66, y: bounds.minY + 1))
            text("—", valueFont, NSColor(white: 1, alpha: 0.6), at: NSPoint(x: bounds.maxX - 66, y: bounds.minY + 13))
            return
        }
        let colW: CGFloat = 70
        var x = bounds.maxX - 4 - colW * CGFloat(items.count)
        c.setFillColor(CGColor(gray: 1, alpha: 0.15))
        c.fill(CGRect(x: x - 8, y: bounds.minY + 5, width: 1, height: bounds.height - 10))
        for (label, used, _) in items {
            let value = "\(Int(used.rounded()))%"
            text(label, labelFont, NSColor(white: 1, alpha: 0.45), at: NSPoint(x: x, y: bounds.minY + 1), maxWidth: colW - 4)
            let gw = colW - 10 - width(value, valueFont)
            gauge(c, x: x, y: bounds.minY + 18, pct: used / 100, width: gw)
            text(value, valueFont, .white, at: NSPoint(x: x + gw + 4, y: bounds.minY + 13))
            x += colW
        }
    }

    private static func width(_ s: String, _ f: NSFont) -> CGFloat {
        NSAttributedString(string: s, attributes: [.font: f]).size().width
    }

    private static func resetIn(_ epoch: Double) -> String {
        let m = Int(max(0, epoch - Date().timeIntervalSince1970) / 60)
        if m >= 24 * 60 { return "\(m / 1440)d\(m % 1440 / 60)h" }
        return m >= 60 ? "\(m / 60)h\(m % 60)m" : "\(m)m"
    }

    static func gauge(_ c: CGContext, x: CGFloat, y: CGFloat, pct: Double, width w: CGFloat = 32) {
        let h: CGFloat = 6
        c.setFillColor(CGColor(gray: 1, alpha: 0.18))
        c.fill(CGRect(x: x, y: y, width: w, height: h))
        let p = min(1, max(0, pct))
        let color: CGColor = p < 0.6 ? CGColor(srgbRed: 0.55, green: 0.82, blue: 0.49, alpha: 1)
            : p < 0.85 ? CGColor(srgbRed: 0.95, green: 0.76, blue: 0.31, alpha: 1)
            : CGColor(srgbRed: 0.91, green: 0.40, blue: 0.36, alpha: 1)
        c.setFillColor(color)
        c.fill(CGRect(x: x, y: y, width: max(1, w * CGFloat(p)), height: h))
    }

    private static func text(_ s: String, _ f: NSFont, _ col: NSColor, at p: NSPoint, maxWidth: CGFloat = .greatestFiniteMagnitude) {
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        let a = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: col, .paragraphStyle: para])
        if maxWidth < .greatestFiniteMagnitude {
            a.draw(with: NSRect(x: p.x, y: p.y, width: maxWidth, height: f.pointSize + 5), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        } else {
            a.draw(at: p)
        }
    }
}
