import Foundation
import CoreGraphics
import CoreImage

/// Stylised effects for the photo editor. All are Core Image graphs; sizes are relative to the
/// image so a small preview and the full-resolution save look the same.
enum PhotoEffect: String, CaseIterable, Identifiable, Sendable {
    // Glitch
    case rgbSplit = "RGB split", glitch = "Glitch", vhs = "VHS", scanlines = "Scanlines", blockShift = "Block shift", pixelStretch = "Pixel stretch"
    // Light
    case lightLeak = "Light leak", filmBurn = "Film burn", dreamy = "Dreamy", goldenHour = "Golden hour", haze = "Haze", oldFilm = "Old film", cyberpunk = "Cyberpunk", duotone = "Duotone"
    // Lens
    case zoomBlur = "Zoom blur", motionBlur = "Motion blur", tiltShift = "Tilt shift", fisheye = "Fisheye", prism = "Prism", softFocus = "Soft focus", bokeh = "Bokeh"
    // Distort
    case twirl = "Twirl", vortex = "Vortex", bulge = "Bulge", pinch = "Pinch", glass = "Glass", displace = "Displace", lightTunnel = "Light tunnel"
    // Mirror
    case mirror = "Mirror", mirrorVertical = "Mirror down", kaleidoscope = "Kaleidoscope", triangles = "Triangles", fourfold = "Fourfold", opTile = "Op tile"
    // Generative
    case edges = "Edges", neonEdges = "Neon edges", emboss = "Emboss", threshold = "Threshold", posterize = "Posterize", invert = "Invert", thermal = "Thermal", xray = "X-ray", feedback = "Feedback", slitScan = "Slit scan", hueShift = "Hue shift"
    // Art
    case halftone = "Halftone", cmyk = "CMYK print", lines = "Line screen", hatch = "Crosshatch", crystal = "Crystallize", pointillism = "Pointillism", hexagons = "Hexagons", sketch = "Sketch", painting = "Painting"

    var id: String { rawValue }

    enum Group: String, CaseIterable, Identifiable {
        case glitch = "Glitch", light = "Light", lens = "Lens", distort = "Distort", mirror = "Mirror", generative = "Generative", art = "Art"
        var id: String { rawValue }
        var effects: [PhotoEffect] { PhotoEffect.allCases.filter { $0.group == self } }
    }

    var group: Group {
        switch self {
        case .rgbSplit, .glitch, .vhs, .scanlines, .blockShift, .pixelStretch: .glitch
        case .lightLeak, .filmBurn, .dreamy, .goldenHour, .haze, .oldFilm, .cyberpunk, .duotone: .light
        case .zoomBlur, .motionBlur, .tiltShift, .fisheye, .prism, .softFocus, .bokeh: .lens
        case .twirl, .vortex, .bulge, .pinch, .glass, .displace, .lightTunnel: .distort
        case .mirror, .mirrorVertical, .kaleidoscope, .triangles, .fourfold, .opTile: .mirror
        case .edges, .neonEdges, .emboss, .threshold, .posterize, .invert, .thermal, .xray, .feedback, .slitScan, .hueShift: .generative
        case .halftone, .cmyk, .lines, .hatch, .crystal, .pointillism, .hexagons, .sketch, .painting: .art
        }
    }

    func apply(to input: CIImage, amount: Double) -> CIImage {
        guard amount > 0 else { return input }
        let out = full(input).cropped(to: input.extent)
        guard amount < 1 else { return out }
        return input.applyingFilter("CIDissolveTransition", parameters: ["inputTargetImage": out, "inputTime": amount]).cropped(to: input.extent)
    }

