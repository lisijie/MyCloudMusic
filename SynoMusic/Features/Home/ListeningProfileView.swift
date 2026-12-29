import SwiftUI
import SynoMusicCore

private func listeningTime(_ seconds: Double) -> String {
    Duration.seconds(max(0, seconds.rounded(.down))).formatted(.time(pattern: .hourMinuteSecond))
}

struct ListeningProfileView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var period = ListeningPeriod.month
    @State private var profile: ListeningProfile?
    @State private var failed = false
    @State private var category = 0
    @State private var date = Date()
    @State private var showDay = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Picker("Period", selection: $period) {
                    Text("7 days").tag(ListeningPeriod.week)
                    Text("30 days").tag(ListeningPeriod.month)
                    Text("This year").tag(ListeningPeriod.year)
                    Text("All time").tag(ListeningPeriod.lifetime)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("profilePeriod")
                if failed {
                    Button("Retry") { Task { await load() } }
                } else if let profile {
                    metrics(profile)
                    Divider()
                    rankings(profile)
                    Divider()
                    calendar(profile)
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .padding(16)
        }
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .navigationTitle("Listening profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .navigationDestination(isPresented: $showDay) { ListeningDayView(date: date) }
        .task(id: period) { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        let requested = period
        failed = false
        do {
            let result = try await model.listeningProfile(requested)
            guard !Task.isCancelled, requested == period else { return }
            profile = result
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }

    private func metrics(_ data: ListeningProfile) -> some View {
        let ratio = Double(data.explored) / Double(max(1, data.librarySize))
        return VStack(alignment: .leading, spacing: 14) {
            Label("Listening time", systemImage: "headphones")
                .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            Text(listeningTime(data.seconds))
                .font(.system(size: 36, weight: .bold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
            HStack {
                metric("Plays", data.plays)
                metric("Songs", data.tracks.count)
                metric("Artists", data.artists.count)
                metric("Albums", data.albums.count)
            }
            HStack {
                Text("Library explored")
                Spacer()
                Text("\(data.explored) / \(data.librarySize)").foregroundStyle(.secondary)
                Text(ratio, format: .percent.precision(.fractionLength(1))).bold()
            }
            .font(.subheadline)
            ProgressView(value: ratio).tint(AppTheme.accent)
        }
    }

    private func metric(_ title: LocalizedStringKey, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value, format: .number).font(.headline)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rankings(_ data: ListeningProfile) -> some View {
        let entries = category == 0 ? data.tracks : category == 1 ? data.artists : data.albums
        return VStack(alignment: .leading, spacing: 14) {
            Text("Top 10").font(.headline)
            Picker("Top 10", selection: $category) {
                Text("Songs").tag(0)
                Text("Artists").tag(1)
                Text("Albums").tag(2)
            }.pickerStyle(.segmented)
            if entries.isEmpty {
                Text("No play history yet").foregroundStyle(.secondary)
            }
            ForEach(Array(entries.prefix(10).enumerated()), id: \.element.id) { index, item in
                HStack(spacing: 12) {
                    Text(String(index + 1)).monospacedDigit().bold()
                        .foregroundStyle(index < 3 ? AppTheme.accent : AppTheme.secondaryText(scheme))
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name).font(.subheadline.weight(.medium))
                        if !item.artist.isEmpty { Text(item.artist).font(.caption).foregroundStyle(.secondary) }
                    }
                    .lineLimit(1)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("\(item.plays) plays").font(.subheadline.weight(.medium))
                        Text(listeningTime(item.seconds)).font(.caption).foregroundStyle(.secondary)
                    }.monospacedDigit().fixedSize()
                }
            }
        }
    }

    private func calendar(_ data: ListeningProfile) -> some View {
        let today = Calendar.current.startOfDay(for: Date())
        let peak = max(1, data.days.values.max() ?? 0)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Last 35 days").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 7), spacing: 5) {
                ForEach(-34...0, id: \.self) { offset in
                    if let day = Calendar.current.date(byAdding: .day, value: offset, to: today) {
                        let seconds = data.days[day]
                        Button {
                            date = day
                            showDay = true
                        } label: {
                            Text(day, format: .dateTime.day())
                                .font(.caption.weight(.medium))
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .background(seconds == nil ? AppTheme.elevated(scheme) :
                                    AppTheme.accent.opacity(0.15 + 0.55 * sqrt((seconds ?? 0) / peak)),
                                    in: RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(day, style: .date))
                        .accessibilityValue(Text(listeningTime(seconds ?? 0)))
                    }
                }
            }
            HStack {
                DatePicker("Listening history", selection: $date, in: ...Date(), displayedComponents: .date)
                    .labelsHidden()
                Spacer()
                Button { showDay = true } label: {
                    Label("Listening history", systemImage: "clock.arrow.circlepath")
                }
            }
        }
    }
}

private struct ListeningDayView: View {
    @Environment(AppModel.self) private var model
    let date: Date
    @State private var events: [ListeningProfile.Play]?
    @State private var failed = false

    var body: some View {
        List {
            if failed {
                Button("Retry") { Task { await load() } }
            } else if let events {
                if events.isEmpty { Text("No play history yet").foregroundStyle(.secondary) }
                ForEach(events) { play in
                    HStack {
                        Text(play.date, style: .time).font(.caption).foregroundStyle(.secondary)
                        VStack(alignment: .leading) {
                            Text(play.title).font(.subheadline.weight(.medium))
                            Text(play.artist).font(.caption).foregroundStyle(.secondary)
                        }.lineLimit(1)
                        Spacer()
                        Text(listeningTime(play.seconds)).monospacedDigit().font(.caption)
                    }
                }
            } else { ProgressView() }
        }
        .navigationTitle(date.formatted(date: .long, time: .omitted))
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        failed = false
        do { events = try await model.listeningDay(date) }
        catch { if !Task.isCancelled { failed = true } }
    }
}
