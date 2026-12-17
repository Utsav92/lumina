import Foundation
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreText
import Vision
import ImageIO
import UniformTypeIdentifiers

/// Everything the user has done to a photo. Rendering is a pure function of this value,
/// so undo is just restoring an earlier one.
struct PhotoEdit: Equatable, Sendable {
    enum Adjustment: String, CaseIterable, Identifiable, Sendable {
        case exposure = "Exposure", brightness = "Brightness", contrast = "Contrast", highlights = "Highlights", shadows = "Shadows"
        case saturation = "Saturation", vibrance = "Vibrance", warmth = "Warmth", tint = "Tint", hue = "Hue"
        case sharpness = "Sharpness", definition = "Definition", noise = "Noise reduction"
        case vignette = "Vignette", grain = "Film grain", bloom = "Glow", fade = "Fade"
        var id: String { rawValue }
        var range: ClosedRange<Double> {
            switch self {
            case .sharpness, .definition, .noise, .vignette, .grain, .bloom, .fade: 0...1
            default: -1...1
            }
        }
    }
    enum Look: String, CaseIterable, Identifiable, Sendable {
        case original = "Original", vivid = "Vivid", chrome = "Chrome", instant = "Instant", process = "Process", transfer = "Transfer"
        case sepia = "Sepia", mono = "Mono", noir = "Noir", tonal = "Silvertone", comic = "Comic", pixel = "Pixel"
        var id: String { rawValue }
    }
    enum Background: String, CaseIterable, Identifiable, Sendable {
        case keep = "Keep", blur = "Blur", remove = "Remove", white = "White", black = "Black"
        var id: String { rawValue }
    }
    struct Ink: Equatable, Sendable {
        var r: Double, g: Double, b: Double
        static let palette = [Ink(r: 1, g: 1, b: 1), Ink(r: 0, g: 0, b: 0), Ink(r: 1, g: 0.23, b: 0.19), Ink(r: 1, g: 0.8, b: 0), Ink(r: 0.2, g: 0.78, b: 0.35), Ink(r: 0, g: 0.48, b: 1), Ink(r: 0.69, g: 0.32, b: 0.87)]
        var cg: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    }
    /// Points are normalized to the final image, origin top-left. Width is a fraction of its width.
    struct Stroke: Equatable, Sendable { var points: [CGPoint]; var ink: Ink; var width: Double }
    struct Label: Equatable, Sendable, Identifiable {
        var id = UUID()
        var text: String
        var position: CGPoint
        var size: Double
        var ink: Ink
    }

    struct AppliedEffect: Equatable, Sendable { var effect: PhotoEffect; var amount: Double }
    /// Applied in order, so effects stack.
    var effects: [AppliedEffect] = []
    var values: [Adjustment: Double] = [:]
    var autoEnhance = false
    var look = Look.original
    var background = Background.keep
    var hideFaces = false
    var quarterTurns = 0
    var flipped = false
    var straighten = 0.0
    /// Normalized to the rotated image, origin top-left.
    var crop = CGRect(x: 0, y: 0, width: 1, height: 1)
    var strokes: [Stroke] = []
    var labels: [Label] = []
}

enum PhotoEditRenderer {
    static let context = CIContext()

    static func subjectMask(of image: CGImage) async throws -> CGImage {
        let handler = ImageRequestHandler(image)
        guard let found = try await handler.perform(GenerateForegroundInstanceMaskRequest()), !found.allInstances.isEmpty else {
            throw LuminaError.unsupported("Lumina couldn't find a clear subject in this photo.")
        }
        let buffer = try found.generateScaledMask(for: found.allInstances, scaledToImageFrom: handler)
        let ci = CIImage(cvPixelBuffer: buffer)
        guard let cg = context.createCGImage(ci, from: ci.extent) else { throw LuminaError.imageDecodeFailed }
        return cg
    }

    /// Face rectangles normalized to the image, origin bottom-left.
    static func faces(in image: CGImage) async throws -> [CGRect] {
        try await DetectFaceRectanglesRequest().perform(on: image).map { $0.boundingBox.cgRect }
    }

