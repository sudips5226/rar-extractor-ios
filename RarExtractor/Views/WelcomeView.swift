import SwiftUI

/// A short tour shown on first launch (and from Settings › Show Welcome Tour).
struct WelcomeView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

    private struct Page: Identifiable {
        let id: Int
        let symbol: String
        let title: LocalizedStringKey
        let text: LocalizedStringKey
    }

    private let pages: [Page] = [
        Page(id: 0, symbol: "archivebox.fill", title: "Welcome to RAR Extractor",
             text: "Open RAR, ZIP, 7z and more. Free, with no ads and no tracking."),
        Page(id: 1, symbol: "folder.fill", title: "Your files, in the Files app",
             text: "Extracted files appear in Files › On My iPhone › RAR Extractor. Or pick any folder, like iCloud Drive or Downloads."),
        Page(id: 2, symbol: "square.and.arrow.up.fill", title: "Extract from anywhere",
             text: "In Files, Mail or Safari, tap Share › Extract to unpack without even opening the app."),
        Page(id: 3, symbol: "square.stack.3d.up.fill", title: "Multi-part archives",
             text: "For part1.rar, part2.rar… or .001, .002…, select all the parts together. They're combined automatically."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(pages) { item in
                    VStack(spacing: 22) {
                        Spacer()
                        Image(systemName: item.symbol)
                            .font(.system(size: 64))
                            .foregroundStyle(.white)
                            .frame(width: 128, height: 128)
                            .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 30))
                            .accessibilityHidden(true)
                        Text(item.title)
                            .font(.title.bold())
                            .multilineTextAlignment(.center)
                        Text(item.text)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        Spacer()
                        Spacer()
                    }
                    .tag(item.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            Button {
                if page < pages.count - 1 {
                    withAnimation { page += 1 }
                } else {
                    dismiss()
                }
            } label: {
                Text(page < pages.count - 1 ? "Next" : "Get Started")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, 24)

            Button("Skip") { dismiss() }
                .padding(.vertical, 14)
                .opacity(page < pages.count - 1 ? 1 : 0)
        }
        .interactiveDismissDisabled()
    }
}
