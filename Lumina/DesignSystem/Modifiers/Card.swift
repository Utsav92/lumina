import SwiftUI

private struct CardModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
        content
            .background(reduceTransparency ? AnyShapeStyle(.background) : AnyShapeStyle(.regularMaterial), in: shape)
            .overlay(shape.strokeBorder(.primary.opacity(contrast == .increased ? 0.45 : 0.06)))
            .shadow(color: .black.opacity(0.07), radius: 12, y: 5)
    }
}

extension View {
    func luminaCard() -> some View { modifier(CardModifier()) }

    /// Liquid Glass, with an opaque fallback when Reduce Transparency is on.
    func luminaGlass() -> some View { modifier(GlassModifier()) }
}

private struct GlassModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    func body(content: Content) -> some View {
        if reduceTransparency { content.background(.background, in: Capsule()) }
        else { content.glassEffect(.regular.interactive(), in: Capsule()) }
    }
}
