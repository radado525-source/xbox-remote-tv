import SwiftUI

struct GlassTabBar: View {
    @Binding var selectedTab: MainTab
    let isPremium: Bool
    @FocusState private var focusedTab: MainTab?

    var body: some View {
        HStack(spacing: 12) {
            // Brand mark
            HStack(spacing: 10) {
                Image(systemName: "play.tv.fill")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(TVDesign.accentCyan)
                Text("PrehrajTV")
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
            }
            .padding(.leading, 22)
            .padding(.trailing, 14)

            ForEach(MainTab.allCases) { tab in
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        selectedTab = tab
                    }
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 20, weight: .semibold))
                        Text(tab.title)
                            .font(.system(size: 22, weight: selectedTab == tab ? .bold : .medium))
                    }
                    .foregroundStyle(selectedTab == tab || focusedTab == tab ? Color.black : Color.white.opacity(0.85))
                    .padding(.horizontal, 24)
                    .padding(.vertical, 13)
                    .background {
                        if selectedTab == tab || focusedTab == tab {
                            Capsule(style: .continuous)
                                .fill(focusedTab == tab ? Color.white : Color.white.opacity(0.88))
                        } else {
                            Capsule(style: .continuous)
                                .fill(Color.clear)
                        }
                    }
                }
                .buttonStyle(.plain)
                .focused($focusedTab, equals: tab)
                .scaleEffect(focusedTab == tab ? 1.06 : 1.0)
                .animation(.spring(response: 0.24, dampingFraction: 0.8), value: focusedTab)
            }

            if isPremium {
                HStack(spacing: 6) {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 16, weight: .bold))
                    Text("VIP")
                        .font(.system(size: 16, weight: .heavy))
                }
                .foregroundStyle(Color.black)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule(style: .continuous)
                        .fill(TVDesign.vipGold)
                )
                .shadow(color: TVDesign.vipGold.opacity(0.45), radius: 12)
                .padding(.leading, 8)
                .padding(.trailing, 14)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 10)
        .background(.ultraThinMaterial, in: Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(TVDesign.specularBorder, lineWidth: 1.4)
        )
        .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
    }
}
