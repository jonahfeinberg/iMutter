import Foundation

/// Times said out loud: "20 minutes", "tomorrow at 9", "Friday morning".
enum When {
    private static let unit = #"(hours?|hrs?|minutes?|mins?|seconds?|secs?)"#
    private static let amount = #"(\d+(?:\.\d+)?|an?|half an?|a half|a couple(?: of)?|a few)"#
    private static let stretch = "(?:" + amount + #"[ -]"# + unit + #"(?: and a (half|quarter))?|(\d+) and a (half|quarter) "# + unit + ")"
    static let length = stretch + "(?:,? (?:and )?" + stretch + ")*"

    /// "An hour and a half" in seconds.
    static func seconds(_ said: String) -> Double? {
        let s = Sum.digits(said.lowercased()).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard let all = s.range(of: "^" + length + "$", options: .regularExpression), let regex = try? NSRegularExpression(pattern: stretch) else { return nil }
        var total = 0.0
        for m in regex.matches(in: s, range: NSRange(all, in: s)) {
            func part(_ i: Int) -> String { Range(m.range(at: i), in: s).map { String(s[$0]) } ?? "" }
            let isLate = !part(4).isEmpty, unit = isLate ? part(6) : part(2), extra = isLate ? part(5) : part(3), n = isLate ? part(4) : part(1)
            let size = unit.hasPrefix("h") ? 3600.0 : unit.hasPrefix("m") ? 60 : 1
            let count = Double(n) ?? (n.contains("half") ? 0.5 : n.contains("couple") ? 2 : n.contains("few") ? 3 : 1)
            total += (count + (extra == "half" ? 0.5 : extra == "quarter" ? 0.25 : 0)) * size
        }
        return total > 0 && total <= 366 * 86400 ? total : nil
    }

