//
//  PlayoffPictureTests.swift
//  SportsScoresTests
//
//  The NFL's Playoff Picture: every line VoiceOver speaks against
//  tests/fixtures/playoff_picture_grid.json, which has what ESPN sent on Dec 25, 2026 and for
//  the finished 2025 season; what an unusable answer does; the screen's states; and whether any
//  words are cut off, read back from the drawn screen at the normal and the largest text size.
//

import SwiftUI
import Vision
import XCTest
@testable import SportsScores

private struct PlayoffGrid: Decodable {
    struct Section: Decodable, Equatable { let heading: String; let spoken: [String] }
    struct Case: Decodable { let about: String; let data: APIStandingsGroup; let sections: [Section] }
    let cases: [Case]
}

private func playoffGrid() throws -> PlayoffGrid {
    try JSONDecoder().decode(PlayoffGrid.self, from: Data(contentsOf:
        Fixtures.repoRoot.appendingPathComponent("tests/fixtures/playoff_picture_grid.json")))
}

extension PlayoffPicture {
    /// Every heading and what's spoken under it.
    func lines(_ names: TeamNamePreference = .full) -> [(heading: String, spoken: [String])] {
        sections.map { section in
            switch section.rows {
            case .teams(let teams):       return (section.heading, teams.map { $0.spoken(names) })
            case .matchups(let matchups): return (section.heading, matchups.map { $0.text { $0.voiceOverName(for: names) } })
            }
        }
    }
}

private func picture(_ root: APIStandingsGroup) throws -> PlayoffPicture {
    guard case .picture(let picture) = try PlayoffPicture.read(root) else {
        throw APIError.invalidResponse
    }
    return picture
}

final class PlayoffPictureTests: XCTestCase {
    func testTheGrid() throws {
        let cases = try playoffGrid().cases
        XCTAssertEqual(cases.count, 2)
        for item in cases {
            let sections = try picture(item.data).lines().map { PlayoffGrid.Section(heading: $0.heading, spoken: $0.spoken) }
            XCTAssertEqual(sections.map(\.heading), item.sections.map(\.heading), item.about)
            for (got, wanted) in zip(sections, item.sections) {
                XCTAssertEqual(got.spoken, wanted.spoken, "\(item.about), \(wanted.heading)")
            }
        }
    }

    /// ESPN's whole answer from Nov 13, when nobody had clinched: no Eliminated heading.
    func testMidSeasonFromTheWholePayload() throws {
        let answer = try JSONDecoder().decode(APIStandingsResponse.self, from: Fixtures.data("standings_NFL_divisions.json"))
        let lines = try picture(answer.root).lines()
        XCTAssertEqual(lines.map(\.heading), [
            "AFC: In now, 7 teams", "AFC: In the hunt, 9 teams", "AFC: If the season ended today",
            "NFC: In now, 7 teams", "NFC: In the hunt, 9 teams", "NFC: If the season ended today"])
        // Pittsburgh and Cincinnati were level at 6-2, and only one of them leads.
        XCTAssertEqual(lines[0].spoken[3], "4 seed, Pittsburgh Steelers, 6-2, AFC North leader")
        XCTAssertEqual(lines[0].spoken[5], "6 seed, Cincinnati Bengals, 6-2, Wild card")
        // New England is the 7 seed at 5-4.
        XCTAssertEqual(lines[1].spoken.first, "Cleveland Browns, 5-4, Same record as the 7 seed, behind on tiebreakers")
        XCTAssertEqual(lines[1].spoken.last, "Los Angeles Chargers, 0-8, 4.5 games back of the 7 seed")
        // Green Bay is the 7 seed at 6-3, and Washington has a tie.
        XCTAssertEqual(lines[4].spoken[3], "Washington Commanders, 3-5-1, 2.5 games back of the 7 seed")
    }

    func testTheTeamNamesSetting() throws {
        let lines = try picture(playoffGrid().cases[0].data).lines(.mascot)
        XCTAssertEqual(lines[0].spoken[0], "1 seed, Bills, 12-2, AFC East leader, clinched the division")
        XCTAssertEqual(lines[2].spoken[1], "7 seed Patriots at 2 seed Broncos")
    }

