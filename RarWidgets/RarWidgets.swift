import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct RarWidgets: WidgetBundle {
    var body: some Widget {
        RecentExtractionsWidget()
        ExtractionLiveActivity()
        OpenArchiveControl()
    }
}

// MARK: - Lock Screen / Dynamic Island progress

struct ExtractionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ExtractionActivityAttributes.self) { context in
            HStack(spacing: 14) {
                Image(systemName: context.state.finished ? "checkmark.circle.fill" : "archivebox.fill")
                    .font(.title)
                    .foregroundStyle(context.state.finished ? .green : .purple)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(context.attributes.title)
                            .font(.headline)
                            .lineLimit(1)
                        Spacer()
                        Text(context.state.progress, format: .percent.precision(.fractionLength(0)))
                            .font(.subheadline.monospacedDigit())
                    }
                    ProgressView(value: context.state.progress)
                        .tint(.purple)
                    Text(context.state.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding()
            .activityBackgroundTint(Color.black.opacity(0.25))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "archivebox.fill").foregroundStyle(.purple)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.progress, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(context.attributes.title).font(.headline).lineLimit(1)
                        ProgressView(value: context.state.progress).tint(.purple)
                        Text(context.state.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            } compactLeading: {
                Image(systemName: "archivebox.fill").foregroundStyle(.purple)
            } compactTrailing: {
                Text(context.state.progress, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .font(.caption2)
            } minimal: {
                ProgressView(value: context.state.progress)
                    .progressViewStyle(.circular)
                    .tint(.purple)
            }
        }
    }
}

// MARK: - Home Screen widget

struct RecentEntry: TimelineEntry {
    let date: Date
    let items: [RecentExtraction]
}

struct RecentProvider: TimelineProvider {
    func placeholder(in context: Context) -> RecentEntry {
        RecentEntry(date: .now, items: [
            RecentExtraction(name: "Holiday Photos", folderName: "Holiday Photos", fileCount: 48, date: .now),
            RecentExtraction(name: "Project Files", folderName: "Project Files", fileCount: 12, date: .now),
        ])
    }

    func getSnapshot(in context: Context, completion: @escaping (RecentEntry) -> Void) {
        let items = RecentStore.load()
        completion(items.isEmpty && context.isPreview ? placeholder(in: context) : RecentEntry(date: .now, items: items))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RecentEntry>) -> Void) {
        completion(Timeline(entries: [RecentEntry(date: .now, items: RecentStore.load())], policy: .never))
    }
}

struct RecentExtractionsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RecentExtractions", provider: RecentProvider()) { entry in
            RecentWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Recent Extractions")
        .description("Your latest extracted archives. Tap one to open it.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct RecentWidgetView: View {
    let entry: RecentEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if entry.items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "archivebox.fill").font(.title2).foregroundStyle(.purple)
                Spacer()
                Text("RAR Extractor").font(.headline)
                Text("Nothing extracted yet").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(URL(string: "rarextractor://home"))
        } else if family == .systemSmall, let first = entry.items.first {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "folder.fill").font(.title2).foregroundStyle(.purple)
                Spacer()
                Text(first.name).font(.headline).lineLimit(2)
                Text("\(first.fileCount) files").font(.caption).foregroundStyle(.secondary)
                Text(first.date, style: .relative).font(.caption2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(folderURL(first))
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Label("Recent Extractions", systemImage: "archivebox.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.purple)
                ForEach(entry.items.prefix(3)) { item in
                    Link(destination: folderURL(item)) {
                        HStack {
                            Image(systemName: "folder.fill").foregroundStyle(.purple)
                            Text(item.name).font(.subheadline).lineLimit(1)
                            Spacer()
                            Text("\(item.fileCount)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func folderURL(_ item: RecentExtraction) -> URL {
        var components = URLComponents()
        components.scheme = "rarextractor"
        components.host = "folder"
        components.queryItems = [URLQueryItem(name: "name", value: item.folderName)]
        return components.url ?? URL(string: "rarextractor://home")!
    }
}

// MARK: - Control Center button (iOS 18+)

struct OpenArchiveControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "OpenArchiveControl") {
            ControlWidgetButton(action: OpenArchivePickerIntent()) {
                Label("Open Archive", systemImage: "archivebox")
            }
        }
        .displayName("Open Archive")
        .description("Pick an archive to open in RAR Extractor.")
    }
}
