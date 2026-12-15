import SwiftUI

/// Sits next to Settings on the home screen so Pro is easy to find:
/// "Upgrade" for free users, days left during the trial, a PRO badge once bought.
/// Tapping it always opens the Pro screen (which also has Restore Purchase).
struct ProBadgeButton: View {
    @State private var store = Store.shared
    @State private var showPro = false

    var body: some View {
        if Store.paywallEnabled {
            Button {
                showPro = true
            } label: {
                label
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibilityText)
            .proSheet(isPresented: $showPro)
        }
    }

    @ViewBuilder
    private var label: some View {
        switch store.badge {
        case .upgrade:
            Label("Upgrade to Pro", systemImage: "star.fill")
                .labelStyle(.titleAndIcon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.accentColor.gradient, in: Capsule())
        case .trial(let days):
            Label("Pro · \(days) days left", systemImage: "clock")
                .labelStyle(.titleAndIcon)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.yellow.opacity(0.25), in: Capsule())
        case .pro:
            Label("PRO", systemImage: "star.circle.fill")
                .labelStyle(.titleAndIcon)
                .font(.caption.weight(.bold))
                .foregroundStyle(.yellow)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.yellow.opacity(0.18), in: Capsule())
        }
    }

    private var accessibilityText: Text {
        switch store.badge {
        case .upgrade: return Text("Upgrade to Pro")
        case .trial(let days): return Text("Pro trial, \(days) days left")
        case .pro: return Text("UnboxR Pro is unlocked")
        }
    }
}

/// A menu item for a Pro feature. People without Pro see a second line saying so,
/// before they tap it and get the Pro screen.
struct ProMenuButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    let action: () -> Void
    @State private var store = Store.shared

    /// The second line under a Pro menu item.
    static var caption: LocalizedStringKey {
        Store.shared.trialStart == nil ? "Pro · free 7-day trial" : "Pro feature"
    }

    var body: some View {
        Button(action: action) {
            Text(title)
            if !store.isPro { Text(Self.caption) }
            Image(systemName: systemImage)
        }
    }
}

/// A small "PRO" tag at the end of a row for a Pro feature (shown to people without Pro).
struct ProTag: View {
    var body: some View {
        Text("PRO")
            .font(.caption2.weight(.bold))
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.accentColor.opacity(0.15), in: Capsule())
            .accessibilityLabel(Text("Pro feature"))
    }
}
