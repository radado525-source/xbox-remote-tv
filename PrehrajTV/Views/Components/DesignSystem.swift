import SwiftUI

enum TVDesign {
    static let obsidianBase = Color(red: 5.0 / 255.0, green: 5.0 / 255.0, blue: 8.0 / 255.0)
    static let surfaceElevated = Color(red: 16.0 / 255.0, green: 17.0 / 255.0, blue: 24.0 / 255.0)
    static let specularBorder = Color.white.opacity(0.08)
    static let focusedBorder = Color.white.opacity(0.32)
    static let vipGold = Color(red: 1.0, green: 0.78, blue: 0.28)
    static let accentCyan = Color(red: 0.36, green: 0.78, blue: 1.0)

    static let horizontalSafeMargin: CGFloat = 90
    static let verticalSafeMargin: CGFloat = 60
    static let cardCornerRadius: CGFloat = 20
}

// MARK: - Dynamic Ambient Mesh / Radial Backlight

struct DynamicAmbientBackground: View {
    let accentColor: Color

    var body: some View {
        ZStack {
            TVDesign.obsidianBase
                .ignoresSafeArea()

            RadialGradient(
                gradient: Gradient(colors: [
                    accentColor.opacity(0.34),
                    accentColor.opacity(0.12),
                    Color.clear
                ]),
                center: .topTrailing,
                startRadius: 60,
                endRadius: 1100
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.8), value: accentColor)

            RadialGradient(
                gradient: Gradient(colors: [
                    accentColor.opacity(0.22),
                    Color.indigo.opacity(0.08),
                    Color.clear
                ]),
                center: .bottomLeading,
                startRadius: 40,
                endRadius: 950
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.8), value: accentColor)
        }
    }
}

// MARK: - Liquid Glass Surface Modifier

struct GlassSurfaceModifier: ViewModifier {
    var cornerRadius: CGFloat = 20
    var borderOpacity: Double = 0.08

    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(borderOpacity), lineWidth: 1.2)
            )
    }
}

extension View {
    func glassSurface(cornerRadius: CGFloat = 20, borderOpacity: Double = 0.08) -> some View {
        modifier(GlassSurfaceModifier(cornerRadius: cornerRadius, borderOpacity: borderOpacity))
    }
}

// MARK: - tvOS Focus Engine Card Style (1.06x Scale + Parallax Tilt + Ambient Glow)

struct TVFocusCardButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = TVDesign.cardCornerRadius
    var glowColor: Color = .white

    func makeBody(configuration: Configuration) -> some View {
        TVFocusCardButtonBody(
            configuration: configuration,
            cornerRadius: cornerRadius,
            glowColor: glowColor
        )
    }
}

private struct TVFocusCardButtonBody: View {
    @Environment(\.isFocused) private var isFocused
    let configuration: ButtonStyle.Configuration
    let cornerRadius: CGFloat
    let glowColor: Color

    var body: some View {
        configuration.label
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isFocused ? TVDesign.focusedBorder : TVDesign.specularBorder,
                        lineWidth: isFocused ? 2.5 : 1.0
                    )
            )
            .scaleEffect(configuration.isPressed ? 0.98 : (isFocused ? 1.06 : 1.0))
            .rotation3DEffect(
                .degrees(isFocused ? 2.2 : 0),
                axis: (x: -0.35, y: 0.45, z: 0),
                perspective: 0.6
            )
            .shadow(
                color: isFocused ? glowColor.opacity(0.32) : Color.black.opacity(0.45),
                radius: isFocused ? 28 : 12,
                x: 0,
                y: isFocused ? 14 : 6
            )
            .animation(.spring(response: 0.28, dampingFraction: 0.78), value: isFocused)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

// MARK: - Glass Pill Action Button Style

struct GlassActionButtonStyle: ButtonStyle {
    var isPrimary: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        GlassActionButtonBody(configuration: configuration, isPrimary: isPrimary)
    }
}

private struct GlassActionButtonBody: View {
    @Environment(\.isFocused) private var isFocused
    let configuration: ButtonStyle.Configuration
    let isPrimary: Bool

    var body: some View {
        configuration.label
            .font(.system(size: 26, weight: .semibold))
            .foregroundStyle(isPrimary && isFocused ? Color.black : (isPrimary ? Color.black : Color.white))
            .padding(.horizontal, 34)
            .padding(.vertical, 18)
            .background {
                if isPrimary {
                    Capsule(style: .continuous)
                        .fill(isFocused ? Color.white : Color.white.opacity(0.9))
                } else {
                    Capsule(style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay(
                            Capsule(style: .continuous)
                                .fill(isFocused ? Color.white.opacity(0.22) : Color.clear)
                        )
                }
            }
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        isFocused ? Color.white.opacity(0.55) : TVDesign.specularBorder,
                        lineWidth: isFocused ? 2 : 1
                    )
            )
            .scaleEffect(configuration.isPressed ? 0.96 : (isFocused ? 1.05 : 1.0))
            .shadow(color: isFocused ? Color.white.opacity(0.22) : .clear, radius: 18, y: 8)
            .animation(.spring(response: 0.25, dampingFraction: 0.78), value: isFocused)
    }
}

// MARK: - Shimmer Skeleton Loader

struct ShimmerPlaceholder: View {
    @State private var phase: CGFloat = -1.0
    var cornerRadius: CGFloat = TVDesign.cardCornerRadius

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.white.opacity(0.06))
            .overlay {
                GeometryReader { proxy in
                    LinearGradient(
                        colors: [.clear, Color.white.opacity(0.14), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: proxy.size.width * 0.65)
                    .offset(x: phase * proxy.size.width * 1.4)
                }
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
            .onAppear {
                withAnimation(.linear(duration: 1.45).repeatForever(autoreverses: false)) {
                    phase = 1.4
                }
            }
    }
}

// MARK: - Slovak Retry Error Banner

struct SlovakRetryStateView: View {
    let title: String
    let message: String
    let retryAction: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 64, weight: .light))
                .foregroundStyle(.white.opacity(0.75))

            Text(title)
                .font(.system(size: 36, weight: .bold))
                .foregroundStyle(.white)

            Text(message)
                .font(.system(size: 24))
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 720)

            Button(action: retryAction) {
                Label("Skúsiť znova", systemImage: "arrow.clockwise")
            }
            .buttonStyle(GlassActionButtonStyle(isPrimary: true))
            .padding(.top, 8)
        }
        .padding(48)
        .glassSurface(cornerRadius: 28)
    }
}
