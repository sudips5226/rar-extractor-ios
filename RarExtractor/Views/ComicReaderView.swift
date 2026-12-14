import SwiftUI

/// Pages through the images in an archive, like a comic book reader.
/// Two-page spreads in landscape, right-to-left mode for manga, remembers your page.
struct ComicReaderView: View {
    let source: ArchiveSource
    let password: String?
    let title: String
    let pages: [ArchiveItem]
    var progressKey: String?

    @State private var page = 0
    @State private var showControls = true
    @State private var loader = PageLoader()
    @AppStorage("comic.rightToLeft") private var rightToLeftPreference = false
    @AppStorage("comic.twoPage") private var twoPagePreference = true
    @State private var store = Store.shared
    @State private var showPro = false

    /// Manga mode and two-page spreads are Pro features.
    private var rightToLeft: Bool { store.isPro && rightToLeftPreference }
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GeometryReader { geometry in
            let twoUp = store.isPro && twoPagePreference && geometry.size.width > geometry.size.height && pages.count > 2
            let spreads = makeSpreads(twoUp: twoUp)
            let spreadIndex = Binding<Int>(
                get: { spreads.firstIndex { $0.contains(page) } ?? 0 },
                set: { page = spreads[max(0, min($0, spreads.count - 1))].first ?? 0 }
            )

            ZStack {
                Color.black.ignoresSafeArea()

                TabView(selection: spreadIndex) {
                    ForEach(spreads.indices, id: \.self) { i in
                        HStack(spacing: 0) {
                            ForEach(spreads[i], id: \.self) { p in
                                ComicPage(image: loader.images[pages[p].id], failed: loader.failed.contains(pages[p].id))
                                    .accessibilityLabel(Text("Page \(p + 1) of \(pages.count)"))
                            }
                        }
                        .tag(i)
                        .task(id: i) {
                            loader.load(pages, around: spreads[i].first ?? 0, source: source, password: password)
                        }
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .environment(\.layoutDirection, rightToLeft ? .rightToLeft : .leftToRight)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.2)) { showControls.toggle() }
                }

                if showControls {
                    controls(spreadCount: spreads.count, spreadIndex: spreadIndex, twoUp: twoUp)
                        .transition(.opacity)
                }
            }
        }
        .statusBarHidden(!showControls)
        .preferredColorScheme(.dark)
        .focusable()
        .focused($focused)
        .onKeyPress(.leftArrow) { turn(rightToLeft ? 1 : -1); return .handled }
        .onKeyPress(.rightArrow) { turn(rightToLeft ? -1 : 1); return .handled }
        .onKeyPress(.space) { turn(1); return .handled }
        .onKeyPress(.escape) { dismiss(); return .handled }
        .proSheet(isPresented: $showPro)
        .onAppear {
            focused = true
            if let progressKey {
                page = min(ComicLibrary.savedPage(for: progressKey), max(pages.count - 1, 0))
            }
        }
        .onChange(of: page) { _, newPage in
            if let progressKey { ComicLibrary.save(page: newPage, for: progressKey) }
        }
    }

    /// Groups pages: cover alone, then pairs (in landscape), or one per screen.
    private func makeSpreads(twoUp: Bool) -> [[Int]] {
        guard twoUp else { return pages.indices.map { [$0] } }
        var result: [[Int]] = [[0]]
        var i = 1
        while i < pages.count {
            result.append(i + 1 < pages.count ? [i, i + 1] : [i])
            i += 2
        }
        return result
    }

    private func turn(_ delta: Int) {
        withAnimation { page = max(0, min(pages.count - 1, page + delta)) }
    }

    private func controls(spreadCount: Int, spreadIndex: Binding<Int>, twoUp: Bool) -> some View {
        VStack {
            HStack(spacing: 10) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .padding(10)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close")

                Spacer()
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()

                Menu {
                    if store.isPro {
                        Toggle("Right to Left (Manga)", systemImage: "arrow.left", isOn: $rightToLeftPreference)
                        Toggle("Two Pages in Landscape", systemImage: "book.pages", isOn: $twoPagePreference)
                    } else {
                        Button("Manga Mode & Two-Page Spreads (Pro)", systemImage: "star") { showPro = true }
                    }
                } label: {
                    Image(systemName: "textformat.size")
                        .font(.headline)
                        .padding(10)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("Reading options")

                Text("\(page + 1) / \(pages.count)")
                    .font(.subheadline.monospacedDigit())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            .padding(.horizontal)

            Spacer()

            if spreadCount > 1 {
                Slider(
                    value: Binding(
                        get: { Double(spreadIndex.wrappedValue) },
                        set: { spreadIndex.wrappedValue = Int($0.rounded()) }
                    ),
                    in: 0...Double(spreadCount - 1),
                    step: 1
                )
                .environment(\.layoutDirection, rightToLeft ? .rightToLeft : .leftToRight)
                .padding()
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal)
            }
        }
        .foregroundStyle(.white)
    }
}

/// One page, with pinch-to-zoom and double-tap zoom.
private struct ComicPage: View {
    let image: UIImage?
    let failed: Bool

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .offset(offset)
                    .gesture(
                        MagnifyGesture()
                            .onChanged { value in scale = max(1, min(lastScale * value.magnification, 5)) }
                            .onEnded { _ in
                                lastScale = scale
                                if scale == 1 { resetPan() }
                            }
                    )
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 10)
                            .onChanged { value in
                                guard scale > 1 else { return }
                                offset = CGSize(width: lastOffset.width + value.translation.width,
                                                height: lastOffset.height + value.translation.height)
                            }
                            .onEnded { _ in lastOffset = offset },
                        including: scale > 1 ? .all : .subviews
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.spring(duration: 0.3)) {
                            if scale > 1 {
                                scale = 1
                                lastScale = 1
                                resetPan()
                            } else {
                                scale = 2.5
                                lastScale = 2.5
                            }
                        }
                    }
            } else if failed {
                Label("Couldn't load this page", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func resetPan() {
        offset = .zero
        lastOffset = .zero
    }
}

/// Loads pages in the background and keeps only the ones near the current page.
@MainActor
@Observable
final class PageLoader {
    var images: [String: UIImage] = [:]
    var failed: Set<String> = []
    @ObservationIgnored private var inFlight: Set<String> = []

    func load(_ pages: [ArchiveItem], around index: Int, source: ArchiveSource, password: String?) {
        // This page and its neighbour first, then the next ones, then the previous one.
        let wanted = [index, index + 1, index + 2, index + 3, index - 1].filter { pages.indices.contains($0) }
        for i in wanted {
            fetch(pages[i], source: source, password: password)
        }
        // Free memory: forget pages far from where we are.
        let keep = Set((max(0, index - 3)...min(pages.count - 1, index + 5)).map { pages[$0].id })
        for key in images.keys where !keep.contains(key) {
            images[key] = nil
        }
    }

    private func fetch(_ page: ArchiveItem, source: ArchiveSource, password: String?) {
        let id = page.id
        guard images[id] == nil, !inFlight.contains(id), !failed.contains(id) else { return }
        inFlight.insert(id)
        let screen = UIScreen.main
        let maxPixels = Int(max(screen.bounds.width, screen.bounds.height) * screen.scale * 1.5)

        Task {
            let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let data = try? ArchiveEngine.data(source, password: password, id: id) else { return nil }
                return ImageDownsampler.image(from: data, maxPixels: maxPixels)
            }.value
            inFlight.remove(id)
            if let image {
                images[id] = image
            } else {
                failed.insert(id)
            }
        }
    }
}