    static func write(_ seconds: Double) -> String {
        let s = Int(seconds.rounded()), parts = [(s / 3600, "hour"), (s / 60 % 60, "minute"), (s % 60, "second")].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }
        return parts.isEmpty ? "0 seconds" : parts.joined(separator: " ")
    }

    private static let days = ["sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4, "thursday": 5, "friday": 6, "saturday": 7]
    private static let months = ["january": 1, "february": 2, "march": 3, "april": 4, "may": 5, "june": 6, "july": 7, "august": 8, "september": 9, "october": 10, "november": 11, "december": 12]
    private static let clock = #"(?:(?:at|by|for|around) )?(?:(\d{1,2})(?::(\d{2})| (\d{2}))? ?(a\.?m\.?|p\.?m\.?|o['’]clock)(?![a-z])|(?:at|by) (\d{1,2})(?::(\d{2})| (\d{2}))?(?! ?(?:\d|%|people|percent|dollars|minutes|hours|of\b))|(\d{1,2}):(\d{2})|(noon|midnight))"#
    private static let part = #"(?:(?:in the|this|at) )?(morning|afternoon|evening|night)"#
    private static let day = #"(?:(?:on|by|for|this|next|this coming) )?(today|tonight|tomorrow|tomorrow night|the day after tomorrow|(?:sun|mon|tues|wednes|thurs|fri|satur)day)"#
    private static let date = #"(?:(?:on|by|for) )?(?:(january|february|march|april|may|june|july|august|september|october|november|december) (\d{1,2})(?:st|nd|rd|th)?|the (\d{1,2})(?:st|nd|rd|th))"#

    /// The moment in what was said, and the words that are left without it. Without a time of day, `hasTime` is false.
    static func find(in said: String, now: Date = Date(), calendar: Calendar = .current) -> (date: Date, hasTime: Bool, rest: String)? {
        var rest = Sum.digits(said)
        func take(_ pattern: String) -> [String]? {
            guard let regex = try? NSRegularExpression(pattern: #"(?<![\w$])(?:"# + pattern + #")(?!\w)"#, options: .caseInsensitive), let m = regex.matches(in: rest, range: NSRange(rest.startIndex..., in: rest)).last, let all = Range(m.range, in: rest) else { return nil }
            let parts = (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: rest).map { String(rest[$0]).lowercased() } ?? "" }
            rest.removeSubrange(all)
            return parts
        }
        func done(_ date: Date, _ hasTime: Bool) -> (Date, Bool, String) { (date, hasTime, Phrase.replace(#"\s+"#, in: rest) { _ in " " }.trimmingCharacters(in: .whitespaces.union(.init(charactersIn: ",.")))) }

        if let hit = take("(?:in|after) (" + length + ")(?: from now)?|(" + length + ") from now") {
            guard let s = seconds(hit[1].isEmpty ? hit.first { $0.hasSuffix("from now") }.map { String($0.dropLast(9)) } ?? "" : hit[1]) else { return nil }
            return done(now.addingTimeInterval(s), true)
        }
        if let hit = take(#"in (\d+|an?) (days?|weeks?|months?)(?: from now)?"#) {
            let n = Int(hit[1]) ?? 1, unit: Calendar.Component = hit[2].hasPrefix("d") ? .day : hit[2].hasPrefix("w") ? .weekOfYear : .month
            guard n < 1000, let to = calendar.date(byAdding: unit, value: n, to: now) else { return nil }
            let at = take(clock).flatMap { hour($0, "") }
            return done(at.flatMap { calendar.date(bySettingHour: $0.0, minute: $0.1, second: 0, of: to) } ?? calendar.startOfDay(for: to), at != nil)
        }

        let start = calendar.startOfDay(for: now)
        // Which day.
        var base: Date?, half = ""
        if let hit = take(date) {
            var c = DateComponents()
            if !hit[1].isEmpty { c.month = months[hit[1]]; c.day = Int(hit[2]) } else { c.day = Int(hit[3]) }
            guard let d = c.day, (1...31).contains(d) else { return nil }
            base = calendar.nextDate(after: start.addingTimeInterval(-1), matching: c, matchingPolicy: .strict)
        } else if let hit = take(day) {
            switch hit[1] {
            case "today": base = start
            case "tonight": base = start; half = "night"
            case "tomorrow": base = calendar.date(byAdding: .day, value: 1, to: start)
            case "the day after tomorrow": base = calendar.date(byAdding: .day, value: 2, to: start)
            default:
                // On a Friday, "Friday" is the next one.
                base = calendar.nextDate(after: start.addingTimeInterval(86399), matching: DateComponents(weekday: days[hit[1]]), matchingPolicy: .nextTime)
            }
        }
        let time = take(clock)
        if let hit = take(part) { half = hit[1] }
        if let time {
            guard let (h, m) = hour(time, half) else { return nil }
            let isExact = !time[4].isEmpty && !time[4].hasPrefix("o") || !time[10].isEmpty || !half.isEmpty || h > 12 || h == 0
            if let base {
                // "Tomorrow at 9" is in the morning, and "Friday at 5" is not.
                return calendar.date(bySettingHour: isExact || h > 6 ? h : (h + 12) % 24, minute: m, second: 0, of: base).map { moment in
                    // "Today at 9", said at noon.
                    !isExact && moment <= now && h < 12 ? done(calendar.date(byAdding: .hour, value: 12, to: moment) ?? moment, true) : done(moment, true)
                }
            }
            // The next time the clock says that.
            var options = [calendar.date(bySettingHour: h, minute: m, second: 0, of: start)].compactMap { $0 }
            if !isExact { options.append(contentsOf: options.map { $0.addingTimeInterval(h == 12 ? -43200 : 43200) }) }
            options += options.compactMap { calendar.date(byAdding: .day, value: 1, to: $0) }
            let later = options.filter { $0 > now }.sorted()
            // Nobody means 3 in the morning.
            return (isExact ? later.first : later.first { (6...23).contains(calendar.component(.hour, from: $0)) } ?? later.first).map { done($0, true) }
        }
        if !half.isEmpty {
            let h = ["morning": 9, "afternoon": 15, "evening": 18, "night": 20][half] ?? 9
            var at = calendar.date(bySettingHour: h, minute: 0, second: 0, of: base ?? start) ?? start
            if base == nil, at <= now { at = calendar.date(byAdding: .day, value: 1, to: at) ?? at }
            if at <= now { return done(now.addingTimeInterval(3600), true) }
            return done(at, true)
        }
        return base.map { done($0, false) }
    }

    /// Hour and minute from what `clock` found.
    private static func hour(_ p: [String], _ half: String) -> (Int, Int)? {
        if p[10] == "noon" { return (12, 0) }
        if p[10] == "midnight" { return (0, 0) }
        guard var h = Int(p[1].isEmpty ? p[5].isEmpty ? p[8] : p[5] : p[1]) else { return nil }
        let m = Int([p[2], p[3], p[6], p[7], p[9]].first { !$0.isEmpty } ?? "0") ?? 0
        guard h < 24, m < 60 else { return nil }
        let isLate = p[4].hasPrefix("p") || (!p[4].hasPrefix("a") && ["afternoon", "evening", "night"].contains(half)), isEarly = p[4].hasPrefix("a") || half == "morning"
        if isLate, h < 12 { h += 12 }
        if isEarly, h == 12 { h = 0 }
        return (h, m)
    }

    /// "Today at 5:00 PM", "Friday at 9:00 AM", "January 5".
    static func write(_ date: Date, hasTime: Bool = true, now: Date = Date(), calendar: Calendar = .current) -> String {
        let time = date.formatted(.dateTime.hour().minute()), gap = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        let day = gap == 0 ? "Today" : gap == 1 ? "Tomorrow" : gap > 1 && gap < 7 ? date.formatted(.dateTime.weekday(.wide)) : date.formatted(.dateTime.month(.wide).day())
        return hasTime ? "\(day) at \(time)" : day
    }
}
