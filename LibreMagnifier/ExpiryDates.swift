import Foundation

/// Picks the expiry date out of the text on a package.
enum ExpiryDates {
    struct Found: Equatable {
        /// As printed.
        var printed: String
        /// Best reading of it. The day is missing when the package has none.
        var year: Int
        var month: Int
        var day: Int?
        /// 03/04/27 can be March or April. Such a date is shown as printed.
        var ambiguous = false
        /// Which of the lines it was on.
        var line = 0

        fileprivate var needsWord = false
        fileprivate var order: Int { year * 10000 + month * 100 + (day ?? 31) }

        /// Spelled out, so 12/25 cannot be mistaken for anything else.
        func text(locale: Locale) -> String {
            var parts = DateComponents(year: year, month: month, day: day ?? 1)
            parts.calendar = Calendar(identifier: .gregorian)
            guard !ambiguous, let date = parts.date else { return printed }
            let format = DateFormatter()
            format.calendar = parts.calendar
            format.locale = locale
            format.setLocalizedDateFormatFromTemplate(day == nil ? "yMMMM" : "yMMMMd")
            return format.string(from: date)
        }
    }

    /// The last date is taken, since food is packed before it expires, and one
    /// printed beside a word such as EXP comes first.
    static func best(in lines: [String]) -> Found? {
        let clean = lines.map(tidy)
        let hasWord = clean.contains { lastWord(in: $0) == .expiry }
        var marked: [Found] = [], plain: [Found] = []
        for (i, line) in clean.enumerated() {
            for (range, date) in dates(in: line) where hasWord || !date.needsWord {
                var date = date
                date.line = i
                switch lastWord(in: String(line[..<range.lowerBound])) {
                case .expiry: marked.append(date)
                case .made:   continue
                case nil:     plain.append(date)
                }
            }
        }
        return (marked.isEmpty ? plain : marked).max { $0.order < $1.order }
    }

    // MARK: - Words

    private enum Word { case expiry, made }

    private static let expiryWords = [
        "EXP", "BEST BEFORE", "BEST BY", "BEST IF", "BB", "USE BY", "USE BEFORE", "SELL BY", "ENJOY BY",
        "MHD", "MINDESTENS", "HALTBAR", "VERBRAUCHEN", "DLC", "DLUO", "DDM", "CONSOMMER", "PEREMPTION",
        "CONSUMIR", "CONSUMO", "CAD", "VENC", "VTO", "SCAD", "CONSUMARSI", "VAL", "THT", "TGT", "HOUDBAAR",
        "BAST FORE", "HOLDBAR", "PARASTA", "VIIMEINEN", "NAJLEPIEJ", "TERMIN", "SPOTREBUJTE", "TETT", "SKT",
        "MINOSEGET", "BAIK DIGUNAKAN", "HSD", "ГОДЕН", "УПОТРЕБИТЬ", "ВЖИТИ", "ΑΝΑΛΩΣΗ",
        "賞味期限", "消費期限", "有效期", "有效日期", "保质期", "保存期限", "유통기한", "소비기한",
        "صلاحية", "انتهاء", "انقضا", "หมดอายุ", "ควรบริโภค"].map(tidy)

    private static let madeWords = [
        "MFG", "MFD", "MANUF", "PROD", "PACKED", "PKD", "PACK DATE", "HERGESTELLT", "FAB", "ELAB", "EMBALLE",
        "URETIM", "NSX", "ИЗГОТОВ", "ВИГОТОВ", "生产日期", "製造", "제조", "إنتاج", "تولید", "ผลิต"].map(tidy)

    private static func lastWord(in text: String) -> Word? {
        func last(_ words: [String]) -> String.Index? {
            words.compactMap { word -> String.Index? in
                var end = text.endIndex
                while let r = text.range(of: word, options: .backwards, range: text.startIndex..<end) {
                    // The start of a word, so that INTERVAL does not count as VAL.
                    if r.lowerBound == text.startIndex || !word.first!.isASCII
                        || !text[text.index(before: r.lowerBound)].isLetter { return r.lowerBound }
                    end = r.lowerBound
                }
                return nil
            }.max()
        }
        switch (last(expiryWords), last(madeWords)) {
        case (nil, nil): return nil
        case (_?, nil):  return .expiry
        case (nil, _?):  return .made
        case (let e?, let m?): return e > m ? .expiry : .made
        }
    }

    // MARK: - Dates

