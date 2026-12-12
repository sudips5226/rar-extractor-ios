import SwiftUI
import ImageIO

/// Pages through the images in an archive, like a comic book reader.
/// Pages are pulled out of the archive one at a time, as you reach them.
struct ComicReaderView: View {
    let source: ArchiveSource
    let password: String?
    let title: String
    let pages: [ArchiveItem]

    @State private var index = 0
    @State private var showControls = true
    @State private var loader = PageLoader()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            TabView(selection: $index) {
                ForEach(pages.indices, id: \.self) { i in
                    ComicPage(image: loader.images[pages[i].id], failed: loader.failed.contains(pages[i].id))
                        .tag(i)
                        .task(id: i) {
                            loader.load(pages, around: i, source: source, password: password)
                        }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.2)) { showControls.toggle() }
            }

            if showControls {
                controls
                    .transition(.opacity)
            }
        }
        .statusBarHidden(!showControls)
        .preferredColorScheme(.dark)
    }

    private var controls: some View {
        VStack {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .padding(10)
                        .background(.ultraThinMaterial, in: Circle())
                }
                Spacer()
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Text("\(index + 1) / \(pages.count)")
                    .font(.subheadline.monospacedDigit())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            .padding(.horizontal)

            Spacer()

            if pages.count > 1 {
                Slider(
                    value: Binding(
                        get: { Double(index) },
                        set: { index = Int($0.rounded()) }
                    ),
                    in: 0...Double(pages.count - 1),
                    step: 1
                )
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
        // This page first, then the next two, then the previous one.
        let wanted = [index, index + 1, index + 2, index - 1].filter { pages.indices.contains($0) }
        for i in wanted {
            fetch(pages[i], source: source, password: password)
        }
        // Free memory: forget pages far from where we are.
        let keep = Set((max(0, index - 3)...min(pages.count - 1, index + 4)).map { pages[$0].id })
        for key in images.keys where !keep.contains(key) {
            images[key] = nil
        }
    }

    private func fetch(_ page: ArchiveItem, source: ArchiveSource, password: String?) {
        let id = page.id
        guard images[id] == nil, !inFlight.contains(id), !failed.contains(id) else { return }
        inFlight.insert(id)
        let maxPixels = Int(max(UIScreen.main.bounds.width, UIScreen.main.bounds.height) * UIScreen.main.scale * 2)

        Task {
            let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let data = try? ArchiveEngine.data(source, password: password, id: id) else { return nil }
                return PageLoader.downsample(data, maxPixels: maxPixels)
            }.value
            inFlight.remove(id)
            if let image {
                images[id] = image
            } else {
                failed.insert(id)
            }
        }
    }

    /// Decodes at screen size instead of full size, so huge scans don't use gigabytes of memory.
    nonisolated static func downsample(_ data: Data, maxPixels: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return UIImage(data: data)
        }
        return UIImage(cgImage: cgImage)
    }
}
