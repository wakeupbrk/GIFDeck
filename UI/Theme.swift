import SwiftUI

enum Theme {
    static let accent = Color.accentColor
    static let secondaryText = Color.secondary
    static let gridGap: CGFloat = 6
    static let contentInset: CGFloat = 12
    static let controlGap: CGFloat = 8
    static let controlHeight: CGFloat = 44
    static let previewRadius: CGFloat = 16
    static let previewSurface = Color(uiColor: .tertiarySystemFill)
    static let controlSurface = Color(uiColor: .secondarySystemBackground)
    static let mediaBadgeSurface = Color.black.opacity(0.72)
    static let mediaBadgeText = Color.white
    static let minimumGIFWidth: CGFloat = 78
    static let titleFont = Font.headline.weight(.semibold)
    static let pressedScale: CGFloat = 0.96
    static let pressAnimation = Animation.easeOut(duration: 0.16)
}

/// Glass belongs to controls; the media canvas stays transparent to Messages.
struct LibraryControlSurface: ViewModifier {
    var circular = false
    var interactive = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: circular ? Theme.controlHeight / 2 : 24)
        if reduceTransparency || contrast == .increased {
            content.background(Theme.controlSurface, in: shape)
        } else if #available(iOS 26.0, *) {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            content.background(.thinMaterial, in: shape)
        }
    }
}

struct LibraryChrome<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: Theme.controlGap) { content() }
        } else {
            content()
        }
    }
}

struct LibraryTileStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? Theme.pressedScale : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(reduceMotion ? nil : Theme.pressAnimation, value: configuration.isPressed)
    }
}
