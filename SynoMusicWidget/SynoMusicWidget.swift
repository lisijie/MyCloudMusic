import SwiftUI
import WidgetKit

struct QuickPlayEntry: TimelineEntry {
    let date: Date
}

struct QuickPlayProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuickPlayEntry { QuickPlayEntry(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (QuickPlayEntry) -> Void) {
        completion(QuickPlayEntry(date: Date()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<QuickPlayEntry>) -> Void) {
        completion(Timeline(entries: [QuickPlayEntry(date: Date())], policy: .after(Date().addingTimeInterval(3600))))
    }
}

struct SynoMusicWidget: Widget {
    let kind = "SynoMusicWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QuickPlayProvider()) { _ in
            QuickPlayWidgetView()
        }
        .configurationDisplayName("NanoMusic")
        .description("Play your daily recommendation, liked songs, or smart shuffle.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct QuickPlayWidgetView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("NanoMusic").font(.headline)
            HStack(spacing: 8) {
                action("Daily", "calendar", "dailyMix")
                action("Liked", "heart.fill", "favorites")
                action("Roam", "shuffle", "roam")
            }
            Spacer(minLength: 0)
        }
        .padding()
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private func action(_ title: LocalizedStringKey, _ icon: String, _ command: String) -> some View {
        Link(destination: URL(string: "nanomusic://play?command=(command)")!) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.caption2).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
        }
    }
}

@main
struct SynoMusicWidgetBundle: WidgetBundle {
    var body: some Widget { SynoMusicWidget() }
}
