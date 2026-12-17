import AppKit
import SwiftUI

let leadTime: TimeInterval = 15 * 60     // show banner this long before start
let lateGrace: TimeInterval = 5 * 60     // still show if meeting started this recently
let seriesRefresh: TimeInterval = 15 * 60  // recurring-series rules are slow to fetch; cache them this long
let joinHosts = ["teams.microsoft.com", "teams.live.com", "zoom.us", "meet.google.com", "webex.com"]

struct Meeting {
    let key: String
    let title: String
    let start: Date
    let location: String?
    let joinURL: URL?
    let isAllDay: Bool
    var source: MeetingSource = .none
}

/// Where a meeting came from; used by Dismiss to also dismiss Outlook's own reminder.
enum MeetingSource {
    case none                                            // test banner, or no Outlook reminder to dismiss
    case legacyEvent(id: String)                         // non-recurring event, incl. a moved occurrence
    case legacyOccurrence(seriesID: String, start: Date) // occurrence computed from a recurring series
    case graph(id: String)                               // Microsoft Graph event (occurrence) id
}

// MARK: - Outlook (classic, AppleScript)

// Only calendars with this name are read; per-person calendars in the mailbox are ignored.
let calendarName = "Calendar"

let scriptHelpers = #"""
on pad(n)
    return text -2 thru -1 of ("0" & (n as string))
end pad
on fmt(d)
    return ((year of d) as string) & "-" & pad(month of d as integer) & "-" & pad(day of d) & " " & pad(hours of d) & ":" & pad(minutes of d) & ":" & pad(seconds of d)
end fmt
on safe(v)
    if v is missing value then return ""
    try
        return v as string
    on error
        return ""
    end try
end safe
on bodyText(e)
    set b to ""
    try
        -- HTML content: plain text content drops hyperlinks such as the Teams join URL
        tell application "Microsoft Outlook" to set b to content of e
    end try
    if b is missing value then set b to ""
    if (count of b) > 20000 then set b to text 1 thru 20000 of b
    return b
end bodyText
set fs to ASCII character 30
set rs to ASCII character 29

"""#

// Non-recurring events (incl. moved occurrences of a series) starting in the window, plus
// "EXC" records (master id, original time) for series occurrences that were moved away from
// a slot in the window: EXDATE does not reliably list moved occurrences.
let singlesScript = scriptHelpers + #"""
tell application "Microsoft Outlook"
    set t0 to (current date) - 5 * minutes
    set t1 to (current date) + 24 * hours
    set out to ""
    repeat with c in (every calendar whose name is "\#(calendarName)")
        set evs to (every calendar event of c whose is recurring is false and start time >= t0 and start time <= t1)
        repeat with e in evs
            -- for an exception of a series: master id and original time, to keep the banner key stable
            set mid to ""
            set rid to ""
            if is occurrence of e then
                try
                    set mid to (id of master of e) as string
                    set rid to my fmt(recurrence id of e)
                end try
            end if
            set out to out & my safe(id of e) & fs & my fmt(start time of e) & fs & my safe(all day flag of e) & fs & my safe(subject of e) & fs & my safe(location of e) & fs & my bodyText(e) & fs & mid & fs & rid & rs
        end repeat
        set exs to (every calendar event of c whose is occurrence is true and recurrence id >= t0 and recurrence id <= t1)
        repeat with e in exs
            try
                set out to out & "EXC" & fs & (id of master of e) & fs & my fmt(recurrence id of e) & rs
            end try
        end repeat
    end repeat
    return out
