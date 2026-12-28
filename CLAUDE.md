# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

**Scores** is a PyQt6 desktop application for Windows that displays live sports scores, standings, play-by-play, stats, and news. It is built with an accessibility-first philosophy — screen reader support, keyboard-only navigation, and multiple view modes are core features, not afterthoughts.

Current version: see `VERSION` file. Distributed as a standalone `Scores.exe` (~40MB) via GitHub releases.

A companion **iOS app** (SwiftUI, VoiceOver-first) lives in `iOS/SportsScoresApp/`. It shares no code with the Windows app — only the ESPN endpoints and the accessibility conventions — so the two evolve in parallel and features are ported by hand in both directions. See `### iOS App` below.

## Commands

**Run from source:**
```powershell
.venv\Scripts\activate
python scores.py
# Or straight to one screen (--<sport>, --<sport>-teams, --<sport>-standings, --live):
python main.py --mlb
```

**Build distributables:**
```powershell
python build.py
# Output: dist\Scores\ (one-dir, installer input) and dist\Scores.exe (portable)
```

**Build installer:**
```powershell
"C:\Program Files (x86)\Inno Setup 6\ISCC.exe" /DMyAppVersion=0.8.0 installer\scores.iss
# Output: installer\Output\Scores-0.8.0-Setup.exe
```

**Setup dev environment:**
```powershell
python -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
```

**Run tests:**
```powershell
pytest tests/
```

**Test coverage of the whole app** (weekly in CI, Mondays; BUILD_GUIDE.md "Test coverage" has the rules and how to accept a new baseline):
```powershell
gh workflow run coverage.yml                  # measure now; files a coverage-regression issue on a drop
python tools/coverage_check.py cov\coverage.json --accept --measured "main at SHA, DATE, run RUN_ID"
```
`tests/coverage/coveragerc` has its settings; never add a root `.coveragerc`, which would replace the data layer floor's settings in `pyproject.toml`.

**Check the live data feeds** (ESPN, MLB, CFL, fantasy; opens no windows):
```powershell
python tools/validate_espn.py                 # or --league NCAAM
gh workflow run validate-espn.yml             # the same, in GitHub Actions; also runs nightly
```
Add a check here when the app starts relying on a new endpoint or field.

## Architecture

### Entry Points

- `main.py` — CLI argument parser; passes sport selection into the main window
- `scores.py` — The entire UI (9,700+ lines): `QApplication`, main window, all dialogs, all views, refresh logic, keyboard handling
- `version.py` — The version string, single source of truth. The app, the in-app updater and the release workflows all read it; bump it together with the `VERSION` file and the iOS `MARKETING_VERSION`.

### Data Layer

