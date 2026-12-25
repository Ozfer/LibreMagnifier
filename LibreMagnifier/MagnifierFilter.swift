import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

/// Colour treatments. All of them are free.
enum MagnifierFilter: String, CaseIterable, Identifiable {
    case none
    case invert
    case whiteOnBlack
    case blackOnWhite
    case yellowOnBlack
    case blackOnYellow
    case greenOnBlack
    case whiteOnBlue
    case highContrast
    case mono
    case sharpen
    case detail
    case document
    case documentDark
    case glareCut
    case brighten
    case edges
    case emboss
    case night
    case protanAid
    case deutanAid

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none:          return "None"
        case .invert:        return "Invert"
        case .whiteOnBlack:  return "White on Black"
        case .blackOnWhite:  return "Black on White"
        case .yellowOnBlack: return "Yellow on Black"
        case .blackOnYellow: return "Black on Yellow"
        case .greenOnBlack:  return "Green on Black"
        case .whiteOnBlue:   return "White on Blue"
        case .highContrast:  return "High Contrast"
        case .mono:          return "Mono"
        case .sharpen:       return "Sharpen"
        case .detail:        return "Detail"
        case .document:      return "Document"
        case .documentDark:  return "Document Dark"
        case .glareCut:      return "Glare Cut"
        case .brighten:      return "Brighten"
        case .edges:         return "Edges"
        case .emboss:        return "Emboss"
        case .night:         return "Night (Red)"
        case .protanAid:     return "Protan Aid"
        case .deutanAid:     return "Deutan Aid"
        }
    }

    var symbol: String {
        switch self {
        case .none:          return "circle.slash"
        case .invert:        return "circle.righthalf.filled"
        case .whiteOnBlack:  return "circle.fill"
        case .blackOnWhite:  return "circle"
        case .yellowOnBlack: return "sun.max.fill"
        case .blackOnYellow: return "sun.min"
        case .greenOnBlack:  return "leaf.fill"
        case .whiteOnBlue:   return "drop.fill"
        case .highContrast:  return "circle.hexagongrid.fill"
        case .mono:          return "camera.filters"
        case .sharpen:       return "wand.and.rays"
        case .detail:        return "sparkle.magnifyingglass"
        case .document:      return "doc.text"
        case .documentDark:  return "doc.text.fill"
        case .glareCut:      return "sun.haze.fill"
        case .brighten:      return "light.max"
        case .edges:         return "square.dashed"
        case .emboss:        return "square.stack.3d.down.right"
        case .night:         return "moon.fill"
        case .protanAid:     return "eye.trianglebadge.exclamationmark"
        case .deutanAid:     return "eye.circle"
        }
    }

    /// Grouping for the filter strip, so the options stay findable.
    var group: String {
        switch self {
        case .none, .invert, .mono, .highContrast:
            return "Basic"
        case .whiteOnBlack, .blackOnWhite, .yellowOnBlack,
             .blackOnYellow, .greenOnBlack, .whiteOnBlue:
            return "Reading"
        case .sharpen, .detail, .document, .documentDark, .glareCut, .brighten,
             .edges, .emboss, .night:
            return "Clarity"
        case .protanAid, .deutanAid:
            return "Colour vision"
        }
    }

    /// Halfway between a picture and its inverse is plain grey, so inverting
    /// is all or nothing.
    var hasStrength: Bool { self != .none && self != .invert }

    /// These turn dark print light. They are mixed with an inverted picture,
    /// because mixing with the original would cancel the print out.
    var isLightOnDark: Bool {
        switch self {
        case .whiteOnBlack, .yellowOnBlack, .greenOnBlack, .whiteOnBlue, .documentDark: return true
        default: return false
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
        contrast: Double = 1,
        strength: Double = 1
    ) -> CIImage {
        var image = input

        if brightness != 0 || contrast != 1 {
            let controls = CIFilter.colorControls()
            controls.inputImage = image
            controls.brightness = Float(brightness)
            controls.contrast = Float(contrast)
            image = controls.outputImage ?? image
        }

        let plain = image

        switch filter {
        case .none:
            break

        case .invert:
            image = invert(image)

        case .whiteOnBlack:
            image = invert(tonal(image))

        case .blackOnWhite:
            image = tonal(image)

        case .yellowOnBlack:
            image = duotone(tonal(image),
                            dark: ciColor(1, 0.85, 0.1), light: ciColor(0, 0, 0))

        case .blackOnYellow:
            image = duotone(tonal(image),
                            dark: ciColor(0, 0, 0), light: ciColor(1, 0.88, 0.25))

        case .greenOnBlack:
            image = duotone(tonal(image),
                            dark: ciColor(0.2, 1, 0.35), light: ciColor(0, 0, 0))

        case .whiteOnBlue:
            image = duotone(tonal(image),
                            dark: ciColor(1, 1, 1), light: ciColor(0.04, 0.12, 0.45))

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
            image = unsharp(image, radius: 2.5, intensity: 1.4)

        case .detail:
            // Local contrast first, then a tighter sharpen: this is what pulls
            // engraved serial numbers and faint embossing out of a surface.
            let shadows = CIFilter.highlightShadowAdjust()
            shadows.inputImage = image
            shadows.shadowAmount = 0.7
            shadows.highlightAmount = 0.55
            image = unsharp(shadows.outputImage ?? image, radius: 1.4, intensity: 1.9)

        case .document:
            image = documentise(image)

        case .documentDark:
            image = invert(documentise(image))

        case .glareCut:
            // Pull the blown-out highlights off laminated menus and glossy paper.
            let adjust = CIFilter.highlightShadowAdjust()
            adjust.inputImage = image
            adjust.highlightAmount = 0.28
            adjust.shadowAmount = 0.45
            let controls = CIFilter.colorControls()
            controls.inputImage = adjust.outputImage ?? image
            controls.contrast = 1.18
            controls.saturation = 0.85
            image = controls.outputImage ?? image

        case .brighten:
            let exposure = CIFilter.exposureAdjust()
            exposure.inputImage = image
            exposure.ev = 1.15
            let gamma = CIFilter.gammaAdjust()
            gamma.inputImage = exposure.outputImage ?? image
            gamma.power = 0.78
            image = gamma.outputImage ?? image

        case .edges:
            // Thick bright outlines over a darkened picture, so they show on
            // pale paper as well as on dark things.
            let edges = CIFilter.edges()
            edges.inputImage = small(mono(image))
            edges.intensity = 5
            let thick = CIFilter.morphologyMaximum()
            thick.inputImage = edges.outputImage
            thick.radius = 1
            let dim = CIFilter.colorMatrix()
            dim.inputImage = image
            dim.rVector = CIVector(x: 0.12, y: 0, z: 0, w: 0)
            dim.gVector = CIVector(x: 0, y: 0.12, z: 0, w: 0)
            dim.bVector = CIVector(x: 0, y: 0, z: 0.12, w: 0)
            let lines = CIFilter.blendWithMask()
            lines.inputImage = CIImage(color: ciColor(1, 0.9, 0)).cropped(to: plain.extent)
            lines.backgroundImage = dim.outputImage
            lines.maskImage = thick.outputImage.map { large($0, like: plain) }
            image = lines.outputImage ?? image

        case .emboss:
            // Lights the picture from one side, which shows raised lettering.
            let relief = CIFilter.convolutionRGB3X3()
            relief.inputImage = small(mono(image))
            relief.weights = CIVector(values: [-2, -1, 0, -1, 0, 1, 0, 1, 2], count: 9)
            relief.bias = 0.25
            image = relief.outputImage.map { large($0, like: plain) } ?? image

        case .night:
            let matrix = CIFilter.colorMatrix()
            matrix.inputImage = image
            matrix.rVector = CIVector(x: 1, y: 0.35, z: 0.2, w: 0)
            matrix.gVector = CIVector(x: 0, y: 0, z: 0, w: 0)
            matrix.bVector = CIVector(x: 0, y: 0, z: 0, w: 0)
            image = matrix.outputImage ?? image

        case .protanAid:
            image = colourVisionAid(image, protan: true)

        case .deutanAid:
            image = colourVisionAid(image, protan: false)
        }

        guard filter.hasStrength, strength < 0.99 else { return image }
        let mix = CIFilter.dissolveTransition()
        mix.inputImage = filter.isLightOnDark ? invert(plain) : plain
        mix.targetImage = image
        mix.time = Float(strength)
        return (mix.outputImage ?? image).cropped(to: plain.extent)
    }

    // MARK: - Pieces

    /// Outlines are a set number of pixels wide, so they are found in a picture
    /// of a set size. In a full-size still they would be too thin to see.
    private static func smallScale(_ image: CIImage) -> CGFloat {
        min(1, 1100 / max(image.extent.width, image.extent.height))
    }

    private static func small(_ image: CIImage) -> CIImage {
        let scale = smallScale(image)
        // Its border is extended first, or the border itself becomes an outline.
        return image.clampedToExtent().transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    }

    private static func large(_ image: CIImage, like original: CIImage) -> CIImage {
        let scale = 1 / smallScale(original)
        return image.transformed(by: CGAffineTransform(scaleX: scale, y: scale)).cropped(to: original.extent)
    }

    private static func mono(_ image: CIImage) -> CIImage {
        let grey = CIFilter.photoEffectMono()
        grey.inputImage = image
        return grey.outputImage ?? image
    }

    private static func ciColor(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CIColor {
        CIColor(red: r, green: g, blue: b)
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

    private static func unsharp(_ image: CIImage, radius: Float, intensity: Float) -> CIImage {
        let f = CIFilter.unsharpMask()
        f.inputImage = image
        f.radius = radius
        f.intensity = intensity
        return f.outputImage ?? image
    }

    /// `color0` is where luminance is 0, `color1` where it is 1.
    private static func duotone(_ image: CIImage, dark: CIColor, light: CIColor) -> CIImage {
        let f = CIFilter.falseColor()
        f.inputImage = image
        f.color0 = dark
        f.color1 = light
        return f.outputImage ?? image
    }

    /// Black print on white paper, the way a scanner would make it.
    ///
    /// Print is dark compared with the paper round it, not in itself: paper in
    /// a shadow can be darker than print in the light. So the paper is worked
    /// out first, in a small copy, and everything is measured against it.
    private static func documentise(_ image: CIImage) -> CIImage {
        let grey = mono(image)
        let scale = min(1, 240 / max(image.extent.width, image.extent.height))
        // Spreading the light parts wipes out the print. Spreading the dark
        // parts by as much puts the edges of shadows back where they were.
        let light = CIFilter.morphologyMaximum()
        light.inputImage = grey.clampedToExtent()
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale), highQualityDownsample: true)
        light.radius = 14
        let dark = CIFilter.morphologyMinimum()
        dark.inputImage = light.outputImage
        dark.radius = 14
        let soft = CIFilter.gaussianBlur()
        soft.inputImage = dark.outputImage
        soft.radius = 2
        // Something large and black is not paper in a deep shadow.
        let floor = CIFilter.colorClamp()
        floor.inputImage = soft.outputImage
        floor.minComponents = CIVector(x: 0.08, y: 0.08, z: 0.08, w: 0)
        let divide = CIFilter.divideBlendMode()
        divide.inputImage = floor.outputImage?
            .transformed(by: CGAffineTransform(scaleX: 1 / scale, y: 1 / scale)).cropped(to: image.extent)
        divide.backgroundImage = grey

        // Below 0.28 of the paper's brightness is black, above 0.72 is white.
        let gain: CGFloat = 1 / (0.72 - 0.28), bias = -0.28 * gain
        let levels = CIFilter.colorMatrix()
        levels.inputImage = unsharp(divide.outputImage ?? grey, radius: 1.8, intensity: 0.5)
        levels.rVector = CIVector(x: gain, y: 0, z: 0, w: 0)
        levels.gVector = CIVector(x: 0, y: gain, z: 0, w: 0)
        levels.bVector = CIVector(x: 0, y: 0, z: gain, w: 0)
        levels.biasVector = CIVector(x: bias, y: bias, z: bias, w: 0)
        let clamp = CIFilter.colorClamp()
        clamp.inputImage = levels.outputImage
        return (clamp.outputImage ?? grey).cropped(to: image.extent)
    }

    /// Pushes apart the colours that red-green colour blindness confuses.
    ///
    /// What such an eye misses is worked out with the model of Machado,
    /// Oliveira and Fernandes (2009), for linear light. The missing part is
    /// then moved into colours it does see, as Fidaner, Lin and Ozguven (2005)
    /// do. An aid, not a cure: the picture no longer has its true colours.
    private static func colourVisionAid(_ image: CIImage, protan: Bool) -> CIImage {
        let seen: [[CGFloat]] = protan
            ? [[0.152286, 1.052583, -0.204868], [0.114503, 0.786281, 0.099216], [-0.003882, -0.048116, 1.051998]]
            : [[0.367322, 0.860646, -0.227968], [0.280085, 0.672501, 0.047413], [-0.011820, 0.042940, 0.968881]]
        let moved: [[CGFloat]] = [[0, 0, 0], [0.7, 1, 0], [0.7, 0, 1]]
        // picture + moved x (picture - seen), as a single step.
        func row(_ i: Int) -> CIVector {
            let v = (0..<3).map { j -> CGFloat in
                (0..<3).reduce(i == j ? 1 : 0) { $0 + moved[i][$1] * (($1 == j ? 1 : 0) - seen[$1][j]) }
            }
            return CIVector(x: v[0], y: v[1], z: v[2], w: 0)
        }
        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = image
        matrix.rVector = row(0)
        matrix.gVector = row(1)
        matrix.bVector = row(2)
        return matrix.outputImage ?? image
    }
}
