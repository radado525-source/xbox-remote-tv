import SwiftUI
import XboxRemoteCore

struct DashboardView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 42) {
                headerBar

                if let banner = viewModel.dashboardBannerMessage {
                    HStack(spacing: 16) {
                        Image(systemName: "info.circle.fill")
                            .font(.title2)
                            .foregroundStyle(XboxTheme.xboxNeonGreen)
                        Text(banner)
                            .font(.system(size: 22, weight: .medium))
                        Spacer()
                    }
                    .padding(24)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.white.opacity(0.08))
                    )
                }

                heroConsoleCard

                if viewModel.consoles.count > 1 {
                    consolePickerShelf
                }

                if !viewModel.recentTitles.isEmpty {
                    recentGamesShelf
                }

                statusSummaryGrid
            }
            .padding(.horizontal, 72)
            .padding(.vertical, 44)
        }
    }

    // MARK: - Top Bar

    private var headerBar: some View {
        HStack(spacing: 24) {
            HStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(XboxTheme.xboxGreen)
                        .frame(width: 58, height: 58)
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Xbox Remote TV")
                        .font(.system(size: 34, weight: .heavy, design: .rounded))
                    Text(viewModel.streamPhase.statusTitle)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(XboxTheme.xboxNeonGreen)
                }
            }

            Spacer()

            ControllerStatusPill(controllerManager: viewModel.controllerManager)

            if let profile = viewModel.userProfile {
                HStack(spacing: 14) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(XboxTheme.xboxNeonGreen)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.gamertag)
                            .font(.system(size: 22, weight: .bold))
                        Text("G \(profile.gamerscore)")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(XboxTheme.secondaryText)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 10)
                .background(Capsule().fill(Color.white.opacity(0.08)))
            }
        }
    }

    // MARK: - Hero Connect to Xbox Card

    private var heroConsoleCard: some View {
        HStack(spacing: 48) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    if let console = viewModel.selectedConsole {
                        powerBadge(for: console.powerState)
                        Text(console.friendlyModelName.uppercased())
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .tracking(1.6)
                            .foregroundStyle(XboxTheme.secondaryText)
                    } else {
                        Text("CONSOLE DISCOVERY")
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .tracking(1.6)
                            .foregroundStyle(XboxTheme.secondaryText)
                    }
                }

                Text(viewModel.selectedConsole?.deviceName ?? "Searching for Xbox Console…")
                    .font(.system(size: 48, weight: .heavy, design: .rounded))

                Text(consoleDescriptionText)
                    .font(.system(size: 23))
                    .foregroundStyle(XboxTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 24) {
                    Button {
                        viewModel.connectAndStream()
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "play.fill")
                            Text("Connect to Xbox")
                        }
                    }
                    .buttonStyle(XboxPrimaryButtonStyle(prominent: true))
                    .disabled(viewModel.selectedConsole == nil)

                    if let console = viewModel.selectedConsole, !console.powerState.isReadyToStream {
                        Button {
                            Task { await viewModel.wakeSelectedConsole() }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "power")
                                Text("Wake Console")
                            }
                        }
                        .buttonStyle(XboxPrimaryButtonStyle(prominent: false))
                    }

                    Button {
                        Task { await viewModel.refreshDashboard() }
                    } label: {
                        HStack(spacing: 10) {
                            if viewModel.isRefreshingDashboard {
                                ProgressView()
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                            Text("Refresh")
                        }
                    }
                    .buttonStyle(XboxPrimaryButtonStyle(prominent: false))
                }
                .padding(.top, 8)
            }

            Spacer()

            // Right Visual Console Telemetry Badge
            VStack(alignment: .trailing, spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [XboxTheme.xboxGreen.opacity(0.38), Color.black.opacity(0.55)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 340, height: 210)
                        .overlay(
                            RoundedRectangle(cornerRadius: 26, style: .continuous)
                                .stroke(XboxTheme.xboxNeonGreen.opacity(0.45), lineWidth: 1.5)
                        )

                    VStack(spacing: 12) {
                        Image(systemName: "tv.and.mediabox")
                            .font(.system(size: 56, weight: .semibold))
                            .foregroundStyle(XboxTheme.xboxNeonGreen)
                        Text("\(viewModel.qualitySettings.resolution.displayName)")
                            .font(.system(size: 23, weight: .bold))
                        Text("\(viewModel.qualitySettings.targetFPS) FPS • H.264 Hardware • Stereo")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(XboxTheme.secondaryText)
                    }
                }
            }
        }
        .padding(44)
        .background(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(XboxTheme.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .stroke(XboxTheme.cardBorder, lineWidth: 1.5)
        )
    }

    private var consoleDescriptionText: String {
        guard let console = viewModel.selectedConsole else {
            return "Make sure Remote features are enabled on your Xbox Series S and that you are signed into the same Xbox profile."
        }
        var details = "Server ID: \(console.serverId.prefix(12))… • Status: \(console.powerState.displayLabel)"
        if console.wirelessWarning {
            details += " • Console is on Wi-Fi (Ethernet recommended for lowest latency)"
        }
        return details
    }

    private func powerBadge(for state: ConsolePowerState) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(state.isReadyToStream ? XboxTheme.xboxNeonGreen : Color.yellow)
                .frame(width: 11, height: 11)
            Text(state.displayLabel)
                .font(.system(size: 18, weight: .bold))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(
            Capsule()
                .fill(state.isReadyToStream ? XboxTheme.xboxGreen.opacity(0.35) : Color.yellow.opacity(0.18))
        )
    }

    // MARK: - Multiple Consoles Selector

    private var consolePickerShelf: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Available Consoles")
                .font(.system(size: 28, weight: .bold, design: .rounded))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 24) {
                    ForEach(viewModel.consoles) { item in
                        Button {
                            viewModel.selectedConsoleId = item.serverId
                        } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(item.deviceName)
                                        .font(.system(size: 25, weight: .bold))
                                    Spacer()
                                    if viewModel.selectedConsole?.serverId == item.serverId {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(XboxTheme.xboxNeonGreen)
                                    }
                                }
                                Text("\(item.friendlyModelName) • \(item.powerState.displayLabel)")
                                    .font(.system(size: 19))
                                    .foregroundStyle(XboxTheme.secondaryText)
                            }
                            .padding(26)
                            .frame(width: 400, alignment: .leading)
                        }
                        .buttonStyle(XboxCardButtonStyle())
                    }
                }
                .padding(.vertical, 12)
            }
        }
    }

    // MARK: - Recently Played Games Shelf

    private var recentGamesShelf: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Recently Played on Xbox")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Spacer()
                Text("Select a game to connect immediately")
                    .font(.system(size: 20))
                    .foregroundStyle(XboxTheme.secondaryText)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 28) {
                    ForEach(viewModel.recentTitles) { game in
                        Button {
                            viewModel.connectAndStream()
                        } label: {
                            VStack(alignment: .leading, spacing: 14) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(Color.black.opacity(0.45))

                                    if let url = game.displayImageURL {
                                        AsyncImage(url: url) { phase in
                                            switch phase {
                                            case .success(let image):
                                                image
                                                    .resizable()
                                                    .scaledToFill()
                                            default:
                                                Image(systemName: "gamecontroller")
                                                    .font(.system(size: 40))
                                                    .foregroundStyle(XboxTheme.secondaryText)
                                            }
                                        }
                                    } else {
                                        Image(systemName: "gamecontroller")
                                            .font(.system(size: 40))
                                            .foregroundStyle(XboxTheme.secondaryText)
                                    }
                                }
                                .frame(width: 320, height: 180)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                                Text(game.name)
                                    .font(.system(size: 22, weight: .bold))
                                    .lineLimit(1)

                                if let cur = game.currentGamerscore, let total = game.maxGamerscore, total > 0 {
                                    Text("Gamerscore: \(cur) / \(total) G")
                                        .font(.system(size: 18, weight: .medium))
                                        .foregroundStyle(XboxTheme.secondaryText)
                                } else {
                                    Text("Installed / Recent Title")
                                        .font(.system(size: 18, weight: .medium))
                                        .foregroundStyle(XboxTheme.secondaryText)
                                }
                            }
                            .padding(18)
                            .frame(width: 356, alignment: .leading)
                        }
                        .buttonStyle(XboxCardButtonStyle())
                    }
                }
                .padding(.vertical, 16)
            }
        }
    }

    // MARK: - Bottom Summary Cards

    private var statusSummaryGrid: some View {
        HStack(spacing: 28) {
            summaryTile(
                icon: "sparkles.tv.fill",
                title: "Video Pipeline",
                value: "\(viewModel.qualitySettings.resolution.width)×\(viewModel.qualitySettings.resolution.height) @ \(viewModel.qualitySettings.targetFPS)fps",
                detail: "Max \(viewModel.qualitySettings.maxVideoBitrateKbps / 1000) Mbps • VideoToolbox Metal"
            )
            summaryTile(
                icon: "hifispeaker.2.fill",
                title: "Audio Output",
                value: viewModel.qualitySettings.stereoAudio ? "48 kHz Stereo Opus" : "Mono Opus",
                detail: "Direct AVAudioEngine HDMI Playout"
            )
            summaryTile(
                icon: "network",
                title: "Gateway Region",
                value: viewModel.credentials?.xHomeToken.defaultRegion?.name ?? "Auto",
                detail: viewModel.qualitySettings.autoReconnect ? "Auto-Reconnect Enabled" : "Manual Reconnect"
            )
        }
    }

    private func summaryTile(icon: String, title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(XboxTheme.xboxNeonGreen)
                Text(title)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(XboxTheme.secondaryText)
            }
            Text(value)
                .font(.system(size: 26, weight: .bold, design: .rounded))
            Text(detail)
                .font(.system(size: 18))
                .foregroundStyle(XboxTheme.secondaryText)
        }
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(XboxTheme.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(XboxTheme.cardBorder, lineWidth: 1)
        )
    }
}