- `espn_api.py` (4,100+ lines) — All network calls. Fetches from ESPN's undocumented API (`site.api.espn.com/apis/site/v2/sports`) and ESPN's fantasy feed (`lm-api-reads.fantasy.espn.com`, the only source for draft ranks/ADP/auction values). Contains per-sport logic for scores, standings, play-by-play, box scores, injuries, news, advanced stats, and the fantasy football cheatsheet. League leaders come from `site.web.api.espn.com/apis/site/v3/sports/{path}/leaders` on both apps, which the iPhone also asks for one team's players with `team=`. Soccer's come from the same `/leaders` with its own season type (type 1, or Liga MX's torneo found by name and dates in the core season's types, `soccer.leaders_season_types`); the iPhone asks the core API only for one soccer team's players, since `/leaders` ignores `team=` there. Team rankings from `statistics/byteam`, and "what season is it" from core `/season` through `core_season`, never the calendar.
- `division_standings.py` — Pure: MLB, NFL, NBA and NHL standings from `/standings?level=3`, the only answer whose games back counts from the division leader (the default one counts from the conference's). The divisions, their names and their teams come from the answer, never a table of abbreviations; teams are ordered by `playoffSeed`, since ESPN lists the NBA's worst first and MLB's in no order. The iPhone's twin is `Models/DivisionStandings.swift`.
- The iPhone's NFL Playoff Picture (`Models/PlayoffPicture.swift`, a choice in Standings) reads the same `level=3` answer: ESPN's `playoffSeed` and the `clincher` stat's `description`. Windows doesn't have it. `tests/fixtures/playoff_picture_grid.json` holds its lines, and `check_nfl_playoff_picture` in `tools/validate_espn.py` checks what it relies on.
- `team_stats.py` — Pure: `byteam` rows to rankings. The direction table for low-is-good stats, the Division I filter, and ranks with ties.
- `box_score.py` — Pure: ESPN's `boxscore` block to the tables the dialog shows. Its docstring lists how the shape differs by sport. `active` does not mean played.
- `on_ice.py` — Pure: who is on the ice in a live NHL game, from the summary's `onIce` ids and its box score's names. The iPhone's twin is `Models/OnIce.swift`. College hockey sends no `onIce`.
- `game_labels.py` — Pure: period names, broadcasts, odds, injured counts, local schedule dates, `scoreboard_today` (last night's date until 5 AM), the Team Hub's record.
- `drive_results.py` — Pure: who scored on a football drive and how many points, from the plays' scores, since ESPN marks a return touchdown on the kicking team's drive and gives no points. Its iOS twin is `Services/DriveResults.swift`, held together by `tests/fixtures/drive_results_grid.json`.
- `postseason.py` — Pure: Bowls & Playoffs headings, by the note headline first and the type id only without one, as the iPhone's `Models/Postseason.swift` does; `tests/fixtures/postseason_grid.json` holds both.
- `soccer.py` — Pure: soccer's `/standings` to its table (one group, MLS's conferences, a cup's league phase or groups, or none at all, in the order of ESPN's rank, since the answer's own order can't be trusted), `/leaders` to the lists to show, which season type to ask (Liga MX's Apertura or Clausura, by date) and the season label. `SOCCER_LEAGUES` is the eleven leagues with these sections; the World Cups have their own dialog.
- `racing.py` — Pure: Formula 1, IndyCar and NASCAR Cup (`RACING_SERIES`, not in `LEAGUES`) from the iPhone's requests: the scoreboard's race weekend (the race is the competition typed Race, never the first session or the event's own status), the season's races from `scoreboard?dates={year}` with the year from that scoreboard, and the standings. Its docstring lists ESPN's racing quirks. `RacingHubDialog` and `RacingSeriesDialog` in `scores.py` show it, reached from Racing on the home list.
- `radio_links.py` — Pure: where to listen to a game, from `radio_links.json` (each team's radio and the league-wide services, keyed by ESPN team id; the college table serves NCAAF, NCAAM and NCAAWB). Only links that open in the browser, never a stream in the app. The iPhone's `Models/RadioLinks.swift` reads its own copy, `iOS/SportsScoresApp/SportsScores/radio_links.json`, which `tests/unit/test_radio_links_data.py` holds byte-equal: edit the root file and copy it. `tools/validate_espn.py` opens every link nightly.
- `cfl.py` — Pure: the CFL from the feed behind cfl.ca's scoreboard (ESPN's CFL stopped at 2022), as the iPhone's `CFLAPIService.swift` reads it: scores by week, East and West standings, teams and each team's season. Reached from CFL on the home list, like Racing.
- `golf.py` — Pure: which state a golf event is in, which event to show when a date has two, and who won. Its iOS twin is `Models/GolfRules.swift`.
- `stat_glossary.py` — Pure: ESPN's definition of a statistic from the glossary that comes with `statistics/byteam`, keyed by category and name (MLB strikeouts as a batter's or a pitcher's), and which category each leader key belongs to. Its iOS twin is `Models/StatGlossary.swift`. Alt+D in Statistics shows it.
- `favorite_card.py` — Pure: a favorite team's card from its schedule (`espn_api.get_favorite_card_schedule`) and, while live, the game's summary: the live or last game, the next one, and the baseball situation. Its iOS twin is `Models/FavoriteCardGames.swift`.
- `team_list.py` — Pure: a league's teams for the Teams screen and the Transactions filter: `/teams?limit=1000`, except NCAAF, NCAAM, NCAAH and NCAAWH, which come from their standings because `/teams` mixes in every division there. The iPhone follows the same split (`Sport.teamListFromStandings`).
- `win_probability.py` and `season_series.py` — Pure: an MLB summary's `winprobability` (by inning, every play, biggest swings) and `seasonseries` (the record counted from the games as of the game viewed, never ESPN's sentence). iOS twins `Models/WinProbability.swift` and `Models/SeasonSeries.swift`.
- `transactions_paging.py` — Pure: how Transactions walks `/transactions` on both apps: one newest-first list, `season=Y` is the calendar year, Go to Month asks `dates=` from January 1 to the month's end, `team=` ignores dates, soccer comes oldest first as transfers, and a stretch ESPN can't give (NFL 2003) is skipped and said. Its iOS twin is `Models/TransactionPaging.swift`.
- Team Hub's Stats tab: `espn_api.get_team_player_leaders` (`/leaders` with `team=`) and `get_team_stat_rankings` (core per-team statistics ranked against byteam by `team_stats.LeagueRanks`; `team_stats.HUB_EXCLUDED` must equal the iPhone's `excluded`).
- `tests/fixtures/espn/` — Real ESPN payloads per sport (`INDEX.txt` says what each shows). Test parsing against these, not hand-made dicts.
- `services/api_service.py` — Thin wrapper around `espn_api.py` with unified error handling
- `services/venue_service.py` — Stadium/venue info
- `services/football_calendar.py` — NFL and NCAAF weeks: the current season's from the scoreboard calendar, any other season's from the core API's `weeks` and `weeks/{n}` (its `text` is the name), as the iPhone does. `prepare_week` fetches on the loader thread; `get_week_label` and `step_week` read only the cache, since the UI thread calls them.
- `services/updater.py` — In-app update check against the GitHub release feed; downloads and launches the installer
- `models/` — `GameData`, `NewsData`, `StandingsData` dataclasses

### UI Components

- `accessible_table.py` (1,000+ lines) — Custom `QTableWidget` subclass powering every data table. Implements three view modes: **Table** (grid), **Quick List** (comma-separated), **Full List** (key: value pairs). Concrete subclasses: `StandingsTable`, `BoxscoreTable`, `InjuryTable`, `LeadersTable`.
- `tab_keys.py` — Pure: which tab a key goes to, type-ahead find, and `MAX_TABS`.
- `pitch_exploration_dialog.py` — Interactive dialog for exploring MLB pitch coordinates with audio feedback
- `dialog_text.py` — `DialogTextOrder`, an app-wide filter that puts each dialog's text after its controls in the accessibility order (nothing moves on screen). JAWS keeps the text above a dialog's first control with the main window and repeated it after every title change once the dialog had closed.
- `popup_menu.py` — `exec_menu`, which every context menu opens through: it selects the first item 50 ms after the menu shows, so JAWS and NVDA speak at once instead of waiting for an arrow key.
- `windows_notifications.py` — `announce()`, the app's spoken messages. `uia_notifier.py` raises them from a hidden child window with its own UIA provider; a notification from `UiaHostProviderFromHwnd` never reaches a screen reader.

### Audio System

- `play_geometry.py` — Pure mapping from ESPN play coordinates to a note, a stereo balance and a spoken location, for basketball (NBA/WNBA/NCAAM/NCAAWB) and hockey (NHL/NCAAH/NCAAWH). No PyQt or winsound import, so it is unit-tested on any platform. **Its iOS twin is `Services/PlayAudioGeometry.swift`; the two must give identical output. `tests/fixtures/play_geometry_grid.json` is the shared reference grid; `tests/unit/test_play_geometry_parity.py` checks the Python side and `PlayAudioGeometryGridTests.swift` the Swift side. Change both in the same commit.** Football and soccer plays carry no coordinates, so they have no audio.
- `play_audio_mapper.py` — `PlayAudioMapper`, the playback layer for the above. Alt+P plays one play, Alt+S the whole period. **Nothing is spoken while a tone plays, on either platform.** The location is part of the play's own accessible text (`AccessibleTextRole` on Windows, the row's accessibility label on iOS) and the located count is part of the period header's, so it is heard on arrival; an announcement at playback time would repeat it and talk over the audio. The only thing said at playback time is that there is nothing to play.
- `simple_audio_mapper.py` — Maps pitch (x, y) coordinates to audio frequencies via `winsound` (MLB)
- `stereo_audio_mapper.py` — Stereo variant with left/right channel positioning for pitch location