    /// Capitals, no accents, western digits, and the usual misreadings of 0
    /// and 1 put right.
    private static func tidy(_ text: String) -> String {
        var c = Array(text.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil).uppercased())
        for i in c.indices where !c[i].isASCII && c[i].isNumber && c[i].unicodeScalars.first?.properties.numericType == .decimal {
            if let n = c[i].wholeNumberValue { c[i] = Character(String(n)) }
        }
        func isDigit(_ i: Int) -> Bool { c.indices.contains(i) && c[i].isASCII && c[i].isNumber }
        func isEdge(_ i: Int) -> Bool { !c.indices.contains(i) || isDigit(i) || " ./-".contains(c[i]) }
        for i in c.indices where "OIL|".contains(c[i]) && isEdge(i - 1) && isEdge(i + 1)
            && (isDigit(i - 1) || isDigit(i + 1)) {
            c[i] = c[i] == "O" ? "0" : "1"
        }
        return String(c)
    }

    private static let months: [String: Int] = {
        var all: [String: Int] = [:]
        for id in ["en", "de", "fr", "es", "it", "pt", "nl", "sv", "da", "nb", "pl", "tr", "ro", "hu", "id", "ru", "uk", "el"] {
            let format = DateFormatter()
            format.locale = Locale(identifier: id)
            for names in [format.monthSymbols, format.shortMonthSymbols, format.standaloneMonthSymbols] {
                for (i, name) in (names ?? []).enumerated() {
                    let key = tidy(name).trimmingCharacters(in: .punctuationCharacters)
                    if key.count >= 3, all[key] == nil { all[key] = i + 1 }
                }
            }
        }
        all["SEPT"] = 9
        return all
    }()

    private enum Part { case day, month, year, name }
    private static let patterns: [(NSRegularExpression, [Part])] = {
        let name = "(" + months.keys.sorted { $0.count > $1.count }
            .map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|") + ")"
        let gap = "[ .,/'-]*", dash = " ?[./ -] ?", two = "(\\d{1,2})"
        let long = "((?:20|25)\\d\\d)", year = "((?:20|25)\\d\\d|\\d\\d)"
        let start = "(?<![\\d])(?<!\\d[./-])", end = "(?![\\d])", word = "(?<!\\p{L})"
        return [
            (start + long + " ?[年년] ?" + two + " ?[月월] ?" + two, [.year, .month, .day]),
            (start + long + " ?[年년] ?" + two + " ?[月월]", [.year, .month]),
            (start + two + gap + name + "\\.?" + gap + year + end, [.day, .name, .year]),
            (start + long + gap + name + "\\.?" + gap + two + end, [.year, .name, .day]),
            (word + name + "\\.?" + gap + long + end, [.name, .year]),
            (word + name + "\\.?" + gap + two + "[ ,./'-]+" + year + end, [.name, .day, .year]),
            (word + name + "\\.?" + gap + "(\\d\\d)" + end, [.name, .year]),
            (start + long + dash + two + dash + two + end, [.year, .month, .day]),
            (start + two + dash + two + dash + year + end, [.day, .month, .year]),
            (start + "(20\\d\\d)(\\d\\d)(\\d\\d)" + end, [.year, .month, .day]),
            (start + two + dash + long + end, [.month, .year]),
            (start + long + " ?[./-] ?" + two + end, [.year, .month]),
            (start + two + " ?[./-] ?(\\d\\d)" + end + "(?! ?[./-] ?\\d)", [.month, .year])
        ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }
    }()

    static func dates(in line: String) -> [(Range<String.Index>, Found)] {
        var out: [(Range<String.Index>, Found)] = []
        for (pattern, parts) in patterns {
            for match in pattern.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                guard let range = Range(match.range, in: line),
                      !out.contains(where: { $0.0.overlaps(range) }),
                      let found = read(match, parts, line) else { continue }
                out.append((range, found))
            }
        }
        return out
    }

    private static func read(_ match: NSTextCheckingResult, _ parts: [Part], _ line: String) -> Found? {
        var day: Int?, month = 0, year = 0, shortYear = false, named = false
        for (i, part) in parts.enumerated() {
            guard let r = Range(match.range(at: i + 1), in: line) else { return nil }
            let text = String(line[r])
            switch part {
            case .day:   day = Int(text)
            case .month: month = Int(text) ?? 0
            case .name:  month = months[text] ?? 0; named = true
            case .year:  year = Int(text) ?? 0; shortYear = text.count == 2
            }
        }
        var ambiguous = false
        if parts == [.day, .month, .year], let d = day {
            if month > 12 {
                (day, month) = (month, d)
            } else if d <= 12 {
                ambiguous = d != month
            } else if shortYear, (20...45).contains(d) {
                // 26.12.25 is written both ways round.
                ambiguous = true
            }
        }
        if shortYear { year += 2000 }
        // Thailand counts 543 years ahead.
        if year >= 2550 { year -= 543 }
        guard (2015...2050).contains(year), (1...12).contains(month), (1...31).contains(day ?? 1),
              let r = Range(match.range, in: line) else { return nil }
        // "MAY 27" may be a day or a year, and "12/26" may not be a date at all.
        let short = shortYear && day == nil
        return Found(printed: String(line[r]).trimmingCharacters(in: .whitespaces),
                     year: year, month: month, day: day,
                     ambiguous: ambiguous || (short && named), needsWord: short)
    }
}