end tell
"""#

// Recurrence rule of every series master. Outlook returns only the master (start = first
// occurrence), so occurrences are computed in Swift. Bulk property gets: per-event access is ~10x slower.
let rulesScript = scriptHelpers + #"""
tell application "Microsoft Outlook"
    set out to ""
    repeat with c in (every calendar whose name is "\#(calendarName)")
        set q to a reference to (every calendar event of c whose is recurring is true)
        set ids to id of q
        set sts to start time of q
        set ads to all day flag of q
        set rcs to recurrence of q
        repeat with i from 1 to count of ids
            set r to item i of rcs
            set k to ""
            set t to recurrence type of r
            if t is daily then set k to "daily"
            if t is weekly then set k to "weekly"
            if t is absolute monthly then set k to "absMonthly"
            if t is relative monthly then set k to "relMonthly"
            if t is absolute yearly then set k to "absYearly"
            if t is relative yearly then set k to "relYearly"
            set dw to ""
            try
                set w to days of week of r
                repeat with v in {sunday of w, monday of w, tuesday of w, wednesday of w, thursday of w, friday of w, saturday of w}
                    if contents of v then
                        set dw to dw & "1"
                    else
                        set dw to dw & "0"
                    end if
                end repeat
            end try
            set dom to 0
            try
                set dom to day of month of r
            end try
            set ord to 0
            try
                set ord to ordinal of r
            end try
            set mon to 0
            try
                set mon to month number of r
            end try
            set ed to end date of r
            set et to ""
            set edata to ""
            if end type of ed is end date type then
                set et to "date"
                set edata to my fmt(data of ed)
            else if end type of ed is end numbered type then
                set et to "count"
                set edata to (data of ed) as string
            end if
            set out to out & (item i of ids) & fs & my fmt(item i of sts) & fs & my safe(item i of ads) & fs & k & fs & (occurrence interval of r) & fs & dw & fs & dom & fs & ord & fs & mon & fs & et & fs & edata & rs
        end repeat
    end repeat
    return out
