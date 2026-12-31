import SwiftUI

struct SettingsScreen: View {
    @Environment(AppContainer.self) private var container
    @State private var viewModel: SettingsViewModel?

    var body: some View {
        Group {
            if let vm = viewModel {
                content(vm: vm)
            } else {
                ProgressView().tint(.white)
            }
        }
        .onAppear {
            if viewModel == nil {
                viewModel = SettingsViewModel(
                    sessionManager: container.sessionManager,
                    persistence: container.persistence
                )
            }
        }
    }

    private func content(vm: SettingsViewModel) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 38) {
                Text("Nastavenia")
                    .font(.system(size: 48, weight: .heavy))
                    .foregroundStyle(.white)

                // Dedicated Glassmorphic Prehraj.to Premium Account Card
                premiumAccountCard(vm: vm)

                // Playback Preferences
                VStack(alignment: .leading, spacing: 26) {
                    Text("Prehrávanie a kvalita")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.white)

                    preferenceRow(
                        title: "Predvolené rozlíšenie",
                        subtitle: "Uprednostnená kvalita zdrojov na Prehraj.to"
                    ) {
                        HStack(spacing: 12) {
                            ForEach(PreferredResolution.allCases) { option in
                                optionChip(
                                    title: option.title,
                                    isSelected: vm.persistence.preferences.preferredResolution == option
                                ) {
                                    vm.persistence.preferences.preferredResolution = option
                                }
                            }
                        }
                    }

                    preferenceRow(
                        title: "Predvolený jazyk zvuku",
                        subtitle: "Priorita poradia zdrojov (SK → CZ → EN)"
                    ) {
                        HStack(spacing: 12) {
                            ForEach(PreferredLanguage.allCases) { lang in
                                optionChip(
                                    title: lang.title,
                                    isSelected: vm.persistence.preferences.preferredAudioLanguage == lang
                                ) {
                                    vm.persistence.preferences.preferredAudioLanguage = lang
                                }
                            }
                        }
                    }

                    preferenceRow(
                        title: "Video engine",
                        subtitle: KSPlayerEngine.isExternalBackendAvailable
                            ? "AVPlayer pre MP4/HLS, KSPlayer/VLCKit pre MKV/DTS"
                            : "AVPlayer aktívny (pridajte KSPlayer alebo TVVLCKit cez SPM pre MKV/DTS)"
                    ) {
                        HStack(spacing: 12) {
                            ForEach(PlaybackEnginePreference.allCases) { engine in
                                optionChip(
                                    title: engine.title,
                                    isSelected: vm.persistence.preferences.enginePreference == engine
                                ) {
                                    vm.persistence.preferences.enginePreference = engine
                                }
                            }
                        }
                    }
                }
                .padding(34)
                .glassSurface(cornerRadius: 26)

                // Subtitle Style Section
                VStack(alignment: .leading, spacing: 26) {
                    Text("Zvuk a titulky")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.white)

                    preferenceRow(title: "Predvolený jazyk titulkov", subtitle: nil) {
                        HStack(spacing: 12) {
                            ForEach(PreferredLanguage.allCases) { lang in
                                optionChip(
                                    title: lang.title,
                                    isSelected: vm.persistence.preferences.preferredSubtitleLanguage == lang
                                ) {
                                    vm.persistence.preferences.preferredSubtitleLanguage = lang
                                }
                            }
                        }
                    }

                    preferenceRow(
                        title: "Veľkosť písma titulkov",
                        subtitle: "\(Int(vm.persistence.preferences.subtitleStyle.fontSize)) pt"
                    ) {
                        HStack(spacing: 12) {
                            ForEach([28.0, 36.0, 44.0, 52.0], id: \.self) { size in
                                optionChip(
                                    title: "\(Int(size)) pt",
                                    isSelected: vm.persistence.preferences.subtitleStyle.fontSize == size
                                ) {
                                    vm.persistence.preferences.subtitleStyle.fontSize = size
                                }
                            }
                        }
                    }

                    preferenceRow(title: "Farba titulkov", subtitle: nil) {
                        HStack(spacing: 12) {
                            ForEach(SubtitleColorOption.allCases) { colorOpt in
                                optionChip(
                                    title: colorOpt.title,
                                    isSelected: vm.persistence.preferences.subtitleStyle.color == colorOpt
                                ) {
                                    vm.persistence.preferences.subtitleStyle.color = colorOpt
                                }
                            }
                        }
                    }

                    preferenceRow(
                        title: "Nepriehľadnosť pozadia titulkov",
                        subtitle: "\(Int(vm.persistence.preferences.subtitleStyle.backgroundOpacity * 100)) %"
                    ) {
                        HStack(spacing: 12) {
                            ForEach([0.0, 0.35, 0.55, 0.8], id: \.self) { opacity in
                                optionChip(
                                    title: "\(Int(opacity * 100)) %",
                                    isSelected: abs(vm.persistence.preferences.subtitleStyle.backgroundOpacity - opacity) < 0.05
                                ) {
                                    vm.persistence.preferences.subtitleStyle.backgroundOpacity = opacity
                                }
                            }
                        }
                    }
                }
                .padding(34)
                .glassSurface(cornerRadius: 26)

                // Cache Management
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Vyrovnávacia pamäť")
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(.white)
                        Text(vm.cacheClearedBanner ? "Vyrovnávacia pamäť bola vyčistená." : "Vyčistiť obrázky a sieťovú cache TMDB.")
                            .font(.system(size: 20))
                            .foregroundStyle(vm.cacheClearedBanner ? TVDesign.accentCyan : .white.opacity(0.65))
                    }
                    Spacer()
                    Button {
                        vm.clearCache()
                    } label: {
                        Label("Vymazať cache", systemImage: "trash")
                    }
                    .buttonStyle(GlassActionButtonStyle(isPrimary: false))
                }
                .padding(34)
                .glassSurface(cornerRadius: 26)
            }
            .padding(.horizontal, TVDesign.horizontalSafeMargin)
            .padding(.top, 130)
            .padding(.bottom, TVDesign.verticalSafeMargin + 40)
        }
        .sheet(isPresented: Binding(
            get: { vm.showLoginSheet },
            set: { vm.showLoginSheet = $0 }
        )) {
            loginSheet(vm: vm)
        }
        .sheet(isPresented: Binding(
            get: { vm.showCookieImportSheet },
            set: { vm.showCookieImportSheet = $0 }
        )) {
            cookieImportSheet(vm: vm)
        }
    }

    private func premiumAccountCard(vm: SettingsViewModel) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .center, spacing: 22) {
                ZStack {
                    Circle()
                        .fill(vm.isPremium ? TVDesign.vipGold.opacity(0.22) : Color.white.opacity(0.1))
                        .frame(width: 84, height: 84)
                    Image(systemName: vm.isPremium ? "crown.fill" : "person.crop.circle")
                        .font(.system(size: 40))
                        .foregroundStyle(vm.isPremium ? TVDesign.vipGold : .white.opacity(0.8))
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 14) {
                        Text("Prehraj.to účet")
                            .font(.system(size: 32, weight: .bold))
                            .foregroundStyle(.white)

                        Text(vm.profile?.tier.displayLabel ?? AccountTier.guest.displayLabel)
                            .font(.system(size: 17, weight: .heavy))
                            .foregroundStyle(vm.isPremium ? Color.black : Color.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 6)
                            .background(
                                Capsule().fill(vm.isPremium ? TVDesign.vipGold : Color.white.opacity(0.16))
                            )
                            .shadow(color: vm.isPremium ? TVDesign.vipGold.opacity(0.55) : .clear, radius: 14)
                    }

                    if let profile = vm.profile {
                        Text(profile.email ?? profile.username)
                            .font(.system(size: 24, weight: .medium))
                            .foregroundStyle(.white.opacity(0.9))

                        HStack(spacing: 24) {
                            if let expires = profile.expiresAtText {
                                Label("Platnosť do: \(expires)", systemImage: "calendar")
                            }
                            if let credit = profile.remainingCreditText {
                                Label("Kredit / Dáta: \(credit)", systemImage: "externaldrive.fill")
                            }
                        }
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.7))
                    } else {
                        Text("Pripojte svoj Prehraj.to Premium účet pre plnú rýchlosť bez obmedzení.")
                            .font(.system(size: 22))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }

                Spacer()
            }

            if let feedback = vm.authFeedbackMessage {
                Text(feedback)
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(TVDesign.accentCyan)
            }

            HStack(spacing: 18) {
                if vm.isAuthenticated {
                    Button {
                        Task { await vm.refreshAccount() }
                    } label: {
                        HStack(spacing: 10) {
                            if vm.sessionManager.isCheckingStatus {
                                ProgressView().tint(.black)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                            Text("Obnoviť stav účtu")
                        }
                    }
                    .buttonStyle(GlassActionButtonStyle(isPrimary: true))

                    Button {
                        vm.showCookieImportSheet = true
                    } label: {
                        Label("Zadať session cookie", systemImage: "key.fill")
                    }
                    .buttonStyle(GlassActionButtonStyle(isPrimary: false))

                    Button {
                        Task { await vm.logout() }
                    } label: {
                        Label("Odhlásiť sa", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    .buttonStyle(GlassActionButtonStyle(isPrimary: false))
                } else {
                    Button {
                        vm.showLoginSheet = true
                    } label: {
                        Label("Pripojiť Premium účet", systemImage: "crown.fill")
                    }
                    .buttonStyle(GlassActionButtonStyle(isPrimary: true))

                    Button {
                        vm.showCookieImportSheet = true
                    } label: {
                        Label("Zadať session cookie", systemImage: "key.fill")
                    }
                    .buttonStyle(GlassActionButtonStyle(isPrimary: false))
                }
            }
        }
        .padding(36)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: vm.isPremium
                                    ? [TVDesign.vipGold.opacity(0.14), Color.clear]
                                    : [Color.white.opacity(0.04), Color.clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(
                    vm.isPremium ? TVDesign.vipGold.opacity(0.45) : TVDesign.specularBorder,
                    lineWidth: 1.5
                )
        )
        .shadow(color: vm.isPremium ? TVDesign.vipGold.opacity(0.16) : .clear, radius: 28)
    }

    private func loginSheet(vm: SettingsViewModel) -> some View {
        VStack(spacing: 28) {
            Text("Prihlásenie do Prehraj.to")
                .font(.system(size: 40, weight: .heavy))
                .foregroundStyle(.white)

            Text("Zadajte prihlasovacie údaje k vášmu Premium / VIP účtu.")
                .font(.system(size: 22))
                .foregroundStyle(.white.opacity(0.7))

            TextField("E-mail alebo používateľské meno", text: Binding(
                get: { vm.usernameInput },
                set: { vm.usernameInput = $0 }
            ))
            .textContentType(.username)
            .frame(maxWidth: 680)

            SecureField("Heslo", text: Binding(
                get: { vm.passwordInput },
                set: { vm.passwordInput = $0 }
            ))
            .textContentType(.password)
            .frame(maxWidth: 680)

            if let msg = vm.authFeedbackMessage {
                Text(msg)
                    .font(.system(size: 20))
                    .foregroundStyle(TVDesign.vipGold)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 680)
            }

            HStack(spacing: 20) {
                Button("Zrušiť") {
                    vm.showLoginSheet = false
                }
                .buttonStyle(GlassActionButtonStyle(isPrimary: false))

                Button {
                    Task { await vm.submitLogin() }
                } label: {
                    if vm.isSubmittingAuth {
                        ProgressView().tint(.black)
                    } else {
                        Text("Prihlásiť sa")
                    }
                }
                .buttonStyle(GlassActionButtonStyle(isPrimary: true))
                .disabled(vm.isSubmittingAuth)
            }
        }
        .padding(60)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(TVDesign.obsidianBase.ignoresSafeArea())
    }

    private func cookieImportSheet(vm: SettingsViewModel) -> some View {
        VStack(spacing: 28) {
            Text("Zadať session cookie")
                .font(.system(size: 40, weight: .heavy))
                .foregroundStyle(.white)

            Text("Ak prihlásenie vyžaduje CAPTCHA alebo 2FA, vložte hlavičku Cookie z prihláseného prehliadača (napr. PHPSESSID=...; ...).")
                .font(.system(size: 22))
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 780)

            TextField("PHPSESSID=...; remember=...", text: Binding(
                get: { vm.cookieInput },
                set: { vm.cookieInput = $0 }
            ))
            .frame(maxWidth: 780)

            if let msg = vm.authFeedbackMessage {
                Text(msg)
                    .font(.system(size: 20))
                    .foregroundStyle(TVDesign.vipGold)
            }

            HStack(spacing: 20) {
                Button("Zrušiť") {
                    vm.showCookieImportSheet = false
                }
                .buttonStyle(GlassActionButtonStyle(isPrimary: false))

                Button {
                    Task { await vm.submitCookieImport() }
                } label: {
                    if vm.isSubmittingAuth {
                        ProgressView().tint(.black)
                    } else {
                        Text("Overiť a uložiť")
                    }
                }
                .buttonStyle(GlassActionButtonStyle(isPrimary: true))
                .disabled(vm.isSubmittingAuth)
            }
        }
        .padding(60)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(TVDesign.obsidianBase.ignoresSafeArea())
    }

    private func preferenceRow<Control: View>(
        title: String,
        subtitle: String?,
        @ViewBuilder control: () -> Control
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 19))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            control()
        }
    }

    private func optionChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 20, weight: isSelected ? .bold : .medium))
                .foregroundStyle(isSelected ? .black : .white)
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
                .background(
                    Capsule().fill(isSelected ? Color.white : Color.white.opacity(0.1))
                )
        }
        .buttonStyle(.plain)
    }
}
