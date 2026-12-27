//
//  LeagueScoresWidget.swift
//  SportsScoresWidget
//
//  "League Scores": the games of a league the person picks, live ones first. This is only the
//  part that needs WidgetKit. What's shown and said is in SportsScores/Widget.
//

import AppIntents
import SwiftUI
import WidgetKit
import os

func probeMemory(_ what: String) {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { _ = task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
    Logger(subsystem: "probe", category: "mem").notice("PROBE \(what, privacy: .public) now \(info.phys_footprint / 1024) KB peak \(info.ledger_phys_footprint_peak / 1024) KB")
}

// MARK: - Choosing the league

struct LeagueEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "League"
    static let defaultQuery = LeagueQuery()

    let id: String
    let name: String

    init(_ league: Sport) {
        id = league.rawValue
        name = league.displayName
    }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct LeagueQuery: EntityStringQuery {
    private var leagues: [LeagueEntity] { Sport.widgetLeagues.map(LeagueEntity.init) }

    func entities(for identifiers: [String]) async throws -> [LeagueEntity] {
        leagues.filter { identifiers.contains($0.id) }
    }

    func entities(matching text: String) async throws -> [LeagueEntity] {
        leagues.filter { $0.name.localizedCaseInsensitiveContains(text) || $0.id.localizedCaseInsensitiveContains(text) }
    }

    func suggestedEntities() async throws -> [LeagueEntity] { leagues }

    func defaultResult() async -> LeagueEntity? { LeagueEntity(LeagueScoresProvider.firstLeague) }
}

struct SelectLeagueIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose a League"
    static let description = IntentDescription("Which league's scores to show.")

    @Parameter(title: "League")
    var league: LeagueEntity?
}

// MARK: - Entries

struct LeagueEntry: TimelineEntry {
    let date: Date
    let league: Sport
    let content: LeagueContent
    var names = TeamNamePreference.full
}

struct LeagueScoresProvider: AppIntentTimelineProvider {
    /// Until another is chosen.
    static let firstLeague = Sport.nfl

    private func league(_ configuration: SelectLeagueIntent) -> Sport {
        configuration.league.flatMap { Sport(rawValue: $0.id) } ?? Self.firstLeague
    }

    /// Made-up scores only in the gallery, where nobody takes them for real ones.
    func placeholder(in context: Context) -> LeagueEntry {
        context.isPreview ? example() : LeagueEntry(date: Date(), league: Self.firstLeague, content: .loading)
    }

    func snapshot(for configuration: SelectLeagueIntent, in context: Context) async -> LeagueEntry {
        if context.isPreview { return example() }
        return await timeline(for: configuration, in: context).entries[0]
    }

    func timeline(for configuration: SelectLeagueIntent, in context: Context) async -> Timeline<LeagueEntry> {
        let now = Date()
        let league = self.league(configuration)
        let settings = WidgetSettings.read()
        probeMemory("start \(league.rawValue) \(context.family) chosen \(configuration.league?.id ?? "none")")
        defer { probeMemory("made \(league.rawValue) \(context.family)"); let f = "\(context.family)"; DispatchQueue.global().asyncAfter(deadline: .now() + 4) { probeMemory("later \(league.rawValue) \(f)") } }
        let board = await LeagueBoardLoader.live(settings).load(league, known: LeagueBoardStore.read(league), now: now)
        if let board, !board.updateFailed { LeagueBoardStore.save(board) }
        probeMemory("loaded \(league.rawValue) \(board?.total ?? -1) games")
        let entries = LeagueTimeline.moments(for: board, now: now).map {
            LeagueEntry(date: $0, league: league, content: board.map(LeagueContent.board) ?? .failed, names: settings.teamNames)
        }
        return Timeline(entries: entries, policy: .after(LeagueTimeline.nextUpdate(for: board, now: now)))
    }

    private func example() -> LeagueEntry {
        let now = Date()
        return LeagueEntry(date: now, league: .nfl, content: .board(.example(now: now)), names: WidgetSettings.read().teamNames)
    }
}

// MARK: - The widget

struct LeagueScoresWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "LeagueScores", intent: SelectLeagueIntent.self, provider: LeagueScoresProvider()) { entry in
            LeagueScoresEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("League Scores")
        .description("Scores for a league you pick, live games first.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct LeagueScoresEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: LeagueEntry

    var body: some View {
        LeagueScoresView(league: entry.league, content: entry.content, names: entry.names, now: entry.date, size: size)
            .widgetURL(WidgetLink.league(entry.league).url)
    }

    private var size: LeagueScoresView.Size {
        switch family {
        case .systemSmall:  return .small
        case .systemMedium: return .medium
        default:            return .large
        }
    }
}