end tell
"""#

// Display details of the given series masters (only those with upcoming occurrences).
func detailsScript(ids: [String]) -> String {
    scriptHelpers + """
    tell application "Microsoft Outlook"
        set out to ""
        repeat with i in {\(ids.joined(separator: ", "))}
            set e to calendar event id i
            set ics to ""
            try
                set ics to my safe(icalendar data of e)
            end try
            set out to out & i & fs & my safe(subject of e) & fs & my safe(location of e) & fs & my bodyText(e) & fs & ics & rs
        end repeat
        return out
    end tell
    """
}

/// New Outlook still answers AppleScript, but from the stale legacy database.
/// The mode is in Outlook's sandboxed preferences; `defaults` resolves the container via cfprefsd,
/// which avoids the "access data from other apps" prompt that reading the plist directly would trigger.
func isNewOutlook() -> Bool {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
    proc.arguments = ["read", "com.microsoft.Outlook", "IsRunningNewOutlook"]
    let out = Pipe()
    proc.standardOutput = out
    proc.standardError = FileHandle.nullDevice
    guard (try? proc.run()) != nil else { return false }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "1"
}

/// Runs an AppleScript via osascript and returns the records (split on ASCII 29) and their fields (ASCII 30).
func runOutlookScript(_ script: String) -> (records: [[String]], error: String?) {
    guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.microsoft.Outlook").isEmpty else {
        return ([], "Outlook is not running")
    }
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    proc.arguments = ["-"]
    let inPipe = Pipe(), outPipe = Pipe(), errPipe = Pipe()
    proc.standardInput = inPipe; proc.standardOutput = outPipe; proc.standardError = errPipe
    do { try proc.run() } catch { return ([], "osascript failed: \(error.localizedDescription)") }
    inPipe.fileHandleForWriting.write(script.data(using: .utf8)!)
    inPipe.fileHandleForWriting.closeFile()
    let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    guard proc.terminationStatus == 0 else {
        let msg = String(decoding: errData, as: UTF8.self)
        return ([], msg.contains("-1743") ? "Automation permission denied (System Settings → Privacy → Automation)"
                                         : "Outlook error: \(msg.prefix(120))")
    }
    let records = String(decoding: outData, as: UTF8.self).split(separator: "\u{1D}").map {
        $0.split(separator: "\u{1E}", omittingEmptySubsequences: false).map(String.init)
    }
    return (records, nil)
}

let scriptDateFormat: DateFormatter = {
    let fmt = DateFormatter()
    fmt.locale = Locale(identifier: "en_US_POSIX"); fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return fmt
}()

func joinLink(in text: String) -> URL? {
    let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    let links = detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { $0.url } ?? []
    return links.first { u in joinHosts.contains { (u.host ?? "").hasSuffix($0) } }
}

/// Returns single events, plus the keys (same format as `Series.meetings`) of moved series occurrences.
func fetchOutlookEvents() -> (events: [Meeting], movedKeys: Set<String>, error: String?) {
    let r = runOutlookScript(singlesScript)
    if let e = r.error { return ([], [], e) }
    var result: [Meeting] = []
    var moved = Set<String>()
    for f in r.records {
        if f.count == 3, f[0] == "EXC", let original = scriptDateFormat.date(from: f[2]) {
            moved.insert("\(f[1])|\(original.timeIntervalSince1970)")
            continue
        }
        guard f.count >= 6, let start = scriptDateFormat.date(from: f[1]) else { continue }
        // An exception of a series gets the same key as the computed occurrence it replaces
        // (series id + original time), so e.g. dismissing an occurrence doesn't re-show its banner.
        var key = "\(f[0])|\(start.timeIntervalSince1970)"
        if f.count >= 8, !f[6].isEmpty, let original = scriptDateFormat.date(from: f[7]) {
            key = "\(f[6])|\(original.timeIntervalSince1970)"
        }
        result.append(Meeting(key: key, title: f[3].isEmpty ? "(No title)" : f[3],
                              start: start, location: f[4], joinURL: joinLink(in: f[4] + "\n" + f[5]), isAllDay: f[2] == "true",
                              source: .legacyEvent(id: f[0])))
    }
    return (result, moved, nil)
}

/// A recurring series (Outlook master event) and its recurrence rule, in Outlook's terms.
struct Series {
    enum Kind: String { case daily, weekly, absMonthly, relMonthly, absYearly, relYearly }
    let id: String
    let start: Date          // first occurrence; its time of day applies to all occurrences
    let isAllDay: Bool
    let kind: Kind
    let interval: Int
    let weekdays: [Int]      // Calendar weekday numbers, 1 = Sunday
    let dayOfMonth: Int
    let ordinal: Int         // 1...4, 5 = last
    let month: Int
    let until: Date?         // last day an occurrence may fall on
    let count: Int?
    var title = "", location = "", joinURL: URL?
    var exdates: Set<String> = []  // "yyyyMMdd" of deleted or moved occurrences

    static let dayKey: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX"); fmt.dateFormat = "yyyyMMdd"
        return fmt
    }()

    /// Occurrence start times within [lo, hi], excluding exdates.
    func occurrences(from lo: Date, to hi: Date) -> [Date] {
        let cal = Calendar.current
        let day0 = cal.startOfDay(for: start)
        let time = cal.dateComponents([.hour, .minute, .second], from: start)
        let step = max(1, interval)
        let comps = cal.dateComponents([.year, .month, .weekday], from: day0)
        let week0 = cal.date(byAdding: .day, value: 1 - comps.weekday!, to: day0)!  // Sunday (WKST=SU)
        let month0 = cal.date(from: DateComponents(year: comps.year, month: comps.month, day: 1))!

        // Days in the month starting at `first`: the absolute day, or the ordinal-th matching weekday.
        func monthDay(_ first: Date, absolute: Bool) -> Date? {
            let days = cal.range(of: .day, in: .month, for: first)!.count
            if absolute { return cal.date(byAdding: .day, value: min(dayOfMonth, days) - 1, to: first) }
            let matches = (0..<days).map { cal.date(byAdding: .day, value: $0, to: first)! }
                .filter { weekdays.contains(cal.component(.weekday, from: $0)) }
            return ordinal >= 5 ? matches.last : matches.dropFirst(max(0, ordinal - 1)).first
        }

        var result: [Date] = []
        var n = 0
        // Walk periods (day/week/month/year × interval) from the series start; each yields candidate days.
        for p in 0... {
            let base: Date
            var days: [Date?]
            switch kind {
            case .daily:
                base = cal.date(byAdding: .day, value: p * step, to: day0)!
                days = [base]
            case .weekly:
                base = cal.date(byAdding: .day, value: 7 * p * step, to: week0)!
                days = weekdays.sorted().map { cal.date(byAdding: .day, value: $0 - 1, to: base) }
            case .absMonthly, .relMonthly:
                base = cal.date(byAdding: .month, value: p * step, to: month0)!
                days = [monthDay(base, absolute: kind == .absMonthly)]
            case .absYearly, .relYearly:
                base = cal.date(from: DateComponents(year: comps.year! + p * step, month: month > 0 ? month : comps.month, day: 1))!
                days = [monthDay(base, absolute: kind == .absYearly)]
            }
            if base > hi { break }
            for case let d? in days where d >= day0 {
                if let until, d > until { return result }
                n += 1
                if let count, n > count { return result }
                guard let t = cal.date(bySettingHour: time.hour!, minute: time.minute!, second: time.second!, of: d) else { continue }
                if t > hi { return result }
                if t >= lo && !exdates.contains(Series.dayKey.string(from: d)) { result.append(t) }
            }
        }
        return result
    }

    func meetings(from lo: Date, to hi: Date) -> [Meeting] {
        occurrences(from: lo, to: hi).map {
            Meeting(key: "\(id)|\($0.timeIntervalSince1970)", title: title.isEmpty ? "(No title)" : title,
                    start: $0, location: location, joinURL: joinURL, isAllDay: isAllDay,
                    source: .legacyOccurrence(seriesID: id, start: $0))
        }
    }
}

/// Fetches series masters that have an occurrence in [now - lateGrace, now + 2 days], with display details.
/// The 2-day horizon covers the 24h menu window for the whole `seriesRefresh` cache lifetime.
func fetchSeries() -> (series: [Series], error: String?) {
    let r = runOutlookScript(rulesScript)
    if let e = r.error { return ([], e) }
    let now = Date()
    var byID: [String: Series] = [:]
    for f in r.records {
        guard f.count >= 11, let start = scriptDateFormat.date(from: f[1]), let kind = Series.Kind(rawValue: f[3]) else { continue }
        let weekdays = f[5].enumerated().filter { $0.element == "1" }.map { $0.offset + 1 }
        let s = Series(id: f[0], start: start, isAllDay: f[2] == "true", kind: kind, interval: Int(f[4]) ?? 1,
                       weekdays: weekdays, dayOfMonth: Int(f[6]) ?? 1, ordinal: Int(f[7]) ?? 1, month: Int(f[8]) ?? 0,
                       until: f[9] == "date" ? scriptDateFormat.date(from: f[10]) : nil,
                       count: f[9] == "count" ? Int(f[10]) : nil)
        if !s.occurrences(from: now - lateGrace, to: now + 2 * 86400).isEmpty { byID[s.id] = s }
    }
    guard !byID.isEmpty else { return ([], nil) }
    let d = runOutlookScript(detailsScript(ids: Array(byID.keys)))
    if let e = d.error { return ([], e) }
    for f in d.records where f.count >= 5 {
        guard var s = byID[f[0]] else { continue }
        s.title = f[1]
        s.location = f[2]
        s.joinURL = joinLink(in: f[2] + "\n" + f[3])
        // EXDATE lists both deleted and moved occurrences; moved ones arrive as single events.
        let ics = f[4].replacingOccurrences(of: "\r\n ", with: "").replacingOccurrences(of: "\n ", with: "")
        for line in ics.split(whereSeparator: \.isNewline) where line.hasPrefix("EXDATE") {
            for v in line.split(separator: ":").last?.split(separator: ",") ?? [] { s.exdates.insert(String(v.prefix(8))) }
        }
        byID[s.id] = s
    }
    return (Array(byID.values), nil)
}

/// Dismisses Outlook's own reminder for a meeting. Returns an error message, or nil on success.
/// Legacy Outlook has no dismiss command, so the reminder is turned off on the event. For an occurrence
/// of a recurring series, `get occurrence of` first creates an exception for just that occurrence,
/// so the rest of the series keeps its reminders.
func dismissOutlookReminder(_ source: MeetingSource) async -> String? {
    switch source {
    case .none:
        return nil
    case .legacyEvent(let id):
        guard Int(id) != nil else { return nil }
        return runOutlookScript("tell application \"Microsoft Outlook\" to set has reminder of calendar event id \(id) to false").error
    case .legacyOccurrence(let seriesID, let start):
        guard Int(seriesID) != nil else { return nil }
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: start)
        // Date built from components: parsing a date string would depend on the Mac's locale
        return runOutlookScript("""
        tell application "Microsoft Outlook"
            set m to calendar event id \(seriesID)
            if has reminder of m then
                set d to current date
                set day of d to 1
                set year of d to \(c.year!)
                set month of d to \(c.month!)
                set day of d to \(c.day!)
                set time of d to \(c.hour! * 3600 + c.minute! * 60 + c.second!)
                set occ to get occurrence of m at d
                if occ is not missing value then set has reminder of occ to false
            end if
        end tell
        """).error
    case .graph(let id):
        do {
            try await GraphClient.shared.dismissReminder(eventID: id)
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

struct BannerView: View {
    let meeting: Meeting
    let onJoin: () -> Void
    let onSnooze: (Date) -> Void   // date when the banner should reappear
    let onDismiss: () -> Void

    private func countdown(_ now: Date) -> String {
        let s = Int(meeting.start.timeIntervalSince(now))
        if s > 0 { return String(format: "Starts in %d:%02d", s / 60, s % 60) }
        return "Started \(max(1, -s / 60)) min ago"
    }

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(meeting.title).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                let time = meeting.start.formatted(date: .omitted, time: .shortened)
                let loc = meeting.joinURL == nil ? meeting.location ?? "" : ""
                Text(loc.isEmpty ? time : "\(time) · \(loc)")
                    .font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(countdown(ctx.date)).font(.system(size: 26, weight: .bold)).monospacedDigit().lineLimit(1)
            }
            .fixedSize()
            if meeting.joinURL != nil {
                Button("Join", action: onJoin).buttonStyle(.borderedProminent)
            }
            Menu("Snooze") {
                Button("5 min") { onSnooze(.now + 5 * 60) }
                Button("15 min") { onSnooze(.now + 15 * 60) }
                // Only offered while "2 min before start" is still in the future.
                if meeting.start - 2 * 60 > .now {
                    Button("Until 2 min before start") { onSnooze(meeting.start - 2 * 60) }
                }
            }
            .fixedSize()
            Button("Dismiss", action: onDismiss)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            // Yellow before the start, fading yellow↔red pulse in the last minute, red once started.
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let blinking = ctx.date >= meeting.start - 60 && ctx.date < meeting.start
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !blinking)) { anim in
                    // 0...1 sine wave with a 1 s period
                    let phase = blinking ? (1 - cos(anim.date.timeIntervalSinceReferenceDate * 2 * .pi)) / 2 : 0
                    RoundedRectangle(cornerRadius: 16).fill(ctx.date >= meeting.start ? Color.red : .yellow)
                        .overlay(RoundedRectangle(cornerRadius: 16).fill(Color.red.opacity(phase)))
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.black.opacity(0.15)))
        .environment(\.colorScheme, .light)  // keep text and controls readable on yellow/red in Dark Mode
    }
}

final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var cache: [Meeting] = []
    var lastError: String?
    var shown = Set<String>()
    // Meetings whose banner was dismissed or joined (key → start), persisted so that
    // a restart doesn't show their banner again
    var handled = UserDefaults.standard.dictionary(forKey: "HandledMeetings") as? [String: Date] ?? [:]

    func markHandled(_ m: Meeting) {
        handled = handled.filter { $0.value > Date() - 24 * 3600 }  // forget past meetings
        handled[m.key] = m.start
        UserDefaults.standard.set(handled, forKey: "HandledMeetings")
    }
    var panels: [OverlayPanel] = []
    var current: Meeting?
    var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.accessory)

        // No visible menu bar for this app, but key equivalents (⌘C/⌘V/⌘X/⌘A/⌘Z) in the
        // Settings text fields are only delivered through the main menu.
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let mainMenu = NSMenu()
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        editItem.submenu = edit
        mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "bell.badge", accessibilityDescription: "Outlook Notifier")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            if let m = self?.current { self?.present(m) }
        }

        refresh()
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in self.refresh() }
        Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { _ in self.tick() }
    }

    var refreshing = false
    var series: [Series] = []
    var seriesFetched = Date.distantPast
    var usingGraph = false   // last refresh went through Microsoft Graph (New Outlook mode)
    func refresh() {
        guard !refreshing else { return }
        refreshing = true
        let needSeries = Date().timeIntervalSince(seriesFetched) > seriesRefresh
        let known = series
        DispatchQueue.global().async {
            // New Outlook has no usable AppleScript data; read the calendar from Microsoft Graph instead.
            if isNewOutlook() {
                DispatchQueue.main.async { self.refreshFromGraph() }
                return
            }
            let s = needSeries ? fetchSeries() : (series: known, error: nil)
            let r = fetchOutlookEvents()
            let now = Date()
            let recurring = s.series.flatMap { $0.meetings(from: now - lateGrace, to: now + 24 * 3600) }
                .filter { !r.movedKeys.contains($0.key) }
            DispatchQueue.main.async {
                self.refreshing = false
                self.usingGraph = false
                if needSeries && s.error == nil { self.series = s.series; self.seriesFetched = now }
                self.lastError = s.error ?? r.error
                if self.lastError == nil { self.cache = (r.events + recurring).sorted { $0.start < $1.start } }
                self.tick()
            }
        }
    }

    func refreshFromGraph() {
        Task {
            let now = Date()
            do {
                cache = try await GraphClient.shared.meetings(from: now - lateGrace, to: now + 24 * 3600).sorted { $0.start < $1.start }
                lastError = nil
            } catch {
                lastError = error.localizedDescription
            }
            refreshing = false
            usingGraph = true
            tick()
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refresh()
        menu.removeAllItems()
        func label(_ t: String) {
            let i = NSMenuItem(title: t, action: nil, keyEquivalent: "")
            i.isEnabled = false
            menu.addItem(i)
        }
        label("Next 24 hours")
        if let e = lastError { label(e) }
        if let e = dismissError { label(e) }
        let now = Date()
        let upcoming = cache.filter { $0.start >= now }
        if upcoming.isEmpty && lastError == nil { label("No events") }
        for m in upcoming {
            let day = Calendar.current.isDateInToday(m.start) ? "" : m.start.formatted(.dateTime.weekday(.abbreviated)) + " "
            let when = m.isAllDay ? "All day" : day + m.start.formatted(date: .omitted, time: .shortened)
            let item = NSMenuItem(title: "\(when)  \(m.title)", action: #selector(openEvent(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = m.joinURL
            if m.joinURL != nil { item.image = NSImage(systemSymbolName: "video", accessibilityDescription: "Join") }
            menu.addItem(item)
        }
        menu.addItem(.separator())
        if usingGraph {
            if TokenStore.load() == nil {
                menu.addItem(withTitle: "Sign in to Microsoft 365…", action: #selector(graphSignIn), keyEquivalent: "").target = self
            } else {
                menu.addItem(withTitle: "Sign out of Microsoft 365", action: #selector(graphSignOut), keyEquivalent: "").target = self
            }
            // Settings only holds the Microsoft Graph IDs, so it's only useful in New Outlook mode
            menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        }
        // Developer-only; enable per machine: defaults write local.outlook-notifier ShowTestNotification -bool YES
        if UserDefaults.standard.bool(forKey: "ShowTestNotification") {
            menu.addItem(withTitle: "Test Notification", action: #selector(test), keyEquivalent: "t").target = self
        }
        // Set from the release tag by build.sh; missing when run without the app bundle (swift run / Xcode)
        label("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")")
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc func graphSignIn() {
        Task { @MainActor in
            do {
                try await GraphSignIn.shared.signIn()
                lastError = nil
            } catch {
                lastError = error.localizedDescription
            }
            refresh()
        }
    }

    @objc func graphSignOut() {
        Task { @MainActor in
            await GraphClient.shared.signOut()
            cache = []
            refresh()
        }
    }

    var dismissError: String?   // last failure to dismiss Outlook's own reminder, shown in the menu

    func dismissInOutlook(_ m: Meeting) {
        Task {
            dismissError = await dismissOutlookReminder(m.source).map { "Couldn't dismiss Outlook reminder: \($0)" }
        }
    }

    var settingsWindow: NSWindow?

    @objc func openSettings() {
        // Rebuild the view each time so it shows the currently saved values
        let window = settingsWindow ?? NSWindow(contentRect: .zero, styleMask: [.titled, .closable],
                                                backing: .buffered, defer: false)
        window.title = "Outlook Notifier Settings"
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: SettingsView(
            onSave: { [weak self] idsChanged in
                window.close()
                guard let self else { return }
                Task { @MainActor in
                    if idsChanged { await GraphClient.shared.signOut(); self.cache = [] }
                    self.refresh()
                }
            },
            onCancel: { window.close() }))
        settingsWindow = window
        window.center()
        NSApp.activate(ignoringOtherApps: true)   // menu-bar app: bring the window to the front
        window.makeKeyAndOrderFront(nil)
    }

    @objc func openEvent(_ item: NSMenuItem) {
        if let u = item.representedObject as? URL { NSWorkspace.shared.open(u) }
    }

    @objc func test() {
        present(Meeting(key: "test-\(Date().timeIntervalSince1970)", title: "Test meeting",
                        start: Date().addingTimeInterval(180), location: "Room 1", joinURL: nil, isAllDay: false))
    }

    func tick() {
        guard current == nil else { return }
        let now = Date()
        let next = cache.first {
            !$0.isAllDay && !shown.contains($0.key) && handled[$0.key] == nil
                && $0.start <= now + leadTime && $0.start >= now - lateGrace
        }
        if let m = next { shown.insert(m.key); present(m); NSSound(named: "Glass")?.play() }
    }

    func present(_ m: Meeting) {
        closePanels()
        current = m
        for screen in NSScreen.screens {
            let w = min(720, screen.frame.width - 40), h: CGFloat = 76
            let frame = NSRect(x: screen.frame.midX - w / 2, y: screen.visibleFrame.maxY - h - 8, width: w, height: h)
            let p = OverlayPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
            p.level = .screenSaver
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.isReleasedWhenClosed = false
            p.contentView = NSHostingView(rootView: BannerView(
                meeting: m,
                onJoin: { [weak self] in
                    if let u = m.joinURL { NSWorkspace.shared.open(u) }
                    self?.dismiss()
                    self?.markHandled(m)
                    self?.dismissInOutlook(m)
                },
                onSnooze: { [weak self] in self?.snooze(m, until: $0) },
                onDismiss: { [weak self] in self?.dismiss(); self?.markHandled(m); self?.dismissInOutlook(m) }))
            p.orderFrontRegardless()
            panels.append(p)
        }
    }

    func closePanels() { panels.forEach { $0.close() }; panels = [] }

    func dismiss() { closePanels(); current = nil }

    func snooze(_ m: Meeting, until: Date) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + until.timeIntervalSinceNow) { [weak self] in
            guard let self else { return }
            // Re-show directly: tick() would skip it once it started more than lateGrace ago.
            if self.current == nil { self.present(m); NSSound(named: "Glass")?.play() }
            else { self.shown.remove(m.key) }  // another banner is up; let tick() show it afterwards
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
