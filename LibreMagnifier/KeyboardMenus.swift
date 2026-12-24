import SwiftUI

/// What the menus and the keyboard can ask the magnifier to do.
///
/// Kept apart from the screen itself, which is redrawn with every frame of
/// the camera; menus must not be.
@MainActor
final class KeyboardActions: ObservableObject {
    static let shared = KeyboardActions()

    enum Action {
        case freeze, zoomIn, zoomOut, actualSize, find, filter, read, rotate, save, settings
        case left, right, up, down
        // Only ever spoken.
        case hold, release, light, pause, next, previous, done
    }

    @Published var isFrozen = false
    /// A sheet is covering the magnifier.
    @Published var isCovered = false
    /// Keys such as Space belong to the text being typed.
    @Published var isTyping = false
    var perform: (Action) -> Void = { _ in }
}

/// The menu bar on a Mac, and the shortcuts on an iPad with a keyboard.
struct KeyboardMenus: Commands {
    @ObservedObject var actions: KeyboardActions
    @ObservedObject var language: AppLanguage

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            item("Settings", .settings, ",").disabled(actions.isCovered)
        }
        CommandGroup(replacing: .saveItem) {
            item("Save", .save, "s").disabled(actions.isCovered || !actions.isFrozen)
        }
        CommandMenu(L("Image")) {
            Group {
                item(actions.isFrozen ? "Resume" : "Freeze", .freeze, .space, [])
                item("Zoom in", .zoomIn, "+", [])
                item("Zoom out", .zoomOut, "-", [])
                item("1×", .actualSize, "0", [])
            }
            .disabled(actions.isCovered || actions.isTyping)
            Divider()
            Group {
                item("Find", .find, "f")
                item("Filters", .filter, "i")
            }
            .disabled(actions.isCovered)
            Group {
                item("Read aloud", .read, "r").disabled(actions.isCovered)
                item("Rotate", .rotate, "l").disabled(actions.isCovered || !actions.isFrozen)
            }
        }
    }

    private func item(
        _ title: String, _ action: KeyboardActions.Action,
        _ key: KeyEquivalent, _ modifiers: EventModifiers = .command
    ) -> some View {
        Button(L(title)) { actions.perform(action) }.keyboardShortcut(key, modifiers: modifiers)
    }
}

/// Keys that need no place in a menu: arrows to move around a frozen picture,
/// and = for + without holding Shift.
struct KeyboardExtras: View {
    @ObservedObject var actions: KeyboardActions

    var body: some View {
        ZStack {
            if !actions.isCovered, !actions.isTyping {
                key("=", .zoomIn)
                if actions.isFrozen {
                    ArrowKeys(keys: [
                        UIKeyCommand.inputLeftArrow: { actions.perform(.left) },
                        UIKeyCommand.inputRightArrow: { actions.perform(.right) },
                        UIKeyCommand.inputUpArrow: { actions.perform(.up) },
                        UIKeyCommand.inputDownArrow: { actions.perform(.down) },
                    ])
                }
            }
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func key(_ key: KeyEquivalent, _ action: KeyboardActions.Action) -> some View {
        Button("") { actions.perform(action) }.keyboardShortcut(key, modifiers: [])
    }
}

/// Takes the arrow keys. The system keeps them for moving its own focus, and a
/// SwiftUI shortcut has no way to ask for them first.
struct ArrowKeys: UIViewRepresentable {
    let keys: [String: () -> Void]

    func makeUIView(context: Context) -> Catcher { Catcher() }

    func updateUIView(_ view: Catcher, context: Context) {
        view.keys = keys
        view.listen()
    }

    static func dismantleUIView(_ view: Catcher, coordinator: ()) { view.resignFirstResponder() }

    final class Catcher: UIView {
        var keys: [String: () -> Void] = [:]

        override var canBecomeFirstResponder: Bool { true }
        override func didMoveToWindow() { listen() }

        func listen() {
            // Not in the middle of a redraw.
            DispatchQueue.main.async { [weak self] in
                guard let self, window != nil, !isFirstResponder else { return }
                becomeFirstResponder()
            }
        }

        override var keyCommands: [UIKeyCommand]? {
            keys.keys.map {
                let command = UIKeyCommand(input: $0, modifierFlags: [], action: #selector(pressed))
                command.wantsPriorityOverSystemBehavior = true
                return command
            }
        }

        @objc private func pressed(_ command: UIKeyCommand) {
            command.input.flatMap { keys[$0] }?()
        }
    }
}
