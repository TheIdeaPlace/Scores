//
//  FavoritesShare.swift
//  SportsScores
//
//  The favorite teams, where the widget can read them. A widget is a program of its own and
//  can't see the app's UserDefaults, so the app leaves a copy in the keychain access group
//  both are signed for (SportsScores.entitlements).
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

    private static let item: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: "com.sportsscores.favorites",
        kSecAttrAccount: "favoriteTeams",
        kSecUseDataProtectionKeychain: true,
    ]

    static func read() -> Reading {
        var query = item
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var found: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &found) {
        case errSecSuccess:
            guard let data = found as? Data,
                  let teams = try? JSONDecoder().decode([FavoriteTeam].self, from: data) else { return .neverShared }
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
        let status = SecItemUpdate(item as CFDictionary, [kSecValueData: data] as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        var new = item
        new[kSecValueData] = data
        // The Lock Screen's widget is read while the phone is locked.
        new[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(new as CFDictionary, nil) == errSecSuccess
    }
}