    private func full(_ img: CIImage) -> CIImage {
        let e = img.extent, w = e.width, h = e.height, s = min(w, h)
        let c = CIVector(x: e.midX, y: e.midY)
        let edge = img.clampedToExtent()
        func f(_ name: String, _ p: [String: Any] = [:], on i: CIImage? = nil) -> CIImage { (i ?? edge).applyingFilter(name, parameters: p) }
        func moved(_ i: CIImage, _ x: CGFloat, _ y: CGFloat) -> CIImage { i.transformed(by: CGAffineTransform(translationX: x, y: y)) }
        func channel(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ i: CIImage) -> CIImage {
            f("CIColorMatrix", ["inputRVector": CIVector(x: r, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: g, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0)], on: i)
        }
        func add(_ a: CIImage, _ b: CIImage) -> CIImage { f("CIMaximumCompositing", ["inputBackgroundImage": b], on: a) }
        func split(_ d: CGFloat) -> CIImage { add(channel(1, 0, 0, moved(edge, d, 0)), add(channel(0, 1, 0, edge), channel(0, 0, 1, moved(edge, -d, 0)))) }
        func solid(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CIImage { CIImage(color: CIColor(red: r, green: g, blue: b, alpha: a)).cropped(to: e) }
        func radial(at p: CGPoint, radius: CGFloat, _ color: CIColor) -> CIImage {
            CIFilter(name: "CIRadialGradient", parameters: ["inputCenter": CIVector(cgPoint: p), "inputRadius0": 0, "inputRadius1": radius, "inputColor0": color, "inputColor1": CIColor(red: 0, green: 0, blue: 0, alpha: 0)])!.outputImage!.cropped(to: e)
        }
        func screen(_ top: CIImage, over bottom: CIImage) -> CIImage { f("CIScreenBlendMode", ["inputBackgroundImage": bottom], on: top) }
        func scan(_ i: CIImage) -> CIImage {
            let t = max(1, h / 240)
            let g = CIFilter(name: "CIStripesGenerator", parameters: ["inputColor0": CIColor.white, "inputColor1": CIColor(red: 0.45, green: 0.45, blue: 0.45), "inputWidth": t, "inputSharpness": 0.7])!.outputImage!
                .transformed(by: CGAffineTransform(rotationAngle: .pi / 2)).cropped(to: e)
            return f("CIMultiplyBlendMode", ["inputBackgroundImage": i], on: g)
        }
        func slices(_ count: Int, _ strength: CGFloat) -> CIImage {
            var out = img
            for n in stride(from: 0, to: count, by: 2) {
                let band = CGRect(x: e.minX, y: e.minY + h * CGFloat(n) / CGFloat(count), width: w, height: h / CGFloat(count) * (n % 3 == 0 ? 0.55 : 1))
                let dx = w * strength * CGFloat(sin(Double(n) * 12.9898 + 1))
                out = moved(edge, dx, 0).cropped(to: band).composited(over: out)
            }
            return out
        }

        switch self {
        case .rgbSplit: return split(w * 0.014)
        case .glitch: return slices(22, 0.07).clampedToExtent().cropped(to: e).applyingFilter("CIColorControls", parameters: ["inputSaturation": 1.35])
        case .vhs: return scan(f("CIColorControls", ["inputSaturation": 0.75, "inputContrast": 0.9, "inputBrightness": 0.03], on: split(w * 0.008)))
        case .scanlines: return scan(img)
        case .blockShift:
            var out = img
            let n = 7
            for i in 0..<14 {
                let x = (i * 5) % n, y = (i * 3 + i / n) % n
                let r = CGRect(x: e.minX + w * CGFloat(x) / CGFloat(n), y: e.minY + h * CGFloat(y) / CGFloat(n), width: w / CGFloat(n) * 1.6, height: h / CGFloat(n) * 0.7)
                out = moved(edge, w * 0.06 * (i % 2 == 0 ? 1 : -1), h * 0.02).cropped(to: r).composited(over: out)
            }
            return out
        case .pixelStretch:
            let cut = e.minX + w * 0.68
            let column = img.cropped(to: CGRect(x: cut, y: e.minY, width: 1, height: h)).clampedToExtent()
            return column.cropped(to: CGRect(x: cut, y: e.minY, width: e.maxX - cut, height: h)).composited(over: img)
        case .lightLeak:
            let a = radial(at: CGPoint(x: e.minX, y: e.maxY), radius: s * 1.05, CIColor(red: 1, green: 0.42, blue: 0.12, alpha: 0.9))
            return screen(radial(at: CGPoint(x: e.maxX, y: e.minY + h * 0.2), radius: s * 0.8, CIColor(red: 1, green: 0.2, blue: 0.55, alpha: 0.7)), over: screen(a, over: img))
        case .filmBurn: return screen(radial(at: CGPoint(x: e.maxX, y: e.midY), radius: s * 1.15, CIColor(red: 1, green: 0.6, blue: 0.05, alpha: 1)), over: f("CISepiaTone", ["inputIntensity": 0.35], on: img))
        case .dreamy: return f("CIBloom", ["inputRadius": s * 0.035, "inputIntensity": 1.0])
        case .goldenHour: return f("CISoftLightBlendMode", ["inputBackgroundImage": img], on: solid(1, 0.62, 0.15))
        case .haze: return screen(solid(0.55, 0.6, 0.7, 0.55), over: f("CIGaussianBlur", ["inputRadius": s * 0.004]).cropped(to: e))
        case .oldFilm:
            let dust = CIFilter(name: "CIRandomGenerator")!.outputImage!.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0, y: 1, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 1, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 1, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0.07)]).cropped(to: e)
            return f("CIVignette", ["inputIntensity": 1.6, "inputRadius": 2], on: dust.composited(over: f("CISepiaTone", ["inputIntensity": 0.85], on: img)))
        case .cyberpunk:
            let mapped = f("CIFalseColor", ["inputColor0": CIColor(red: 0.12, green: 0.0, blue: 0.38), "inputColor1": CIColor(red: 0.2, green: 1, blue: 0.98)], on: img)
            return screen(radial(at: CGPoint(x: e.minX + w * 0.2, y: e.minY + h * 0.25), radius: s, CIColor(red: 1, green: 0, blue: 0.75, alpha: 0.75)), over: mapped)
        case .duotone: return f("CIFalseColor", ["inputColor0": CIColor(red: 0.16, green: 0.05, blue: 0.4), "inputColor1": CIColor(red: 1, green: 0.72, blue: 0.5)], on: img)
        case .zoomBlur: return f("CIZoomBlur", ["inputCenter": c, "inputAmount": s * 0.035])
        case .motionBlur: return f("CIMotionBlur", ["inputRadius": s * 0.025, "inputAngle": 0])
        case .tiltShift:
            func ramp(_ from: CGFloat, _ to: CGFloat) -> CIImage {
                CIFilter(name: "CISmoothLinearGradient", parameters: ["inputPoint0": CIVector(x: 0, y: e.minY + h * from), "inputPoint1": CIVector(x: 0, y: e.minY + h * to), "inputColor0": CIColor.white, "inputColor1": CIColor.black])!.outputImage!
            }
            let mask = f("CIMaximumCompositing", ["inputBackgroundImage": ramp(1, 0.62)], on: ramp(0, 0.38)).cropped(to: e)
            return f("CIBlendWithMask", ["inputBackgroundImage": img, "inputMaskImage": mask], on: f("CIGaussianBlur", ["inputRadius": s * 0.022]))
        case .fisheye: return f("CIBumpDistortion", ["inputCenter": c, "inputRadius": s * 0.75, "inputScale": 0.55])
        case .prism:
            let k: CGFloat = 1.045
            func zoomed(_ z: CGFloat) -> CIImage { edge.transformed(by: CGAffineTransform(translationX: e.midX, y: e.midY).scaledBy(x: z, y: z).translatedBy(x: -e.midX, y: -e.midY)) }
            return add(channel(1, 0, 0, zoomed(k)), add(channel(0, 1, 0, zoomed(1.02)), channel(0, 0, 1, edge)))
        case .softFocus: return img.applyingFilter("CIDissolveTransition", parameters: ["inputTargetImage": f("CIBloom", ["inputRadius": s * 0.02, "inputIntensity": 0.7], on: f("CIGaussianBlur", ["inputRadius": s * 0.012])), "inputTime": 0.55])
        case .bokeh: return f("CIBokehBlur", ["inputRadius": min(s * 0.018, 40), "inputRingAmount": 0.4, "inputSoftness": 0.6])
        case .twirl: return f("CITwirlDistortion", ["inputCenter": c, "inputRadius": s * 0.55, "inputAngle": 2.2])
        case .vortex: return f("CIVortexDistortion", ["inputCenter": c, "inputRadius": s * 0.6, "inputAngle": 14])
        case .bulge: return f("CIBumpDistortion", ["inputCenter": c, "inputRadius": s * 0.42, "inputScale": 0.8])
        case .pinch: return f("CIPinchDistortion", ["inputCenter": c, "inputRadius": s * 0.62, "inputScale": 0.55])
        case .glass, .displace:
            let cell = self == .glass ? max(2, s / 90) : max(4, s / 9)
            let noise = CIFilter(name: "CIRandomGenerator")!.outputImage!.transformed(by: CGAffineTransform(scaleX: cell, y: cell))
                .applyingFilter("CIGaussianBlur", parameters: ["inputRadius": cell * 0.4]).cropped(to: e.insetBy(dx: -cell * 2, dy: -cell * 2))
            if self == .glass { return f("CIGlassDistortion", ["inputTexture": noise, "inputCenter": c, "inputScale": s * 0.06]) }
            return f("CIDisplacementDistortion", ["inputDisplacementImage": noise, "inputScale": s * 0.16])
        case .lightTunnel: return f("CILightTunnel", ["inputCenter": c, "inputRadius": s * 0.33, "inputRotation": 0.6])
        case .mirror:
            let half = img.cropped(to: CGRect(x: e.minX, y: e.minY, width: w / 2, height: h))
            return half.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 2 * e.midX, ty: 0)).composited(over: half)
        case .mirrorVertical:
            let half = img.cropped(to: CGRect(x: e.minX, y: e.midY, width: w, height: h / 2))
            return half.transformed(by: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 2 * e.midY)).composited(over: half)
        case .kaleidoscope: return f("CIKaleidoscope", ["inputCount": 8, "inputCenter": c, "inputAngle": 0.3]).clampedToExtent()
        case .triangles: return f("CITriangleKaleidoscope", ["inputPoint": c, "inputSize": s * 0.55, "inputDecay": 0.95], on: img).clampedToExtent()
        case .fourfold: return f("CIFourfoldReflectedTile", ["inputCenter": c, "inputWidth": s * 0.5], on: img)
        case .opTile: return f("CIOpTile", ["inputCenter": c, "inputWidth": s * 0.14, "inputScale": 2.2])
        case .edges: return f("CIEdges", ["inputIntensity": 8])
        case .neonEdges: return f("CIBloom", ["inputRadius": s * 0.012, "inputIntensity": 1.2], on: f("CIColorControls", ["inputSaturation": 2.5], on: f("CIEdges", ["inputIntensity": 12]))).clampedToExtent()
        case .emboss: return f("CIConvolution3X3", ["inputWeights": CIVector(values: [-2, -1, 0, -1, 1, 1, 0, 1, 2], count: 9), "inputBias": 0], on: f("CIPhotoEffectMono")).settingAlphaOne(in: e)
        case .threshold: return f("CIColorThreshold", ["inputThreshold": 0.42])
        case .posterize: return f("CIColorPosterize", ["inputLevels": 4])
        case .invert: return f("CIColorInvert")
        case .thermal: return f("CIThermal")
        case .xray: return f("CIXRay")
        case .feedback:
            var out = img
            for i in 1...6 {
                let z = pow(0.84, CGFloat(i))
                let t = CGAffineTransform(translationX: e.midX, y: e.midY).rotated(by: CGFloat(i) * 0.09).scaledBy(x: z, y: z).translatedBy(x: -e.midX, y: -e.midY)
                out = img.transformed(by: t).composited(over: out)
            }
            return out
        case .slitScan:
            var out = img
            let n = 48
            for i in 0..<n {
                let band = CGRect(x: e.minX + w * CGFloat(i) / CGFloat(n), y: e.minY, width: w / CGFloat(n) + 1, height: h)
                out = moved(edge, 0, h * 0.07 * sin(CGFloat(i) * 0.42)).cropped(to: band).composited(over: out)
            }
            return out
        case .hueShift: return f("CIHueAdjust", ["inputAngle": 2.1])
        case .halftone: return f("CIDotScreen", ["inputCenter": c, "inputWidth": max(3, s / 85), "inputSharpness": 0.7])
        case .cmyk: return f("CICMYKHalftone", ["inputCenter": c, "inputWidth": max(3, s / 95)])
        case .lines: return f("CILineScreen", ["inputCenter": c, "inputWidth": max(3, s / 90), "inputAngle": 0.6])
        case .hatch: return f("CIHatchedScreen", ["inputCenter": c, "inputWidth": max(3, s / 80)])
        case .crystal: return f("CICrystallize", ["inputCenter": c, "inputRadius": max(2, s / 55)])
        case .pointillism: return f("CIPointillize", ["inputCenter": c, "inputRadius": max(2, s / 80)]).cropped(to: e).composited(over: img)
        case .hexagons: return f("CIHexagonalPixellate", ["inputCenter": c, "inputScale": max(3, s / 45)])
        case .sketch: return f("CILineOverlay", on: edge).cropped(to: e).composited(over: solid(1, 1, 1))
        case .painting: return f("CIColorPosterize", ["inputLevels": 9], on: f("CIMorphologyMaximum", ["inputRadius": s / 260], on: f("CIMedianFilter"))).applyingFilter("CIColorControls", parameters: ["inputSaturation": 1.3])
        }
    }
}
