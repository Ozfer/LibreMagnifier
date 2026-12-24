import Foundation

/// Looks up text that reaches the screen through a `String` rather than a
/// literal in a SwiftUI view, which would be looked up by itself.
func L(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: key, table: nil)
}

/// Longer explanations that are only written in English so far. In any other
/// language they are left out rather than shown in the wrong one.
func englishOnly(_ text: String) -> String? {
    Bundle.main.preferredLocalizations.first?.hasPrefix("en") == true ? text : nil
}

func L(_ key: String, _ arguments: CVarArg...) -> String {
    String(format: L(key), locale: .current, arguments: arguments)
}
