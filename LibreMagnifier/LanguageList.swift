import SwiftUI

/// Each language is listed in its own name, so it can be found by someone who
/// cannot read the one the app is in now.
struct LanguageList: View {
    @ObservedObject private var language = AppLanguage.shared
    let close: () -> Void

    var body: some View {
        List {
            row(L("Automatic"), code: nil)
            Section {
                ForEach(AppLanguage.all, id: \.code) { row($0.name, code: $0.code) }
            }
        }
        .navigationTitle(L("Language"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ name: String, code: String?) -> some View {
        Button { language.choose(code, closing: close) } label: {
            HStack {
                Text(verbatim: name).foregroundStyle(Color.primary)
                Spacer()
                if language.chosen == code {
                    Image(systemName: "checkmark").fontWeight(.bold).accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(language.chosen == code ? .isSelected : [])
    }
}
