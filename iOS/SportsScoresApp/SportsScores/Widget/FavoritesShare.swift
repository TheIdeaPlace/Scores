//
//  FavoritesShare.swift
//  SportsScores
//
//  The favorite teams, and the settings that change what the widgets show or say, where the
//  widgets can read them. A widget is a program of its own and can't see the app's
//  UserDefaults, so the app leaves a copy in the keychain access group both are signed for
//  (SportsScores.entitlements).
//
//  An App Group is the usual way to share, but only the developer website or Xcode can tie
//  one to an app: App Store Connect's API can't, and releases are signed through that. A
//  keychain group needs nothing set up. It's the only group either target lists, so it's the
//  default one and never has to be named here.
//

import Foundation
import Security

enum FavoritesShare {

    enum Reading: Equatable {
        case teams([FavoriteTeam])
        /// The app hasn't been opened since it learned to share.
        case neverShared
        /// The keychain won't answer, as before the first unlock after a restart.
        case unavailable
    }

    private static let item = SharedItem(account: "favoriteTeams")

    static func read() -> Reading {
        let (status, data) = item.read()
        switch status {
        case errSecSuccess:
            guard let data, let teams = try? JSONDecoder().decode([FavoriteTeam].self, from: data) else { return .neverShared }
            return .teams(teams)
        case errSecItemNotFound:
            return .neverShared
        default:
            return .unavailable
        }
    }

    /// Leaves the teams for the widget. True when that changed what was there.
    @discardableResult
    static func save(_ teams: [FavoriteTeam]) -> Bool {
        guard read() != .teams(teams), let data = try? JSONEncoder().encode(teams) else { return false }
        return item.save(data)
    }
}

/// The app's settings that the league widget goes by.
struct WidgetSettings: Codable, Equatable {
    var teamNames: TeamNamePreference = .full
    var collegeFootball: NCAAFCoverage = .allDivisionI

    private static let item = SharedItem(account: "widgetSettings")

    /// What the app last shared, or its defaults.
    static func read() -> WidgetSettings {
        item.read().data.flatMap { try? JSONDecoder().decode(WidgetSettings.self, from: $0) } ?? WidgetSettings()
    }

    /// Leaves them for the widget. True when that changed what was there.
    @discardableResult
    func save() -> Bool {
        guard Self.read() != self, let data = try? JSONEncoder().encode(self) else { return false }
        return Self.item.save(data)
    }
}

extension TeamNamePreference: Codable {}
extension NCAAFCoverage: Codable {}

/// One thing in the keychain group.
private struct SharedItem {
    let account: String

    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword,
         kSecAttrService: "com.sportsscores.favorites",
         kSecAttrAccount: account,
         kSecUseDataProtectionKeychain: true]
    }

    func read() -> (status: OSStatus, data: Data?) {
        var query = self.query
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        return (status, found as? Data)
    }

    func save(_ data: Data) -> Bool {
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData: data] as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        var new = query
        new[kSecValueData] = data
        // The Lock Screen's widget is read while the phone is locked.
        new[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(new as CFDictionary, nil) == errSecSuccess
    }
}