### Utilities

- `text_utils.py` — ESPN text cleaning (strips HTML/placeholders from news content)
- `timezone_utils.py` — Converts ESPN UTC times to local timezone
- `exceptions.py` — `ApiError`, `DataModelError`

### Packaging and Release

- `build.py` — Builds both distributables. The installer packages the **one-dir** build, never the one-file exe; the reason is documented at the top of the file.
- `installer/scores.iss` — Inno Setup script. Per-user install into `%LocalAppData%\Programs\Scores`, no elevation, so the in-app updater can install without a UAC prompt.
- `.github/workflows/scores.yml` — Tests, builds, signs (Azure Artifact Signing over GitHub OIDC), packages the installer and publishes the release on a `v*` tag.
- `docs/INSTALLER.md` — How the installer, updater and signing fit together, plus the release checklist.

### iOS App

Lives entirely in `iOS/SportsScoresApp/` (Xcode project, SwiftUI). Nothing in the Python app reads from it, and the app itself reads nothing from the Python app — `pytest` and `build.py` ignore the directory completely. Its tests do read the shared `tests/fixtures/`, so a fixture change can fail them.

- `SportsScores/Services/ESPNAPIService.swift` — the iOS equivalent of `espn_api.py`. When you fix an ESPN data quirk on one platform, check whether the other needs the same fix; this has been the main source of drift.
- **Both apps use the same data sources wherever they can.** If that loses some data, file an issue for what's lost rather than keeping two sources. Rules that must match are held to shared files in `tests/fixtures/`, with a test on each side: `play_geometry_grid.json`, `leader_display_grid.json`, `leader_lists_grid.json`, `soccer_grid.json`, `team_stat_directions.json`, `venues_grid.json`, `failed_request_wording.json`, `radio_links_grid.json`, `drive_results_grid.json`, `postseason_grid.json`, `on_ice_grid.json`, `scoreboard_date_grid.json`, `racing_grid.json`, `cfl_grid.json`, `golf_grid.json`, `stat_glossary_grid.json`, `favorite_card_grid.json`, `team_list_sources.json`, `win_probability_grid.json`, `season_series_grid.json`, `transactions_paging_grid.json`, `team_hub_stats_grid.json` and `division_standings_grid.json`.
- `SportsScoresWidget/` — the favorite teams and League Scores widgets, an extension with its own bundle id (`com.sportsscores.app.widget`). It holds only the WidgetKit part. What's shown, said and fetched is in `SportsScores/Widget/`, which both targets build so the tests reach it, and the extension also builds the models and services `ESPNAPIService` needs: a new file there that they use must be added to both targets. Favorites, and the settings the widgets go by, reach it through a shared keychain group (`FavoritesShare.swift`), since App Store Connect's API can't set up an App Group.
- `SportsScoresTests/` — XCTest target: the real models on the real ESPN fixtures, the shared play audio grid, and a check that no scoreboard request uses a date range. Runs on a Mac only, in the workflow below.
- `.github/workflows/ios-build-check.yml` — simulator build and tests, runs on `main` for changes under `iOS/**` and `tests/fixtures/**`. No signing, no secrets.
- `.github/workflows/ios-release.yml` — runs on the same `v*` tags as the Windows release (and by manual dispatch); archives on a macOS runner and uploads to TestFlight. Needs the five App Store Connect secrets listed in `.github/workflows/README-ios-release.md`.

