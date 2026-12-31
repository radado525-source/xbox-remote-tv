import SwiftUI

struct VideoPlayerScreen: View {
    @Environment(AppContainer.self) private var container
    let context: PlayerLaunchContext
    let onDismiss: () -> Void

    @State private var viewModel: PlayerViewModel?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let vm = viewModel {
                playerContent(vm: vm)
            } else {
                ProgressView("Pripravujem stream…")
                    .font(.system(size: 28))
                    .tint(.white)
            }
        }
        .onAppear {
            if viewModel == nil {
                viewModel = PlayerViewModel(
                    context: context,
                    prehrajTo: container.prehrajToService,
                    persistence: container.persistence,
                    engineFactory: container.engineFactory
                )
            }
        }
        .onDisappear {
            viewModel?.teardown()
        }
    }

    private func playerContent(vm: PlayerViewModel) -> some View {
        ZStack {
            // Live Video Surface (AVPlayer or KSPlayer/VLCKit)
            vm.engine.makeVideoView()
                .ignoresSafeArea()

            // External Subtitle Overlay (with live ms sync offset & user styling)
            if let subtitleText = vm.activeSubtitleText, !subtitleText.isEmpty {
                VStack {
                    Spacer()
                    Text(subtitleText)
                        .font(.system(size: vm.subtitleStyle.fontSize, weight: .semibold))
                        .foregroundStyle(vm.subtitleStyle.color.swiftUIColor)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.black.opacity(vm.subtitleStyle.backgroundOpacity))
                        )
                        .padding(.bottom, vm.isOSDVisible ? 220 : 76)
                }
                .allowsHitTesting(false)
            }

            // Buffering or Mirror Switching Indicator
            if vm.isBuffering || vm.isSwitchingMirror || vm.isLoadingNextEpisode {
                VStack(spacing: 16) {
                    ProgressView()
                        .scaleEffect(1.6)
                        .tint(.white)
                    if vm.isSwitchingMirror {
                        Text("Prepínam zdroj…")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(.white)
                    } else if vm.isLoadingNextEpisode {
                        Text("Načítavam ďalšiu epizódu…")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .padding(32)
                .glassSurface(cornerRadius: 24)
            }

            // Optional Minimal Stats for Nerds HUD
            if vm.showStatsOverlay {
                VStack {
                    HStack {
                        statsForNerdsHUD(vm: vm)
                        Spacer()
                    }
                    Spacer()
                }
                .padding(.top, vm.isOSDVisible ? 150 : 48)
                .padding(.leading, 64)
                .allowsHitTesting(false)
            }

            // Floating Skip Intro Button
            if vm.shouldShowSkipIntro {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button {
                            vm.skipIntro()
                        } label: {
                            Label("Preskočiť intro", systemImage: "forward.end.fill")
                        }
                        .buttonStyle(GlassActionButtonStyle(isPrimary: true))
                        .padding(.trailing, 80)
                        .padding(.bottom, vm.isOSDVisible ? 230 : 90)
                    }
                }
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }

            // Up Next Episode Countdown Overlay
            if vm.showUpNextOverlay, let nextEp = vm.nextEpisode {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        upNextCard(vm: vm, nextEpisode: nextEp)
                            .padding(.trailing, 80)
                            .padding(.bottom, 90)
                    }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // Auto-hiding Glassmorphic OSD
            if vm.isOSDVisible && !vm.isDrawerOpen {
                osdOverlay(vm: vm)
                    .transition(.opacity)
            }

            // Quick Settings Drawer (Mirror Switcher, Audio & Subtitles, Aspect/Speed, Stats)
            if vm.isDrawerOpen {
                quickSettingsDrawer(vm: vm)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // Error Banner
            if let error = vm.errorMessage {
                VStack {
                    Spacer()
                    HStack(spacing: 16) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(TVDesign.vipGold)
                        Text(error)
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.white)
                        Button("Prepnúť zdroj") {
                            vm.openDrawer(tab: .mirrors)
                        }
                        .buttonStyle(GlassActionButtonStyle(isPrimary: true))
                    }
                    .padding(26)
                    .glassSurface(cornerRadius: 22)
                    .padding(.bottom, 240)
                }
            }
        }
        .onPlayPauseCommand {
            vm.togglePlayPause()
        }
        .onMoveCommand { direction in
            guard !vm.isDrawerOpen else { return }
            switch direction {
            case .left:
                if !vm.isOSDVisible { vm.seek(by: -15) } else { vm.revealOSD() }
            case .right:
                if !vm.isOSDVisible { vm.seek(by: 15) } else { vm.revealOSD() }
            case .down:
                if !vm.isOSDVisible {
                    vm.openDrawer(tab: .mirrors)
                }
            case .up:
                vm.revealOSD()
            @unknown default:
                vm.revealOSD()
            }
        }
        .onExitCommand {
            if vm.isDrawerOpen {
                vm.closeDrawer()
            } else if vm.showUpNextOverlay {
                vm.cancelUpNext()
            } else if vm.isOSDVisible {
                withAnimation(.easeOut(duration: 0.2)) {
                    vm.isOSDVisible = false
                }
            } else {
                vm.teardown()
                onDismiss()
            }
        }
    }

    // MARK: - Glassmorphic OSD

    private func osdOverlay(vm: PlayerViewModel) -> some View {
        VStack {
            // Top Info Bar
            HStack(alignment: .center, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(vm.context.title)
                        .font(.system(size: 36, weight: .heavy))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    HStack(spacing: 12) {
                        if let sub = vm.context.subtitle {
                            Text(sub)
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(.white.opacity(0.8))
                        }

                        if vm.currentStream.isVIPResolved {
                            Text("VIP")
                                .font(.system(size: 16, weight: .heavy))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(TVDesign.vipGold))
                        }

                        Text(vm.currentMirror.resolution.badgeText)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.white.opacity(0.18)))

                        Text(vm.engine.engineDisplayName)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text(vm.currentClockText)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(vm.estimatedEndTimeText)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                }
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 24)
            .glassSurface(cornerRadius: 24)
            .padding(.horizontal, 64)
            .padding(.top, 44)

            Spacer()

            // Bottom Scrubbable Timeline & Controls
            VStack(spacing: 20) {
                // Scrubbing Preview Bubble
                if vm.isScrubbing {
                    Text(formatTime(vm.scrubPreviewTime))
                        .font(.system(size: 24, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .glassSurface(cornerRadius: 16)
                }

                // Timeline Bar with Chapter Markers
                VStack(spacing: 10) {
                    GeometryReader { geo in
                        let progress = vm.duration > 0 ? min(max(vm.currentTime / vm.duration, 0), 1) : 0
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.white.opacity(0.24))
                                .frame(height: 10)

                            Capsule()
                                .fill(TVDesign.accentCyan)
                                .frame(width: geo.size.width * progress, height: 10)

                            // Chapter Markers
                            ForEach(vm.chapters) { chapter in
                                if vm.duration > 0 {
                                    let xPos = geo.size.width * (chapter.startTime / vm.duration)
                                    Circle()
                                        .fill(Color.white.opacity(0.85))
                                        .frame(width: 8, height: 8)
                                        .offset(x: xPos - 4)
                                }
                            }
                        }
                    }
                    .frame(height: 12)

                    HStack {
                        Text(formatTime(vm.currentTime))
                        Spacer()
                        Text("-\(formatTime(max(0, vm.duration - vm.currentTime)))")
                    }
                    .font(.system(size: 20, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.82))
                }

                // Transport & Drawer Buttons
                HStack(spacing: 20) {
                    Button { vm.seek(by: -15) } label: {
                        Label("-15 s", systemImage: "gobackward.15")
                    }
                    .buttonStyle(GlassActionButtonStyle(isPrimary: false))

                    Button { vm.togglePlayPause() } label: {
                        Label(
                            vm.isPlaying ? "Pozastaviť" : "Prehrať",
                            systemImage: vm.isPlaying ? "pause.fill" : "play.fill"
                        )
                    }
                    .buttonStyle(GlassActionButtonStyle(isPrimary: true))

                    Button { vm.seek(by: 15) } label: {
                        Label("+15 s", systemImage: "goforward.15")
                    }
                    .buttonStyle(GlassActionButtonStyle(isPrimary: false))

                    Spacer()

                    Button { vm.openDrawer(tab: .mirrors) } label: {
                        Label("Zdroj", systemImage: "server.rack")
                    }
                    .buttonStyle(GlassActionButtonStyle(isPrimary: false))

                    Button { vm.openDrawer(tab: .audioSubtitles) } label: {
                        Label("Zvuk a titulky", systemImage: "captions.bubble")
                    }
                    .buttonStyle(GlassActionButtonStyle(isPrimary: false))

                    Button { vm.openDrawer(tab: .video) } label: {
                        Label("Obraz", systemImage: "aspectratio")
                    }
                    .buttonStyle(GlassActionButtonStyle(isPrimary: false))
                }
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 26)
            .glassSurface(cornerRadius: 26)
            .padding(.horizontal, 64)
            .padding(.bottom, 44)
        }
    }

    // MARK: - Quick Settings Drawer

    private func quickSettingsDrawer(vm: PlayerViewModel) -> some View {
        VStack {
            Spacer()
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 16) {
                    ForEach(PlayerDrawerTab.allCases) { tab in
                        let selected = vm.selectedDrawerTab == tab
                        Button {
                            vm.selectedDrawerTab = tab
                        } label: {
                            Text(tab.rawValue)
                                .font(.system(size: 22, weight: selected ? .bold : .medium))
                                .foregroundStyle(selected ? .black : .white)
                                .padding(.horizontal, 24)
                                .padding(.vertical, 12)
                                .background(
                                    Capsule().fill(selected ? Color.white : Color.white.opacity(0.12))
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()

                    Button {
                        vm.closeDrawer()
                    } label: {
                        Label("Zavrieť", systemImage: "xmark")
                    }
                    .buttonStyle(GlassActionButtonStyle(isPrimary: false))
                }

                Divider().overlay(TVDesign.specularBorder)

                ScrollView(.vertical, showsIndicators: false) {
                    switch vm.selectedDrawerTab {
                    case .mirrors:
                        LazyVStack(spacing: 14) {
                            ForEach(vm.availableMirrors) { mirror in
                                MirrorRowView(
                                    mirror: mirror,
                                    isResolving: vm.isSwitchingMirror && vm.currentMirror.id != mirror.id,
                                    isCurrentlyPlaying: vm.currentMirror.id == mirror.id
                                ) {
                                    Task { await vm.switchMirror(to: mirror) }
                                }
                            }
                        }

                    case .audioSubtitles:
                        audioAndSubtitlesDrawerContent(vm: vm)

                    case .video:
                        videoAndSpeedDrawerContent(vm: vm)

                    case .stats:
                        VStack(alignment: .leading, spacing: 22) {
                            Button {
                                vm.showStatsOverlay.toggle()
                            } label: {
                                Label(
                                    vm.showStatsOverlay ? "Skryť Stats for Nerds na obrazovke" : "Zobraziť Stats for Nerds na obrazovke",
                                    systemImage: "waveform.path.ecg"
                                )
                            }
                            .buttonStyle(GlassActionButtonStyle(isPrimary: true))

                            statsForNerdsHUD(vm: vm)
                        }
                    }
                }
                .frame(height: 360)
            }
            .padding(34)
            .glassSurface(cornerRadius: 30, borderOpacity: 0.16)
            .padding(.horizontal, 64)
            .padding(.bottom, 44)
        }
    }

    private func audioAndSubtitlesDrawerContent(vm: PlayerViewModel) -> some View {
        VStack(alignment: .leading, spacing: 26) {
            // Audio Tracks
            VStack(alignment: .leading, spacing: 12) {
                Text("Zvuková stopa")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                if vm.audioTracks.isEmpty {
                    Text("Predvolená zvuková stopa")
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.65))
                } else {
                    HStack(spacing: 12) {
                        ForEach(vm.audioTracks) { track in
                            drawerChip(title: track.title, selected: track.isSelected) {
                                vm.selectAudioTrack(track)
                            }
                        }
                    }
                }
            }

            // Subtitle Tracks
            VStack(alignment: .leading, spacing: 12) {
                Text("Titulky")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                HStack(spacing: 12) {
                    let anySelected = vm.subtitleTracks.contains(where: \.isSelected)
                    drawerChip(title: "Vypnuté", selected: !anySelected) {
                        vm.selectSubtitleTrack(nil)
                    }
                    ForEach(vm.subtitleTracks) { track in
                        drawerChip(title: track.title, selected: track.isSelected) {
                            vm.selectSubtitleTrack(track)
                        }
                    }
                }
            }

            // Subtitle Sync Offset (-500ms to +500ms in 50ms steps)
            VStack(alignment: .leading, spacing: 12) {
                Text("Synchronizácia titulkov: \(vm.subtitleOffsetMs >= 0 ? "+\(vm.subtitleOffsetMs)" : "\(vm.subtitleOffsetMs)") ms")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                HStack(spacing: 14) {
                    drawerChip(title: "-50 ms", selected: false) { vm.adjustSubtitleOffset(by: -50) }
                    drawerChip(title: "0 ms (Reset)", selected: vm.subtitleOffsetMs == 0) { vm.resetSubtitleOffset() }
                    drawerChip(title: "+50 ms", selected: false) { vm.adjustSubtitleOffset(by: 50) }
                }
            }
        }
    }

    private func videoAndSpeedDrawerContent(vm: PlayerViewModel) -> some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Pomer strán / Orezanie")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                HStack(spacing: 14) {
                    ForEach(AspectMode.allCases) { mode in
                        drawerChip(title: mode.title, selected: vm.aspectMode == mode) {
                            vm.setAspectMode(mode)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("Rýchlosť prehrávania")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                HStack(spacing: 14) {
                    ForEach([Float(0.75), 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                        drawerChip(
                            title: String(format: "%.2gx", rate),
                            selected: abs(vm.playbackRate - rate) < 0.01
                        ) {
                            vm.setRate(rate)
                        }
                    }
                }
            }
        }
    }

    private func statsForNerdsHUD(vm: PlayerViewModel) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("STATS FOR NERDS")
                .font(.system(size: 15, weight: .heavy, design: .monospaced))
                .foregroundStyle(TVDesign.accentCyan)
            Group {
                Text("Engine: \(vm.stats.engineName)")
                Text("Rozlíšenie: \(vm.stats.resolutionText)")
                Text("Kodek: \(vm.stats.videoCodec)")
                Text(String(format: "Bitrate: %.2f Mbps", vm.stats.bitrateMbps))
                Text(String(format: "Buffer: %.1f s", vm.stats.bufferSeconds))
                Text("Vynechané snímky: \(vm.stats.droppedFrames)")
                Text("Zvuk: \(vm.stats.audioFormatText)")
            }
            .font(.system(size: 17, weight: .medium, design: .monospaced))
            .foregroundStyle(.white.opacity(0.9))
        }
        .padding(20)
        .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(TVDesign.specularBorder, lineWidth: 1)
        )
    }

    private func upNextCard(vm: PlayerViewModel, nextEpisode: TMDBEpisode) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Ďalšia epizóda za \(vm.upNextCountdown) s")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(TVDesign.accentCyan)

            Text("\(nextEpisode.codeString) • \(nextEpisode.name)")
                .font(.system(size: 26, weight: .heavy))
                .foregroundStyle(.white)
                .lineLimit(2)
                .frame(maxWidth: 460, alignment: .leading)

            HStack(spacing: 16) {
                Button {
                    Task { await vm.playNextEpisodeNow() }
                } label: {
                    Label("Prehrať teraz", systemImage: "play.fill")
                }
                .buttonStyle(GlassActionButtonStyle(isPrimary: true))

                Button {
                    vm.cancelUpNext()
                } label: {
                    Text("Zrušiť")
                }
                .buttonStyle(GlassActionButtonStyle(isPrimary: false))
            }
            .padding(.top, 6)
        }
        .padding(28)
        .glassSurface(cornerRadius: 24, borderOpacity: 0.16)
    }

    private func drawerChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 20, weight: selected ? .bold : .medium))
                .foregroundStyle(selected ? .black : .white)
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
                .background(
                    Capsule().fill(selected ? Color.white : Color.white.opacity(0.12))
                )
        }
        .buttonStyle(.plain)
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}
