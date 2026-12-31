import SwiftUI

struct MirrorRowView: View {
    let mirror: StreamMirror
    let isResolving: Bool
    var isCurrentlyPlaying: Bool = false
    let onSelect: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 22) {
                // Resolution pill
                Text(mirror.resolution.badgeText)
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundStyle(mirror.resolution == .uhd4K ? Color.black : Color.white)
                    .frame(width: 92, height: 48)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(mirror.resolution == .uhd4K ? TVDesign.vipGold : Color.white.opacity(0.14))
                    )

                VStack(alignment: .leading, spacing: 8) {
                    Text(mirror.title)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    HStack(spacing: 10) {
                        if mirror.isVIPFastStream {
                            badgePill(
                                text: "VIP / Rýchly stream",
                                icon: "bolt.fill",
                                foreground: .black,
                                background: TVDesign.vipGold
                            )
                        }

                        ForEach(mirror.hdrFormats, id: \.self) { hdr in
                            badgePill(
                                text: hdr.rawValue,
                                icon: nil,
                                foreground: .white,
                                background: Color.purple.opacity(0.55)
                            )
                        }

                        if let audio = mirror.audioFormat {
                            badgePill(
                                text: audio.rawValue,
                                icon: "waveform",
                                foreground: .white,
                                background: Color.blue.opacity(0.45)
                            )
                        }

                        ForEach(mirror.languages, id: \.self) { lang in
                            badgePill(
                                text: "\(lang.flagEmoji) \(lang.rawValue)",
                                icon: nil,
                                foreground: .white,
                                background: Color.white.opacity(0.14)
                            )
                        }

                        if let size = mirror.fileSizeText {
                            Text(size)
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(.white.opacity(0.72))
                        }

                        if let dur = mirror.durationText {
                            Text("• \(dur)")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }
                }

                Spacer()

                if isResolving {
                    ProgressView()
                        .tint(.white)
                } else if isCurrentlyPlaying {
                    Label("Prehráva sa", systemImage: "speaker.wave.2.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(TVDesign.accentCyan)
                } else {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(isFocused ? .white : .white.opacity(0.55))
                }
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 20)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(isFocused ? Color.white.opacity(0.18) : Color.white.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        isFocused ? TVDesign.focusedBorder : TVDesign.specularBorder,
                        lineWidth: isFocused ? 2 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .scaleEffect(isFocused ? 1.02 : 1.0)
        .animation(.spring(response: 0.22, dampingFraction: 0.8), value: isFocused)
    }

    private func badgePill(text: String, icon: String?, foreground: Color, background: Color) -> some View {
        HStack(spacing: 5) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
            }
            Text(text)
                .font(.system(size: 15, weight: .bold))
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 11)
        .padding(.vertical, 5)
        .background(Capsule(style: .continuous).fill(background))
    }
}
