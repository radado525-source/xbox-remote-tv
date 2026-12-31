import SwiftUI
import XboxRemoteCore

struct AuthSignInView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        HStack(spacing: 72) {
            // Left Hero Branding Column
            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 18) {
                    ZStack {
                        Circle()
                            .fill(XboxTheme.xboxGreen)
                            .frame(width: 74, height: 74)
                        Image(systemName: "gamecontroller.fill")
                            .font(.system(size: 36, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("XBOX REMOTE TV")
                            .font(.system(size: 20, weight: .heavy, design: .rounded))
                            .tracking(2.5)
                            .foregroundStyle(XboxTheme.xboxNeonGreen)
                        Text("Apple TV 4K Edition")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(XboxTheme.secondaryText)
                    }
                }

                Text("Stream Your Xbox Series S\nin 1080p 60 FPS")
                    .font(.system(size: 52, weight: .heavy, design: .rounded))
                    .lineSpacing(6)

                Text("Sign in securely using Microsoft's official Device Code flow on your phone or computer. Your password is never entered on Apple TV, and tokens are stored encrypted in the tvOS Keychain.")
                    .font(.system(size: 25))
                    .foregroundStyle(XboxTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                ControllerStatusPill(controllerManager: viewModel.controllerManager)
                    .padding(.top, 8)
            }
            .frame(maxWidth: 780, alignment: .leading)

            // Right Action / Device Code Card
            VStack(spacing: 28) {
                if let code = viewModel.activeDeviceCode {
                    Text("Scan or Visit on Phone / PC")
                        .font(.system(size: 28, weight: .bold, design: .rounded))

                    Text(code.verificationURI)
                        .font(.system(size: 30, weight: .semibold, design: .monospaced))
                        .foregroundStyle(XboxTheme.xboxNeonGreen)

                    if let qr = QRCodeImageBuilder.makeImage(from: code.verificationURI) {
                        Image(uiImage: qr)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 210, height: 210)
                            .padding(16)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }

                    VStack(spacing: 8) {
                        Text("ENTER CODE")
                            .font(.system(size: 17, weight: .bold))
                            .tracking(2)
                            .foregroundStyle(XboxTheme.secondaryText)

                        Text(code.userCode)
                            .font(.system(size: 54, weight: .black, design: .monospaced))
                            .tracking(6)
                            .padding(.horizontal, 32)
                            .padding(.vertical, 14)
                            .background(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(Color.black.opacity(0.45))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(XboxTheme.xboxNeonGreen.opacity(0.7), lineWidth: 2)
                            )
                    }

                    HStack(spacing: 14) {
                        ProgressView()
                        Text("Waiting for Microsoft approval…")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(XboxTheme.secondaryText)
                    }

                    HStack(spacing: 20) {
                        Button("New Code") {
                            viewModel.beginDeviceCodeSignIn()
                        }
                        .buttonStyle(XboxPrimaryButtonStyle(prominent: false))

                        Button("Cancel") {
                            viewModel.cancelDeviceCodeSignIn()
                        }
                        .buttonStyle(XboxPrimaryButtonStyle(prominent: false))
                    }
                } else {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(XboxTheme.xboxNeonGreen)

                    Text("Microsoft Account Sign-In")
                        .font(.system(size: 34, weight: .bold, design: .rounded))

                    if let error = viewModel.authErrorMessage {
                        Text(error)
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(Color.red.opacity(0.95))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                    } else {
                        Text("Generate a one-time pairing code to link your Xbox Live profile and discover your Xbox Series S console.")
                            .font(.system(size: 23))
                            .foregroundStyle(XboxTheme.secondaryText)
                            .multilineTextAlignment(.center)
                    }

                    if viewModel.isPollingDeviceCode {
                        ProgressView("Contacting Microsoft…")
                            .padding(.vertical, 16)
                    } else {
                        Button {
                            viewModel.beginDeviceCodeSignIn()
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "person.badge.key.fill")
                                Text("Sign In with Microsoft")
                            }
                        }
                        .buttonStyle(XboxPrimaryButtonStyle(prominent: true))
                    }
                }
            }
            .padding(44)
            .frame(width: 680)
            .background(
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(XboxTheme.cardSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .stroke(XboxTheme.cardBorder, lineWidth: 1.5)
            )
        }
        .padding(80)
    }
}

struct ControllerStatusPill: View {
    @ObservedObject var controllerManager: GameControllerManager

    var body: some View {
        HStack(spacing: 14) {
            Circle()
                .fill(controllerManager.connectedControllersCount > 0 ? XboxTheme.xboxNeonGreen : Color.orange)
                .frame(width: 14, height: 14)

            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 22, weight: .semibold))

            if let name = controllerManager.connectedControllerName {
                Text("\(name) Connected")
                    .font(.system(size: 21, weight: .semibold))
            } else {
                Text("No Xbox Controller Paired (Pair in Apple TV Bluetooth Settings)")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(XboxTheme.secondaryText)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(
            Capsule()
                .fill(Color.white.opacity(0.08))
        )
    }
}
