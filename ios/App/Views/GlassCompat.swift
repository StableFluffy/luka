import SwiftUI

/// Liquid Glass on iOS 26, system materials before that. The same shape as the Mac app's
/// `LukaGlass` (Sources/Luka/Views/GlassCompat.swift), so controls look alike on both.
struct LukaGlass {
    var tintColor: Color?
    var isInteractive = false

    static let regular = LukaGlass()

    func tint(_ color: Color?) -> LukaGlass {
        var g = self
        g.tintColor = color
        return g
    }

    func interactive() -> LukaGlass {
        var g = self
        g.isInteractive = true
        return g
    }

    @available(iOS 26, *)
    var glass: Glass {
        var g: Glass = .regular
        if let tintColor { g = g.tint(tintColor) }
        return isInteractive ? g.interactive() : g
    }
}

private struct GlassModifier<S: Shape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let style: LukaGlass
    let shape: S

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(style.glass, in: shape)
        } else {
            content.background {
                ZStack {
                    shape.fill(.regularMaterial)
                    if let tint = style.tintColor { shape.fill(tint.opacity(style.isInteractive ? 0.92 : 0.6)) }
                    shape.stroke(.white.opacity(colorScheme == .dark ? 0.14 : 0.5), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
            }
        }
    }
}

private struct GlassIDModifier: ViewModifier {
    let id: String
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffectID(id, in: namespace)
        } else {
            content
        }
    }
}

extension View {
    func lukaGlass<S: Shape>(_ style: LukaGlass = .regular, in shape: S) -> some View {
        modifier(GlassModifier(style: style, shape: shape))
    }

    func lukaGlassID(_ id: String, in namespace: Namespace.ID) -> some View {
        modifier(GlassIDModifier(id: id, namespace: namespace))
    }
}

/// Groups glass shapes so they morph together on iOS 26; a plain container otherwise.
struct LukaGlassContainer<Content: View>: View {
    var spacing: CGFloat?
    @ViewBuilder var content: Content

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}
