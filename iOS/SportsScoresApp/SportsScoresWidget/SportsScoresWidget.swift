//
//  SportsScoresWidget.swift
//  SportsScoresWidget
//
//  The Home Screen and Lock Screen widgets: favorite teams with their live, last and next
//  games. "Favorite Team" is one team, the first favorite unless another is chosen, and
//  "Favorite Teams" is as many as fit. "League Scores" is in LeagueScoresWidget.swift.
//
//  This is only the part that needs WidgetKit. What's shown and said is in
//  SportsScores/Widget, which the app builds too so that the tests reach it.
//

import AppIntents
import SwiftUI
import WidgetKit

@main
struct SportsScoresWidgets: WidgetBundle {
    var body: some Widget {
        FavoriteTeamsWidget()
        FavoriteTeamWidget()
        LeagueScoresWidget()
    }
}

// MARK: - Entries

struct FavoritesEntry: TimelineEntry {
    let date: Date
    let content: FavoritesContent
}

/// What both widgets do to get their entries.
enum FavoriteEntries {

    static func timeline(only chosen: String? = nil, one: Bool = false) async -> Timeline<FavoritesEntry> {
        let now = Date()
        let favorites: [FavoriteTeam]
        switch FavoritesShare.read() {
        case .neverShared:
            // The app redraws the widget when it shares.
            return Timeline(entries: [FavoritesEntry(date: now, content: .openApp)], policy: .after(now.addingTimeInterval(3600)))
        case .unavailable:
            return Timeline(entries: [FavoritesEntry(date: now, content: .locked)], policy: .after(now.addingTimeInterval(15 * 60)))
        case .teams(let teams) where teams.isEmpty:
            return Timeline(entries: [FavoritesEntry(date: now, content: .noFavorites)], policy: .never)
        case .teams(let teams):
            favorites = teams
        }

        let wanted = one ? [favorites.first { $0.widgetKey == chosen } ?? favorites[0]]
                         : Array(favorites.prefix(FavoriteSnapshotLoader.mostTeams))
        var known = FavoriteSnapshotStore.read()
        var loader = FavoriteSnapshotLoader.live
        loader.didLoad = { FavoriteSnapshotStore.save([$0.team.widgetKey: $0], favorites: favorites) }
        let snapshots = await loader.load(wanted, known: &known, now: now)

        let content = FavoritesContent.teams(snapshots, more: one ? 0 : favorites.count - wanted.count)
        let entries = FavoriteTimeline.moments(for: snapshots, now: now).map { FavoritesEntry(date: $0, content: content) }
        return Timeline(entries: entries, policy: .after(FavoriteTimeline.nextUpdate(for: snapshots, now: now)))
    }

    /// For the widget gallery, which wants something at once: the person's own teams if the
    /// widget has them already, and otherwise an example.
    /// Outside the gallery, where nobody should hear made-up scores, it says it's loading.
    static func preview(one: Bool, inGallery: Bool = true) -> FavoritesEntry {
        let now = Date()
        if case .teams(let favorites) = FavoritesShare.read() {
            let known = FavoriteSnapshotStore.read()
            let snapshots = favorites.prefix(one ? 1 : FavoriteSnapshotLoader.mostTeams).compactMap { known[$0.widgetKey] }
            if !snapshots.isEmpty {
                return FavoritesEntry(date: now, content: .teams(Array(snapshots), more: 0))
            }
        }
        guard inGallery else { return FavoritesEntry(date: now, content: .loading) }
        return FavoritesEntry(date: now, content: .teams(Array(FavoriteSnapshot.examples(now: now).prefix(one ? 1 : 3)), more: 0))
    }
}

// MARK: - Favorite Teams

struct FavoriteTeamsProvider: TimelineProvider {
    func placeholder(in context: Context) -> FavoritesEntry { FavoriteEntries.preview(one: false, inGallery: context.isPreview) }

    func getSnapshot(in context: Context, completion: @escaping (FavoritesEntry) -> Void) {
        if context.isPreview { return completion(FavoriteEntries.preview(one: false)) }
        Task { completion(await FavoriteEntries.timeline().entries[0]) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FavoritesEntry>) -> Void) {
        Task { completion(await FavoriteEntries.timeline()) }
    }
}

struct FavoriteTeamsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FavoriteTeams", provider: FavoriteTeamsProvider()) { entry in
            FavoriteTeamsView(content: entry.content, now: entry.date)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Favorite Teams")
        .description("Live scores, last results and next games for your favorite teams.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

// MARK: - Favorite Team

struct FavoriteTeamEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Favorite Team"
    static let defaultQuery = FavoriteTeamQuery()

    /// `widgetKey`
    let id: String
    let name: String
    let sport: String

    init(_ team: FavoriteTeam) {
        id = team.widgetKey
        name = team.displayName
        sport = team.sport.displayName
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(sport)")
    }
}

struct FavoriteTeamQuery: EntityQuery {
    private var favorites: [FavoriteTeamEntity] {
        guard case .teams(let teams) = FavoritesShare.read() else { return [] }
        return teams.map(FavoriteTeamEntity.init)
    }

    func entities(for identifiers: [String]) async throws -> [FavoriteTeamEntity] {
        favorites.filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [FavoriteTeamEntity] { favorites }
}

struct SelectFavoriteTeamIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose a Team"
    static let description = IntentDescription("Which favorite team to show. With none chosen, it's the first one.")

    @Parameter(title: "Team")
    var team: FavoriteTeamEntity?
}

struct FavoriteTeamProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FavoritesEntry { FavoriteEntries.preview(one: true, inGallery: context.isPreview) }

    func snapshot(for configuration: SelectFavoriteTeamIntent, in context: Context) async -> FavoritesEntry {
        if context.isPreview { return FavoriteEntries.preview(one: true) }
        return await timeline(for: configuration, in: context).entries[0]
    }

    func timeline(for configuration: SelectFavoriteTeamIntent, in context: Context) async -> Timeline<FavoritesEntry> {
        await FavoriteEntries.timeline(only: configuration.team?.id, one: true)
    }
}

struct FavoriteTeamWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "FavoriteTeam", intent: SelectFavoriteTeamIntent.self,
                               provider: FavoriteTeamProvider()) { entry in
            FavoriteTeamEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Favorite Team")
        .description("One favorite team's live score, last result and next game.")
        .supportedFamilies([.systemSmall, .accessoryRectangular])
    }
}

private struct FavoriteTeamEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FavoritesEntry

    var body: some View {
        Group {
            if family == .accessoryRectangular {
                FavoriteTeamLockView(content: entry.content, now: entry.date)
            } else {
                FavoriteTeamView(content: entry.content, now: entry.date)
            }
        }
        .widgetURL(link)
    }

    private var link: URL? {
        guard case .teams(let snapshots, _) = entry.content else { return nil }
        return snapshots.first.map { WidgetLink.url(for: $0.team) }
    }
}
