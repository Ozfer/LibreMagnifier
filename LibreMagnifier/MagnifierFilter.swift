import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

/// Colour treatments. Every one of these is a paid "Pro" feature in at least one
/// App Store magnifier; all of them are free here.
enum MagnifierFilter: String, CaseIterable, Identifiable {
    case none
    case invert
    case whiteOnBlack
    case blackOnWhite
    case highContrast
    case mono
    case sharpen
    case yellowOnBlack
    case blueOnYellow
    case night

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none:          return "None"
        case .invert:        return "Invert"
        case .whiteOnBlack:  return "White on Black"
        case .blackOnWhite:  return "Black on White"
        case .highContrast:  return "High Contrast"
        case .mono:          return "Mono"
        case .sharpen:       return "Sharpen"
        case .yellowOnBlack: return "Yellow on Black"
        case .blueOnYellow:  return "Blue on Yellow"
        case .night:         return "Night (Red)"
        }
    }

    var symbol: String {
        switch self {
        case .none:          return "circle.slash"
        case .invert:        return "circle.righthalf.filled"
        case .whiteOnBlack:  return "circle.fill"
        case .blackOnWhite:  return "circle"
        case .highContrast:  return "circle.hexagongrid.fill"
        case .mono:          return "camera.filters"
        case .sharpen:       return "wand.and.rays"
        case .yellowOnBlack: return "sun.max.fill"
        case .blueOnYellow:  return "drop.fill"
        case .night:         return "moon.fill"
        }
    }
}

/// Applies a `MagnifierFilter` plus brightness and contrast to a `CIImage`.
///
/// One shared `CIContext` is reused: creating one per frame is the usual cause
/// of a magnifier that drops frames while a filter is on.
struct FilterEngine {
    static let context = CIContext(options: [.useSoftwareRenderer: false])

    static func apply(
        _ filter: MagnifierFilter,
        to input: CIImage,
        brightness: Double = 0,
        contrast: Double = 1
    ) -> CIImage {
        var image = input

        if brightness != 0 || contrast != 1 {
            let controls = CIFilter.colorControls()
            controls.inputImage = image
            controls.brightness = Float(brightness)
            controls.contrast = Float(contrast)
            image = controls.outputImage ?? image
        }

        switch filter {
        case .none:
            break

        case .invert:
            image = invert(image)

        case .whiteOnBlack:
            image = invert(tonal(image))

        case .blackOnWhite:
            image = tonal(image)

        case .highContrast:
            let controls = CIFilter.colorControls()
            controls.inputImage = image
            controls.contrast = 2.4
            controls.saturation = 0
            image = controls.outputImage ?? image

        case .mono:
            let mono = CIFilter.photoEffectMono()
            mono.inputImage = image
            image = mono.outputImage ?? image

        case .sharpen:
            let sharpen = CIFilter.unsharpMask()
            sharpen.inputImage = image
            sharpen.radius = 2.5
            sharpen.intensity = 1.4
            image = sharpen.outputImage ?? image

        case .yellowOnBlack:
            image = duotone(invert(tonal(image)),
                            dark: CIColor(red: 0, green: 0, blue: 0),
                            light: CIColor(red: 1, green: 0.85, blue: 0.1))

        case .blueOnYellow:
            image = duotone(tonal(image),
                            dark: CIColor(red: 0.04, green: 0.12, blue: 0.6),
                            light: CIColor(red: 1, green: 0.93, blue: 0.5))

        case .night:
            let matrix = CIFilter.colorMatrix()
            matrix.inputImage = image
            matrix.rVector = CIVector(x: 1, y: 0.35, z: 0.2, w: 0)
            matrix.gVector = CIVector(x: 0, y: 0, z: 0, w: 0)
            matrix.bVector = CIVector(x: 0, y: 0, z: 0, w: 0)
            image = matrix.outputImage ?? image
        }

        return image
    }

    private static func invert(_ image: CIImage) -> CIImage {
        let f = CIFilter.colorInvert()
        f.inputImage = image
        return f.outputImage ?? image
    }

    /// Greyscale with a strong tone curve: the step that makes small print legible.
    private static func tonal(_ image: CIImage) -> CIImage {
        let noir = CIFilter.photoEffectNoir()
        noir.inputImage = image
        return noir.outputImage ?? image
    }

    private static func duotone(_ image: CIImage, dark: CIColor, light: CIColor) -> CIImage {
        let f = CIFilter.falseColor()
        f.inputImage = image
        f.color0 = dark
        f.color1 = light
        return f.outputImage ?? image
    }
}
