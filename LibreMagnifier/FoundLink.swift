import Foundation

/// A phone number, web or e-mail address, or street address in what was read.
struct FoundLink: Identifiable, Equatable {
    var text: String
    var url: URL
    var symbol: String
    var range: NSRange
    var id: Int { range.location }

    static func all(in text: String) -> [FoundLink] {
        let kinds: NSTextCheckingResult.CheckingType = [.link, .phoneNumber, .address]
        guard let detector = try? NSDataDetector(types: kinds.rawValue) else { return [] }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { found in
            let shown = (text as NSString).substring(with: found.range).replacingOccurrences(of: "\n", with: " ")
            switch found.resultType {
            case .phoneNumber:
                guard let number = found.phoneNumber,
                      let url = URL(string: "tel:" + number.filter { $0.isNumber || $0 == "+" }) else { return nil }
                return FoundLink(text: shown, url: url, symbol: "phone.fill", range: found.range)
            case .link:
                guard let url = found.url, ["http", "https", "mailto"].contains(url.scheme?.lowercased()) else { return nil }
                return FoundLink(text: shown, url: url,
                                 symbol: url.scheme == "mailto" ? "envelope.fill" : "safari.fill", range: found.range)
            case .address:
                var maps = URLComponents(string: "https://maps.apple.com/")
                maps?.queryItems = [URLQueryItem(name: "q", value: shown)]
                guard let url = maps?.url else { return nil }
                return FoundLink(text: shown, url: url, symbol: "map.fill", range: found.range)
            default:
                return nil
            }
        }
    }
}