Both apps share one version: `VERSION` drives the Windows build and the iOS marketing version, and one `v*` tag releases both. The iOS build number is one more than the highest build App Store Connect already has for the app, or the commit count if that is higher (`iOS/SportsScoresApp/scripts/next_build_number.py`; the commit count alone repeats after a squash merge). Keep `MARKETING_VERSION` in `iOS/SportsScoresApp/project.yml` and `project.pbxproj` equal to `VERSION`; `tests/unit/test_version_sync.py` enforces it.

A four-part version (e.g. `0.9.9.1`) is a Windows-only patch release: the iOS project keeps the three-part version it shipped at (App Store marketing versions allow only three parts), and `ios-release.yml` skips the build for that tag. The next release of both apps moves to the next three-part version.

The iOS app previously lived on a separate `iOS` branch that also carried a stale copy of the Windows app. That branch is retired; its history is preserved at the `ios-branch-archive` tag.

## Key Patterns

**Sports supported:** MLB, NFL, NBA, NHL, WNBA, NCAAF, NCAAM, NCAAWB, NCAAH, NCAAWH, Soccer, Golf, racing (Formula 1, IndyCar, NASCAR Cup) and the CFL. ESPN sport/league slugs are used as identifiers throughout (e.g., `"baseball/mlb"`, `"football/nfl"`).

**Accessibility view modes:** `accessible_table.py` controls three view modes toggled via Alt+V / Alt+T / Alt+Q / Alt+F. When modifying any table/standings/stats display, verify all three modes render correctly.

**Window titles** are set dynamically throughout `scores.py` to give screen readers hierarchical context (e.g., `"Yankees vs Red Sox - MLB - Sports Scores"`). Maintain this pattern when adding new views or dialogs.

**A failed request says so.** A timeout, a 5xx or anything else unexpected raises `ApiError` with a plain sentence, so the screen can say to try again; only an honest empty answer reads as no data. Empty and failed mustn't look the same, and raw `requests` text mustn't reach a screen reader. `tests/unit/replay/test_known_gaps.py` holds the gaps left, as strict xfails.

**Play-by-play parsing** is sport-specific and lives entirely in `espn_api.py`. MLB play-by-play uses ESPN's `summaryType` field (`S`=scoring, `I`=inning marker, `N`=substitution) and has several workarounds for ESPN data quirks documented in recent commits.

**Accessible table focus:** the `AccessibleTable` wrapper takes no focus; the view inside does. Make tab areas with `make_tab_area`, never `QTabWidget()`, and call `_focus_once_active` to focus a dialog's table, since Windows gives the first widget focus as a dialog activates.

**Tab areas:** 8 tabs or fewer stay tabs, and more become a list, through `make_tab_area` (Kelly's rule). A list stands alone: Enter opens a row's table in its place, and Escape comes back. A list and a table never share a screen. Both have Home, End, wrapping arrows and type-ahead find. JAWS reading a tab twice is known and accepted.

**No test framework for UI** — UI correctness is verified manually. `tests/` covers data parsing and utility functions.

## Reference

- `TheBench/ESPN_API_GUIDE.md` — Comprehensive documentation of the ESPN API endpoints used
- `TheBench/TECHNICAL_GUIDE.md` — Architecture reference with more detail
- `CHANGELOG.md` — Version history
