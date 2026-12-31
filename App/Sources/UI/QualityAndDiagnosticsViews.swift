import SwiftUI
import XboxRemoteCore

struct QualitySettingsView: View {
    @ObservedObject var viewModel: AppViewModel

    private let bitrateChoicesKbps = [6_000, 10_000, 12_000, 15_000, 18_000, 20_000]
    private let pollRateChoicesHz = [60, 125, 250]
    private let deadzoneChoices: [Float] = [0.04, 0.08, 0.12, 0.18]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 34) {
                Text("Streaming Quality & Latency")
                    .font(.system(size: 42, weight: .heavy, design: .rounded))

                // Video Section
                settingsCard(title: "Video & Hardware Decoder") {
                    Picker("Target Resolution", selection: $viewModel.qualitySettings.resolution) {
                        ForEach(StreamResolutionPreset.allCases) { preset in
                            Text(preset.displayName).tag(preset)
                        }
                    }

                    Picker("Maximum Video Bitrate", selection: $viewModel.qualitySettings.maxVideoBitrateKbps) {
                        ForEach(bitrateChoicesKbps, id: \.self) { kbps in
                            Text("\(kbps / 1000) Mbps").tag(kbps)
                        }
                    }

                    Picker("H.264 Hardware Profile", selection: $viewModel.qualitySettings.h264Profile) {
                        ForEach(H264ProfilePreference.allCases) { profile in
                            Text(profile.displayName).tag(profile)
                        }
                    }

                    Toggle("Automatic Bitrate Adaptation on Packet Loss", isOn: $viewModel.qualitySettings.automaticBitrate)
                    Toggle("Show Network Statistics Overlay by Default", isOn: $viewModel.qualitySettings.showStatsOverlay)
                }

                // Audio & Controller Section
                settingsCard(title: "Audio & Xbox Wireless Controller") {
                    Toggle("Stereo 48 kHz Audio (Disable VoIP Mono Ducking)", isOn: $viewModel.qualitySettings.stereoAudio)

                    Picker("Controller Polling Frequency", selection: $viewModel.qualitySettings.controllerPollingHz) {
                        ForEach(pollRateChoicesHz, id: \.self) { hz in
                            Text("\(hz) Hz (\(String(format: "%.1f", 1000.0 / Double(hz))) ms)").tag(hz)
                        }
                    }

                    Picker("Thumbstick Radial Deadzone", selection: $viewModel.qualitySettings.stickDeadzone) {
                        ForEach(deadzoneChoices, id: \.self) { dz in
                            Text("\(Int((dz * 100).rounded()))%").tag(dz)
                        }
                    }

                    Toggle("Xbox Controller Rumble / Haptics", isOn: $viewModel.qualitySettings.enableHaptics)
                }
            }
            .padding(.horizontal, 80)
            .padding(.vertical, 48)
        }
    }

    private func settingsCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(title)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(XboxTheme.xboxNeonGreen)

            content()
                .font(.system(size: 23, weight: .medium))
        }
        .padding(36)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(XboxTheme.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(XboxTheme.cardBorder, lineWidth: 1)
        )
    }
}

