import SwiftUI

struct MediaPosterCardView: View {
    let item: TMDBMediaItem
    var width: CGFloat = 250
    var height: CGFloat = 375
    var onFocusColor: ((Color) -> Void)? = nil
    let onSelect: () -> Void

    @State private var cardAccentColor: Color = .white
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: onSelect) {
            ZStack(alignment: .bottomLeading) {
                AsyncCachedImage(
                    url: item.posterURL ?? item.backdropURL,
                    onDominantColor: { color in
                        cardAccentColor = color
                        if isFocused {
                            onFocusColor?(color)
                        }
                    }
                ) {
                    ShimmerPlaceholder(cornerRadius: TVDesign.cardCornerRadius)
                }
                .frame(width: width, height: height)
                .clipped()

                // Subtle bottom readability gradient
                LinearGradient(
                    colors: [.clear, .black.opacity(0.82)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                // Top-right rating pill
                VStack {
                    HStack {
                        Spacer()
                        if let rating = item.voteAverage, rating > 0 {
                            HStack(spacing: 5) {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(TVDesign.vipGold)
                                Text(item.formattedRating)
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                        }
                    }
                    Spacer()
                }
                .padding(12)

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.displayTitle)
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)

                    HStack(spacing: 8) {
                        if let year = item.releaseYear {
                            Text(String(year))
                        }
                        Text("•")
                        Text(item.resolvedMediaType.slovakTitle)
                    }
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                }
                .padding(16)
            }
            .frame(width: width, height: height)
        }
        .buttonStyle(TVFocusCardButtonStyle(glowColor: cardAccentColor))
        .focused($isFocused)
        .onChange(of: isFocused) { _, focused in
            if focused {
                onFocusColor?(cardAccentColor)
            }
        }
    }
}

struct ContinueWatchingCardView: View {
    let record: WatchProgressRecord
    var onFocusColor: ((Color) -> Void)? = nil
    let onSelect: () -> Void

    @State private var cardAccentColor: Color = .white
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: onSelect) {
            ZStack(alignment: .bottomLeading) {
                AsyncCachedImage(
                    url: record.backdropURL,
                    onDominantColor: { color in
                        cardAccentColor = color
                        if isFocused { onFocusColor?(color) }
                    }
                ) {
                    ShimmerPlaceholder(cornerRadius: TVDesign.cardCornerRadius)
                }
                .frame(width: 440, height: 248)
                .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.88)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 8) {
                    Text(record.title)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    if let subtitle = record.subtitle {
                        Text(subtitle)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1)
                    }

                    // Thin progress bar
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.white.opacity(0.25))
                            Capsule()
                                .fill(TVDesign.accentCyan)
                                .frame(width: geo.size.width * record.progressFraction)
                        }
                    }
                    .frame(height: 6)
                    .padding(.top, 4)
                }
                .padding(20)
            }
            .frame(width: 440, height: 248)
        }
        .buttonStyle(TVFocusCardButtonStyle(glowColor: cardAccentColor))
        .focused($isFocused)
        .onChange(of: isFocused) { _, focused in
            if focused { onFocusColor?(cardAccentColor) }
        }
    }
}
