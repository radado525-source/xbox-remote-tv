import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

public enum XboxTheme {
    public static let xboxGreen = Color(red: 0.063, green: 0.486, blue: 0.063)      // #107C10
    public static let xboxNeonGreen = Color(red: 0.165, green: 0.788, blue: 0.298)  // #2AC94C
    public static let backgroundTop = Color(red: 0.043, green: 0.059, blue: 0.075)  // #0B0F13
    public static let backgroundBottom = Color(red: 0.067, green: 0.102, blue: 0.086)
    public static let cardSurface = Color.white.opacity(0.065)
    public static let cardSurfaceElevated = Color.white.opacity(0.10)
    public static let cardBorder = Color.white.opacity(0.12)
    public static let secondaryText = Color.white.opacity(0.68)

    public static var backgroundGradient: LinearGradient {
        LinearGradient(
            colors: [backgroundTop, backgroundBottom, Color.black],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

public struct XboxPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused
    public var prominent: Bool

    public init(prominent: Bool = true) {
        self.prominent = prominent
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 27, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 36)
            .padding(.vertical, 20)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(
                        prominent
                            ? LinearGradient(
                                colors: isFocused
                                    ? [XboxTheme.xboxNeonGreen, XboxTheme.xboxGreen]
                                    : [XboxTheme.xboxGreen, XboxTheme.xboxGreen.opacity(0.82)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            : LinearGradient(
                                colors: [
                                    Color.white.opacity(isFocused ? 0.22 : 0.10),
                                    Color.white.opacity(isFocused ? 0.16 : 0.07)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(
                        isFocused ? Color.white : Color.white.opacity(0.16),
                        lineWidth: isFocused ? 3.5 : 1
                    )
            )
            .shadow(
                color: isFocused ? XboxTheme.xboxNeonGreen.opacity(0.55) : Color.black.opacity(0.35),
                radius: isFocused ? 24 : 8,
                x: 0,
                y: isFocused ? 10 : 4
            )
            .scaleEffect(configuration.isPressed ? 0.97 : (isFocused ? 1.045 : 1.0))
            .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isFocused)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

public struct XboxCardButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(isFocused ? XboxTheme.cardSurfaceElevated : XboxTheme.cardSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(
                        isFocused ? XboxTheme.xboxNeonGreen : XboxTheme.cardBorder,
                        lineWidth: isFocused ? 3.5 : 1
                    )
            )
            .shadow(
                color: isFocused ? XboxTheme.xboxNeonGreen.opacity(0.40) : Color.black.opacity(0.30),
                radius: isFocused ? 22 : 8,
                x: 0,
                y: isFocused ? 10 : 4
            )
            .scaleEffect(configuration.isPressed ? 0.98 : (isFocused ? 1.035 : 1.0))
            .animation(.spring(response: 0.24, dampingFraction: 0.8), value: isFocused)
    }
}

public enum QRCodeImageBuilder {
    public static func makeImage(from string: String) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"

        guard let outputImage = filter.outputImage else { return nil }
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