struct NetworkDiagnosticsView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 32) {
                HStack {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Network Diagnostics")
                            .font(.system(size: 42, weight: .heavy, design: .rounded))
                        Text("Verify reachability and TLS latency from Apple TV 4K to Xbox Remote Play gateways.")
                            .font(.system(size: 22))
                            .foregroundStyle(XboxTheme.secondaryText)
                    }
                    Spacer()
                    Button {
                        Task { await viewModel.runNetworkDiagnostics() }
                    } label: {
                        HStack(spacing: 12) {
                            if viewModel.isRunningDiagnostics {
                                ProgressView()
                            } else {
                                Image(systemName: "bolt.horizontal.fill")
                            }
                            Text("Run Diagnostics")
                        }
                    }
                    .buttonStyle(XboxPrimaryButtonStyle(prominent: true))
                    .disabled(viewModel.isRunningDiagnostics)
                }

                if viewModel.diagnosticResults.isEmpty && !viewModel.isRunningDiagnostics {
                    Text("Select 'Run Diagnostics' to test your Apple TV's connection to Xbox Live and your regional streaming gateway.")
                        .font(.system(size: 23))
                        .foregroundStyle(XboxTheme.secondaryText)
                        .padding(36)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 22).fill(XboxTheme.cardSurface))
                } else {
                    VStack(spacing: 18) {
                        ForEach(viewModel.diagnosticResults) { item in
                            HStack(spacing: 20) {
                                Image(systemName: item.reachable ? "checkmark.seal.fill" : "xmark.octagon.fill")
                                    .font(.system(size: 28))
                                    .foregroundStyle(item.reachable ? XboxTheme.xboxNeonGreen : Color.red)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.name)
                                        .font(.system(size: 24, weight: .bold))
                                    Text(item.host)
                                        .font(.system(size: 18, design: .monospaced))
                                        .foregroundStyle(XboxTheme.secondaryText)
                                }

                                Spacer()

                                Text(item.statusDescription)
                                    .font(.system(size: 21, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(item.reachable ? Color.white : Color.red)
                            }
                            .padding(24)
                            .background(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .fill(XboxTheme.cardSurface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .stroke(XboxTheme.cardBorder, lineWidth: 1)
                            )
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Home Network Recommendations for Lowest Latency")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(XboxTheme.xboxNeonGreen)
                    Text("• Connect your Xbox Series S and Apple TV 4K via Gigabit Ethernet (or 5 GHz Wi-Fi on the same local subnet) so WebRTC ICE nominates a direct LAN host candidate (< 2 ms network RTT).")
                    Text("• Enable Instant-On (Sleep) power mode and 'Enable remote features' on your Xbox Series S so Apple TV can wake the console remotely.")
                    Text("• Enable Game Mode on your 4K TV HDMI input to bypass TV motion interpolation lag.")
                }
                .font(.system(size: 20))
                .foregroundStyle(XboxTheme.secondaryText)
                .padding(32)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 22).fill(XboxTheme.cardSurface))
            }
            .padding(.horizontal, 80)
            .padding(.vertical, 48)
        }
        .task {
            if viewModel.diagnosticResults.isEmpty {
                await viewModel.runNetworkDiagnostics()
            }
        }
    }
}

struct AccountSettingsView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var confirmSignOut = false

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 32) {
                Text("Settings & Account")
                    .font(.system(size: 42, weight: .heavy, design: .rounded))

                VStack(alignment: .leading, spacing: 18) {
                    Text("Signed-In Xbox Profile")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(XboxTheme.xboxNeonGreen)

                    HStack(spacing: 24) {
                        Image(systemName: "person.crop.circle.badge.checkmark")
                            .font(.system(size: 54))
                            .foregroundStyle(XboxTheme.xboxNeonGreen)

                        VStack(alignment: .leading, spacing: 6) {
                            Text(viewModel.userProfile?.gamertag ?? viewModel.credentials?.webToken.gamertag ?? "Xbox Live Account")
                                .font(.system(size: 30, weight: .bold))
                            Text("Market: \(viewModel.credentials?.xHomeToken.market ?? "Default") • Gateway: \(viewModel.credentials?.xHomeToken.defaultRegion?.name ?? "Auto")")
                                .font(.system(size: 20))
                                .foregroundStyle(XboxTheme.secondaryText)
                            Text("Authentication tokens stored encrypted in tvOS Keychain")
                                .font(.system(size: 18))
                                .foregroundStyle(XboxTheme.secondaryText)
                        }

                        Spacer()

                        Button("Sign Out") {
                            confirmSignOut = true
                        }
                        .buttonStyle(XboxPrimaryButtonStyle(prominent: false))
                    }
                }
                .padding(36)
                .background(RoundedRectangle(cornerRadius: 26).fill(XboxTheme.cardSurface))
                .overlay(RoundedRectangle(cornerRadius: 26).stroke(XboxTheme.cardBorder, lineWidth: 1))

                VStack(alignment: .leading, spacing: 22) {
                    Text("Connection Recovery & Transport")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(XboxTheme.xboxNeonGreen)

                    Toggle("Automatic Reconnection on Network Interruption", isOn: $viewModel.qualitySettings.autoReconnect)
                        .font(.system(size: 23, weight: .medium))

                    Toggle("Prefer IPv6 ICE Candidates Over IPv4 LAN", isOn: $viewModel.qualitySettings.preferIPv6)
                        .font(.system(size: 23, weight: .medium))

                    Button("Rescan Bluetooth Controllers") {
                        viewModel.controllerManager.refreshControllers()
                    }
                    .buttonStyle(XboxPrimaryButtonStyle(prominent: false))
                }
                .padding(36)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 26).fill(XboxTheme.cardSurface))
                .overlay(RoundedRectangle(cornerRadius: 26).stroke(XboxTheme.cardBorder, lineWidth: 1))
            }
            .padding(.horizontal, 80)
            .padding(.vertical, 48)
        }
        .alert("Sign Out of Xbox Remote TV?", isPresented: $confirmSignOut) {
            Button("Sign Out & Clear Keychain", role: .destructive) {
                viewModel.signOut()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes all saved Microsoft and Xbox tokens from your Apple TV Keychain.")
        }
    }
}
