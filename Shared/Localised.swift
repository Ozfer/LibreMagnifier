import Foundation

/// The language the app is showing.
///
/// A choice made in Settings is kept where iOS and macOS keep their own
/// per-app language, so the two always agree and it holds after a restart.
final class AppLanguage: ObservableObject {
    static let shared = AppLanguage()
    private static let key = "AppleLanguages"

    /// Every language the app has been translated into, in its own name.
    static let all: [(code: String, name: String)] = Bundle.main.localizations
        .filter { $0 != "Base" }
        .map { code in
            let locale = Locale(identifier: code)
            return (code, (locale.localizedString(forIdentifier: code) ?? code).capitalized(with: locale))
        }
        .sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }

    /// The language picked for this app, or nil to follow the device.
    @Published private(set) var chosen: String?
    private(set) var current = "en"
    private(set) var bundle = Bundle.main

    private init() {
        let own = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")
        chosen = (own?[Self.key] as? [String])?.first.flatMap(Self.match)
        load(Bundle.main.preferredLocalizations.first ?? "en")
    }

    /// iOS cannot turn an open sheet from left-to-right to right-to-left: its
    /// text comes out mirrored. Such a choice waits until the sheet has closed.
    func choose(_ code: String?, closing close: () -> Void) {
        // Saved first: following the device only works once the app's own
        // choice is gone.
        if let code {
            UserDefaults.standard.set([code], forKey: Self.key)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.key)
        }
        let next = code ?? deviceLanguage
        let show = { [weak self] in
            self?.load(next)
            self?.chosen = code
        }
        if Self.isRightToLeft(next) == isRightToLeft {
            show()
        } else {
            waiting = show
            close()
        }
    }

    func applyWaiting() {
        waiting?()
        waiting = nil
    }

    private var waiting: (() -> Void)?

    private var deviceLanguage: String {
        let device = CFPreferencesCopyValue(
            Self.key as CFString, kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
        return Self.match(device ?? Locale.preferredLanguages) ?? "en"
    }

    private static func match(_ language: String) -> String? { match([language]) }

    private static func match(_ languages: [String]) -> String? {
        Bundle.preferredLocalizations(from: all.map(\.code), forPreferences: languages).first
    }

    private func load(_ code: String) {
        current = code
        bundle = Bundle.main.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
    }

    var locale: Locale { Locale(identifier: current) }
    var isRightToLeft: Bool { Self.isRightToLeft(current) }
    private static func isRightToLeft(_ code: String) -> Bool {
        Locale(identifier: code).language.characterDirection == .rightToLeft
    }
    var isEnglish: Bool { current.hasPrefix("en") }
}

/// Looks up text that reaches the screen through a `String` rather than a
/// literal in a SwiftUI view, which would be looked up by itself.
func L(_ key: String) -> String {
    AppLanguage.shared.bundle.localizedString(forKey: key, value: key, table: nil)
}

/// Longer explanations that are only written in English so far. In any other
/// language they are left out rather than shown in the wrong one.
func englishOnly(_ text: String) -> String? {
    AppLanguage.shared.isEnglish ? text : nil
}

func L(_ key: String, _ arguments: CVarArg...) -> String {
    String(format: L(key), locale: AppLanguage.shared.locale, arguments: arguments)
}
