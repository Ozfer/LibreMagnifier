import SwiftUI

extension View {
    /// Type that follows the device's text size. Twice as large at most, since
    /// what it is written over is the picture.
    func scaledFont(_ size: CGFloat, _ weight: Font.Weight = .regular, upTo limit: CGFloat = 2) -> some View {
        modifier(ScaledFont(size: size, weight: weight, limit: limit))
    }

    /// How a control looks when it is on or chosen. White on orange is too
    /// faint to read, so it turns black, and a tick says the same without colour.
    func onLook<S: Shape>(_ on: Bool, off: Color = Color(white: 0.17), in shape: S) -> some View {
        modifier(OnLook(on: on, off: off, shape: shape))
    }

    func onTick(_ on: Bool) -> some View { modifier(OnTick(on: on)) }

    /// The width of a slider in a list, which gets a line of its own when the
    /// text is very large.
    func sliderWidth(_ width: CGFloat = 170) -> some View { modifier(SliderWidth(width: width)) }

    /// Rows that put things under each other when the text is very large,
    /// rather than breaking words to fit them side by side.
    func roomyRows() -> some View { labelStyle(RoomyLabel()).labeledContentStyle(RoomyContent()) }
}

/// Moves things only for those who have not asked for less motion.
@MainActor
func withMotion(_ animation: Animation = .default, _ change: () -> Void) {
    if UIAccessibility.isReduceMotionEnabled { change() } else { withAnimation(animation, change) }
}

// Modifiers of their own, rather than chains written out in each button: the
// type of the whole screen is built on the stack, and an iPhone has little.
private struct OnLook<S: Shape>: ViewModifier {
    let on: Bool
    let off: Color
    let shape: S

    func body(content: Content) -> some View {
        content
            .foregroundStyle(on ? .black : .white)
            .background(on ? Color.accentColor : off, in: shape)
            .overlay(shape.stroke(.white.opacity(0.22), lineWidth: 1))
            .onTick(on)
    }
}

private struct OnTick: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        content.overlay(alignment: .topTrailing) {
            if on {
                Image(systemName: "checkmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.black, .white)
                    .font(.system(size: 17, weight: .bold))
                    .background(Circle().fill(.black).padding(-1.5))
                    .offset(x: 3, y: -3)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

private struct ScaledFont: ViewModifier {
    let size: CGFloat
    let weight: Font.Weight
    let limit: CGFloat
    @ScaledMetric(relativeTo: .body) private var hundred: CGFloat = 100

    func body(content: Content) -> some View {
        content.font(.system(size: size * min(max(hundred / 100, 1), limit), weight: weight))
    }
}

private struct SliderWidth: ViewModifier {
    let width: CGFloat
    @Environment(\.dynamicTypeSize) private var type

    func body(content: Content) -> some View {
        content.frame(width: type.isAccessibilitySize ? nil : width)
    }
}

private struct RoomyLabel: LabelStyle {
    @Environment(\.dynamicTypeSize) private var type

    func makeBody(configuration: Configuration) -> some View {
        if type.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                configuration.icon.foregroundStyle(Color.accentColor)
                configuration.title
            }
        } else {
            Label(configuration)
        }
    }
}

private struct RoomyContent: LabeledContentStyle {
    @Environment(\.dynamicTypeSize) private var type

    func makeBody(configuration: Configuration) -> some View {
        if type.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                configuration.label
                configuration.content.foregroundStyle(.secondary)
            }
        } else {
            LabeledContent(configuration)
        }
    }
}