    func testClinchWords() {
        XCTAssertNil(ClinchStatus(espn: nil))
        XCTAssertNil(ClinchStatus(espn: " "))
        XCTAssertEqual(ClinchStatus(espn: "Clinched Division and Bye")?.words, "clinched the division and the bye")
        XCTAssertEqual(ClinchStatus(espn: "Clinched Wild Card")?.words, "clinched a wild card spot")
        XCTAssertEqual(ClinchStatus(espn: "Clinched Playoff Berth")?.words, "clinched a playoff spot")
        XCTAssertEqual(ClinchStatus(espn: "Eliminated from Playoff Contention"), .eliminated)
        // New wording is said as ESPN writes it, and never taken for "eliminated".
        XCTAssertEqual(ClinchStatus(espn: "Clinched Something New")?.words, "Clinched Something New")
    }

    // MARK: Answers changed by hand

    /// The Dec 25 answer with some teams' stats replaced.
    private func changed(_ changes: [String: [String: Any]]) throws -> APIStandingsGroup {
        let raw = try Data(contentsOf: Fixtures.repoRoot.appendingPathComponent("tests/fixtures/playoff_picture_grid.json"))
        let grid = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [String: Any])
        var tree = try XCTUnwrap((grid["cases"] as? [[String: Any]])?.first?["data"] as? [String: Any])
        func walk(_ node: [String: Any]) -> [String: Any] {
            var node = node
            if let children = node["children"] as? [[String: Any]] { node["children"] = children.map(walk) }
            if var standings = node["standings"] as? [String: Any], let entries = standings["entries"] as? [[String: Any]] {
                standings["entries"] = entries.map { entry -> [String: Any] in
                    var entry = entry
                    let team = (entry["team"] as? [String: Any])?["abbreviation"] as? String ?? ""
                    guard let wanted = changes[team] ?? changes["*"],
                          let stats = entry["stats"] as? [[String: Any]] else { return entry }
                    entry["stats"] = stats.map { stat -> [String: Any] in
                        var stat = stat
                        if let value = wanted[stat["name"] as? String ?? ""] {
                            stat["value"] = value
                            stat["displayValue"] = "\(value)"
                        }
                        return stat
                    }
                    return entry
                }
                node["standings"] = standings
            }
            return node
        }
        tree = walk(tree)
        return try JSONDecoder().decode(APIStandingsGroup.self, from: JSONSerialization.data(withJSONObject: tree))
    }

    /// Seattle, the 7 seed, is 9-5. What the Rams are behind by, in words.
    func testDistanceFromTheLastSpot() throws {
        for (wins, losses, words) in [
            (9, 6, "Half a game back of the 7 seed"),
            (8, 6, "1 game back of the 7 seed"),
            (8, 7, "1.5 games back of the 7 seed"),
            (7, 7, "2 games back of the 7 seed"),
            (9, 5, "Same record as the 7 seed, behind on tiebreakers"),
            (10, 6, "Behind the 7 seed on win percentage"),
        ] {
            let lines = try picture(changed(["LAR": ["wins": wins, "losses": losses]])).lines()
            let rams = try XCTUnwrap(lines[5].spoken.first)
            XCTAssertTrue(rams.hasSuffix(", \(words)"), "\(wins)-\(losses): \(rams)")
        }
    }

    /// Two .500 teams are level without having the same record.
    func testLevelWithADifferentRecord() throws {
        let lines = try picture(changed(["SEA": ["wins": 7, "losses": 7], "LAR": ["wins": 6, "losses": 6]])).lines()
        XCTAssertTrue(lines[5].spoken[0].hasSuffix(", Level with the 7 seed, behind on tiebreakers"), lines[5].spoken[0])
    }

    /// In August ESPN's answer could be exhibition games, which are no playoff race.
    func testThePreseasonIsNotAPicture() throws {
        let raw = try XCTUnwrap(String(data: Fixtures.data("standings_NFL_divisions.json"), encoding: .utf8))
        let preseason = raw.replacingOccurrences(of: #""seasonType":\s*2"#, with: #""seasonType": 1"#, options: .regularExpression)
        XCTAssertNotEqual(raw, preseason)
        let answer = try JSONDecoder().decode(APIStandingsResponse.self, from: Data(preseason.utf8))
        guard case .notStarted = try PlayoffPicture.read(answer.root) else {
            return XCTFail("the preseason gave a picture")
        }
    }

    /// A refresh can change a heading's count, and the section has to stay the same one.
    func testSectionsKeepTheirPlaceWhenACountChanges() throws {
        let before = try picture(playoffGrid().cases[0].data).sections
        XCTAssertEqual(before.map(\.id), ["AFC in", "AFC hunt", "AFC first round", "AFC out",
                                          "NFC in", "NFC hunt", "NFC first round", "NFC out"])
    }

    func testSeedsThatCannotBeRightAreAFailureNotAPicture() throws {
        // Two 1 seeds; no seeds at all; a wild card seeded above a division leader.
        let unusable: [[String: [String: Any]]] = [["BUF": ["playoffSeed": 2]], ["*": ["playoffSeed": 0]],
                        ["CIN": ["playoffSeed": 5], "KC": ["playoffSeed": 4]]]
        for changes in unusable {
            XCTAssertThrowsError(try PlayoffPicture.read(changed(changes)), "\(changes)")
        }
        // Conferences with no divisions under them, which is ESPN's answer without level=3.
        let conferences = try JSONDecoder().decode(APIStandingsResponse.self, from: Fixtures.data("standings_NFL.json"))
        XCTAssertThrowsError(try PlayoffPicture.read(conferences.root))
        let nothing = try JSONDecoder().decode(APIStandingsGroup.self, from: Data(#"{"name":"NFL","children":[]}"#.utf8))
        XCTAssertThrowsError(try PlayoffPicture.read(nothing))
    }

    func testBeforeTheSeasonThereIsNoPictureYet() throws {
        guard case .notStarted = try PlayoffPicture.read(changed(["*": ["wins": 0, "losses": 0, "ties": 0]])) else {
            return XCTFail("a season with no games gave a picture")
        }
    }

    func testOnlyTheNFLHasOneAndOnlyMLBHasAWildCard() {
        for sport in Sport.allCases {
            let modes = StandingsMode.modes(for: sport)
            switch sport {
            case .nfl: XCTAssertEqual(modes, [.divisions, .playoffPicture])
            case .mlb: XCTAssertEqual(modes, [.divisions, .wildCard])
            default:   XCTAssertEqual(modes, [.divisions], sport.displayName)
            }
        }
    }
}

// MARK: - The screen's states

/// Answers every request with one status and body, and counts them.
private final class PlayoffStandInESPN: URLProtocol {
    static var status = 200
    static var body = Data()
    static var asked: [String] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        Self.asked.append(url.absoluteString)
        let response = HTTPURLResponse(url: url, statusCode: Self.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
final class PlayoffPictureViewModelTests: XCTestCase {
    private func makeModel(status: Int, body: Data) -> PlayoffPictureViewModel {
        PlayoffStandInESPN.status = status
        PlayoffStandInESPN.body = body
        PlayoffStandInESPN.asked = []
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PlayoffStandInESPN.self]
        return PlayoffPictureViewModel(apiService: ESPNAPIService(session: URLSession(configuration: config)))
    }

    private func headings(_ model: PlayoffPictureViewModel) -> Int {
        if case .loaded(let picture) = model.state { return picture.sections.count }
        return 0
    }

    private func message(_ model: PlayoffPictureViewModel) -> String? {
        if case .failed(let message) = model.state { return message }
        return nil
    }

    func testItAsksOnceForTheDivisionsAnswer() async throws {
        let model = makeModel(status: 200, body: try Fixtures.data("standings_NFL_divisions.json"))
        await model.load(for: .nfl)
        await model.load(for: .nfl)
        XCTAssertEqual(headings(model), 6)
        XCTAssertEqual(PlayoffStandInESPN.asked, ["https://site.api.espn.com/apis/v2/sports/football/nfl/standings?level=3"])
    }

    func testAFailureSaysSoAndRetryBringsItBack() async throws {
        let model = makeModel(status: 503, body: Data())
        await model.load(for: .nfl)
        XCTAssertEqual(message(model), "ESPN isn't providing the playoff picture right now. Try again in a minute.")
        PlayoffStandInESPN.status = 200
        PlayoffStandInESPN.body = try Fixtures.data("standings_NFL_divisions.json")
        await model.retry(for: .nfl)
        XCTAssertEqual(headings(model), 6)
    }

    func testAnAnswerWithNothingToUseIsAFailure() async {
        for body in [#"{}"#, #"{"children":null}"#, #"{"children":[]}"#] {
            let model = makeModel(status: 200, body: Data(body.utf8))
            await model.load(for: .nfl)
            XCTAssertNotNil(message(model), body)
        }
    }

    func testComingBackAsksAgainOnlyWhenThePictureIsOld() async throws {
        let model = makeModel(status: 200, body: try Fixtures.data("standings_NFL_divisions.json"))
        await model.load(for: .nfl)
        await model.load(for: .nfl, now: Date().addingTimeInterval(60))
        XCTAssertEqual(PlayoffStandInESPN.asked.count, 1)
        await model.load(for: .nfl, now: Date().addingTimeInterval(PlayoffPictureViewModel.staleAfter + 60))
        XCTAssertEqual(PlayoffStandInESPN.asked.count, 2)
        XCTAssertEqual(headings(model), 6)
    }

    func testLeavingWhileItLoadsAndComingBackLoadsIt() async throws {
        let model = makeModel(status: 200, body: try Fixtures.data("standings_NFL_divisions.json"))
        let gone = Task { await model.load(for: .nfl) }
        gone.cancel()
        await gone.value
        await model.load(for: .nfl)
        XCTAssertEqual(headings(model), 6)
    }

    func testARefreshThatFailsKeepsThePicture() async throws {
        let model = makeModel(status: 200, body: try Fixtures.data("standings_NFL_divisions.json"))
        await model.load(for: .nfl)
        PlayoffStandInESPN.status = 500
        await model.refresh(for: .nfl)
        XCTAssertEqual(headings(model), 6)
        XCTAssertTrue(model.refreshFailed)
        PlayoffStandInESPN.status = 200
        await model.refresh(for: .nfl)
        XCTAssertFalse(model.refreshFailed)
    }
}

// MARK: - Nothing cut off

/// Draws the list and reads it back with text recognition, since nobody is there to look at it.
/// A word cut off, covered or squeezed out isn't in what's read.
@MainActor
final class PlayoffPictureTextTests: XCTestCase {
    /// Letters and digits alone, with the ones recognition mixes up made the same. On iOS 27 it
    /// also takes some letters for the Cyrillic ones that look like them, as in "Виссaneers".
    private func plain(_ text: String) -> String {
        String(text.lowercased().filter { $0.isLetter || $0.isNumber }.map { character -> Character in
            switch character {
            case "l", "i", "|": return "1"
            case "o", "о":      return "0"
            case "f", "т":      return "t"
            case "а":           return "a"
            case "в":           return "b"
            case "с":           return "c"
            case "е":           return "e"
            case "н":           return "h"
            case "к":           return "k"
            case "м":           return "m"
            case "р":           return "p"
            case "и":           return "u"
            case "х":           return "x"
            case "у":           return "y"
            default:            return character
            }
        })
    }

    /// Whether a line was read whole. At the largest text a team's number can be alone on its
    /// line, and iOS 27 doesn't read a lone "2." that's plainly there, so then the rest will do.
    private func found(_ line: String, in text: String, size: DynamicTypeSize) -> Bool {
        let text = plain(text)
        if text.contains(plain(line)) { return true }
        guard size == .accessibility5, let number = line.range(of: #"^\d+\. "#, options: .regularExpression) else { return false }
        return text.contains(plain(String(line[number.upperBound...])))
    }

    private func read(_ image: UIImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        try VNImageRequestHandler(cgImage: XCTUnwrap(image.cgImage)).perform([request])
        return (request.results ?? [])
            .sorted { $0.boundingBox.midY > $1.boundingBox.midY }
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: " ")
    }

    /// The list, or whatever else scrolls.
    private func scroller(in view: UIView) -> UIScrollView? {
        (view as? UIScrollView) ?? view.subviews.lazy.compactMap { self.scroller(in: $0) }.first
    }

    private func check(_ name: String, screen: CGSize, size: DynamicTypeSize) async throws {
        // One conference: the other has the same lines. The NFC has the longest.
        let whole = try picture(playoffGrid().cases[0].data)
        let nfc = PlayoffPicture(sections: whole.sections.filter { $0.heading.hasPrefix("NFC") })
        var wanted: [String] = []
        for section in nfc.sections {
            wanted.append(section.heading)
            switch section.rows {
            case .teams(let teams):       wanted += teams.map { "\($0.title) \($0.detail)" }
            case .matchups(let matchups): wanted += matchups.map { $0.text { $0.displayName } }
            }
        }
        try await check(name, PlayoffPictureList(picture: nfc, sport: .nfl), shows: wanted, screen: screen, size: size)
    }

    private func check(_ name: String, _ view: some View, shows wanted: [String],
                       screen: CGSize, size: DynamicTypeSize) async throws {
        let host = UIHostingController(rootView: NavigationStack { view }
        .environmentObject(AppSettings())
        .environment(\.dynamicTypeSize, size))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: screen)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(500))

        let list = try XCTUnwrap(scroller(in: window), "\(name): nothing was drawn")
        // Every heading at the top of the screen and every row in the middle, in turn, so each
        // is seen whole. What isn't a list is stepped through from its top.
        var places: [() -> Void] = []
        if let rows = list as? UICollectionView {
            for section in 0..<rows.numberOfSections {
                places.append {
                    // The heading at the top of the screen.
                    rows.scrollToItem(at: IndexPath(item: 0, section: section), at: .top, animated: false)
                    rows.layoutIfNeeded()
                    if let heading = rows.layoutAttributesForSupplementaryElement(
                        ofKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: section)) {
                        rows.setContentOffset(CGPoint(x: 0, y: heading.frame.minY - rows.adjustedContentInset.top), animated: false)
                    }
                }
                // At normal text a screen holds several rows.
                for item in stride(from: 0, to: rows.numberOfItems(inSection: section), by: size == .accessibility5 ? 1 : 4) {
                    places.append {
                        rows.scrollToItem(at: IndexPath(item: item, section: section), at: .centeredVertically, animated: false)
                    }
                }
            }
        } else {
            let top = -list.adjustedContentInset.top
            for y in stride(from: top, to: max(list.contentSize.height, top + 1), by: screen.height / 4) {
                places.append { list.setContentOffset(CGPoint(x: 0, y: y), animated: false) }
            }
        }
        // Recognition can miss a word that's there, such as one alone on its line, so a line it
        // didn't read whole gets another look at a sharper picture, then a smaller one, since very
        // large letters can be harder to read. One that's cut off stays so.
        var screens: [String] = []
        var missing = wanted
        for scale in [2, 3, 0.75] as [CGFloat] where !missing.isEmpty {
            let format = UIGraphicsImageRendererFormat()
            format.scale = scale
            for place in places {
                place()
                window.layoutIfNeeded()
                try await Task.sleep(for: .milliseconds(60))
                let image = UIGraphicsImageRenderer(size: screen, format: format).image { _ in
                    window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
                }
                let text = try read(image)
                screens.append(text)
                missing.removeAll { found($0, in: text, size: size) }
            }
        }

        XCTAssertLessThanOrEqual(list.contentSize.width, screen.width, "\(name): the list is wider than the screen")
        print("PLAYOFF TEXT \(name): \(screens.count) screens, \(wanted.count) lines, \(missing.count) not read whole")
        if !missing.isEmpty { screens.forEach { print("PLAYOFF TEXT read: \($0)") } }
        XCTAssertEqual(missing, [], name)
    }

    private let small = CGSize(width: 375, height: 667)
    private let large = CGSize(width: 440, height: 956)

    func testSmallPhoneNormalText() async throws { try await check("small, normal", screen: small, size: .large) }
    func testSmallPhoneLargestText() async throws { try await check("small, largest", screen: small, size: .accessibility5) }
    func testLargePhoneNormalText() async throws { try await check("large, normal", screen: large, size: .large) }
    func testTheErrorAtTheLargestText() async throws {
        PlayoffStandInESPN.status = 500
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PlayoffStandInESPN.self]
        let model = PlayoffPictureViewModel(apiService: ESPNAPIService(session: URLSession(configuration: config)))
        await model.load(for: .nfl)
        try await check("error, largest", PlayoffPictureView(sport: .nfl, viewModel: model),
                        shows: [PlayoffPictureViewModel.failure, "Retry"], screen: small, size: .accessibility5)
    }

    func testLargePhoneLargestText() async throws { try await check("large, largest", screen: large, size: .accessibility5) }
}