    static func render(_ source: CGImage, edit: PhotoEdit, mask: CGImage?, faces: [CGRect], applyCrop: Bool = true, overlays: Bool = true) throws -> CGImage {
        var img = CIImage(cgImage: source)
        let base = img.extent
        func v(_ a: PhotoEdit.Adjustment) -> Float { Float(edit.values[a] ?? 0) }

        if edit.hideFaces {
            for f in faces {
                let r = CGRect(x: f.minX * base.width, y: f.minY * base.height, width: f.width * base.width, height: f.height * base.height)
                    .insetBy(dx: -f.width * base.width * 0.12, dy: -f.height * base.height * 0.12).intersection(base)
                let p = CIFilter.pixellate()
                p.inputImage = img.clampedToExtent(); p.scale = Float(max(8, r.width / 7)); p.center = CGPoint(x: r.midX, y: r.midY)
                if let o = p.outputImage { img = o.cropped(to: r).composited(over: img) }
            }
        }
        if edit.autoEnhance {
            for f in img.autoAdjustmentFilters(options: [.redEye: false]) {
                f.setValue(img, forKey: kCIInputImageKey)
                if let o = f.outputImage { img = o.cropped(to: base) }
            }
        }
        if v(.exposure) != 0 { let f = CIFilter.exposureAdjust(); f.inputImage = img; f.ev = v(.exposure) * 2; img = f.outputImage ?? img }
        if v(.brightness) != 0 || v(.contrast) != 0 || v(.saturation) != 0 {
            let f = CIFilter.colorControls(); f.inputImage = img
            f.brightness = v(.brightness) * 0.3; f.contrast = 1 + v(.contrast) * 0.5; f.saturation = 1 + v(.saturation)
            img = f.outputImage ?? img
        }
        if v(.highlights) != 0 || v(.shadows) != 0 {
            let f = CIFilter.toneCurve(); f.inputImage = img
            let s = CGFloat(v(.shadows)) * 0.15, h = CGFloat(v(.highlights)) * 0.15
            f.point0 = .zero; f.point1 = CGPoint(x: 0.25, y: 0.25 + s); f.point2 = CGPoint(x: 0.5, y: 0.5)
            f.point3 = CGPoint(x: 0.75, y: 0.75 + h); f.point4 = CGPoint(x: 1, y: 1)
            img = f.outputImage ?? img
        }
        if v(.vibrance) != 0 { let f = CIFilter.vibrance(); f.inputImage = img; f.amount = v(.vibrance); img = f.outputImage ?? img }
        if v(.warmth) != 0 || v(.tint) != 0 {
            let f = CIFilter.temperatureAndTint(); f.inputImage = img
            f.neutral = CIVector(x: 6500 + CGFloat(v(.warmth)) * 2500, y: CGFloat(v(.tint)) * 100); f.targetNeutral = CIVector(x: 6500, y: 0)
            img = f.outputImage ?? img
        }
        if v(.hue) != 0 { let f = CIFilter.hueAdjust(); f.inputImage = img; f.angle = v(.hue) * .pi; img = f.outputImage ?? img }
        if v(.noise) > 0 { let f = CIFilter.noiseReduction(); f.inputImage = img.clampedToExtent(); f.noiseLevel = v(.noise) * 0.1; img = (f.outputImage ?? img).cropped(to: base) }
        if v(.definition) > 0 { let f = CIFilter.unsharpMask(); f.inputImage = img.clampedToExtent(); f.radius = Float(base.width / 60); f.intensity = v(.definition); img = (f.outputImage ?? img).cropped(to: base) }
        if v(.sharpness) > 0 { let f = CIFilter.sharpenLuminance(); f.inputImage = img.clampedToExtent(); f.sharpness = v(.sharpness) * 2; img = (f.outputImage ?? img).cropped(to: base) }

        func apply(_ name: String) { img = img.clampedToExtent().applyingFilter(name).cropped(to: base) }
        switch edit.look {
        case .original: break
        case .vivid: img = img.applyingFilter("CIColorControls", parameters: ["inputSaturation": 1.4, "inputContrast": 1.08])
        case .chrome: apply("CIPhotoEffectChrome")
        case .instant: apply("CIPhotoEffectInstant")
        case .process: apply("CIPhotoEffectProcess")
        case .transfer: apply("CIPhotoEffectTransfer")
        case .sepia: apply("CISepiaTone")
        case .mono: apply("CIPhotoEffectMono")
        case .noir: apply("CIPhotoEffectNoir")
        case .tonal: apply("CIPhotoEffectTonal")
        case .comic: apply("CIComicEffect")
        case .pixel:
            let p = CIFilter.pixellate(); p.inputImage = img.clampedToExtent(); p.scale = Float(base.width / 90)
            img = (p.outputImage ?? img).cropped(to: base)
        }
        if v(.fade) > 0 {
            let k = CGFloat(v(.fade)) * 0.35
            img = img.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 1 - k, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 1 - k, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 1 - k, w: 0), "inputBiasVector": CIVector(x: k, y: k, z: k, w: 0)]).cropped(to: base)
        }
        if v(.bloom) > 0 { let f = CIFilter.bloom(); f.inputImage = img.clampedToExtent(); f.radius = Float(base.width / 80); f.intensity = v(.bloom); img = (f.outputImage ?? img).cropped(to: base) }
        if v(.grain) > 0, let noise = CIFilter.randomGenerator().outputImage {
            let k = CGFloat(v(.grain)) * 0.22
            let speck = noise.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0, y: 1, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 1, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 1, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: k)]).cropped(to: base)
            img = speck.composited(over: img).cropped(to: base)
        }
        if v(.vignette) > 0 { let f = CIFilter.vignette(); f.inputImage = img; f.intensity = v(.vignette) * 2; f.radius = 2; img = (f.outputImage ?? img).cropped(to: base) }

        if edit.background != .keep, let mask {
            var m = CIImage(cgImage: mask)
            m = m.transformed(by: CGAffineTransform(scaleX: base.width / m.extent.width, y: base.height / m.extent.height))
            let behind: CIImage
            switch edit.background {
            case .blur: behind = img.clampedToExtent().applyingGaussianBlur(sigma: base.width / 55).cropped(to: base)
            case .white: behind = CIImage(color: .white).cropped(to: base)
            case .black: behind = CIImage(color: .black).cropped(to: base)
            case .remove, .keep: behind = CIImage(color: .clear).cropped(to: base)
            }
            let b = CIFilter.blendWithMask(); b.inputImage = img; b.backgroundImage = behind; b.maskImage = m
            img = (b.outputImage ?? img).cropped(to: base)
        }

        for a in edit.effects { img = a.effect.apply(to: img, amount: a.amount) }

        func normalizeOrigin() { img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY)) }
        if edit.flipped { img = img.transformed(by: CGAffineTransform(scaleX: -1, y: 1)); normalizeOrigin() }
        let turns = ((edit.quarterTurns % 4) + 4) % 4
        if turns != 0 { img = img.oriented([.up, .right, .down, .left][turns]); normalizeOrigin() }
        if edit.straighten != 0 {
            // Rotate, then zoom in just enough that no empty corners show.
            let e = img.extent, a = CGFloat(edit.straighten) * .pi / 180
            let k = cos(abs(a)) + sin(abs(a)) * max(e.width / e.height, e.height / e.width)
            let t = CGAffineTransform(translationX: e.midX, y: e.midY).rotated(by: -a).scaledBy(x: k, y: k).translatedBy(x: -e.midX, y: -e.midY)
            img = img.transformed(by: t).cropped(to: e)
        }
        if applyCrop, edit.crop != CGRect(x: 0, y: 0, width: 1, height: 1) {
            let e = img.extent, c = edit.crop
            img = img.cropped(to: CGRect(x: c.minX * e.width, y: (1 - c.maxY) * e.height, width: c.width * e.width, height: c.height * e.height).integral)
            normalizeOrigin()
        }
        guard let flat = context.createCGImage(img, from: img.extent.integral) else { throw LuminaError.imageDecodeFailed }
        guard overlays, !edit.strokes.isEmpty || !edit.labels.isEmpty else { return flat }

        let W = CGFloat(flat.width), H = CGFloat(flat.height)
        guard let c = CGContext(data: nil, width: flat.width, height: flat.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw LuminaError.imageDecodeFailed }
        c.draw(flat, in: CGRect(x: 0, y: 0, width: W, height: H))
        c.setLineCap(.round); c.setLineJoin(.round)
        for s in edit.strokes {
            guard let first = s.points.first else { continue }
            c.setStrokeColor(s.ink.cg); c.setLineWidth(CGFloat(s.width) * W)
            c.move(to: CGPoint(x: first.x * W, y: (1 - first.y) * H))
            for p in s.points { c.addLine(to: CGPoint(x: p.x * W, y: (1 - p.y) * H)) }
            c.strokePath()
        }
        for l in edit.labels {
            let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, CGFloat(l.size) * W, nil)!
            let text = NSAttributedString(string: l.text, attributes: [.init(kCTFontAttributeName as String): font, .init(kCTForegroundColorAttributeName as String): l.ink.cg])
            let line = CTLineCreateWithAttributedString(text)
            let b = CTLineGetBoundsWithOptions(line, [])
            c.textPosition = CGPoint(x: l.position.x * W - b.width / 2, y: (1 - l.position.y) * H - b.height / 2 - b.minY)
            CTLineDraw(line, c)
        }
        guard let out = c.makeImage() else { throw LuminaError.imageDecodeFailed }
        return out
    }

    static func load(_ url: URL, maxPixel: Int) throws -> CGImage {
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: maxPixel]
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { throw LuminaError.imageDecodeFailed }
        return img
    }

    static func encode(_ image: CGImage, transparent: Bool) throws -> Data {
        let data = NSMutableData()
        let type = transparent ? UTType.png : UTType.jpeg
        guard let d = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { throw LuminaError.exportFailed("image encoder unavailable") }
        CGImageDestinationAddImage(d, image, [kCGImageDestinationLossyCompressionQuality: 0.93] as CFDictionary)
        guard CGImageDestinationFinalize(d) else { throw LuminaError.exportFailed("image encoding failed") }
        return data as Data
    }
}
