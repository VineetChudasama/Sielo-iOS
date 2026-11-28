import Foundation
import Combine
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore
import SieloCoreModels
import SieloCoreDatabase
import SieloCoreAudio

/// Mirrors app/core/sync/CloudSyncManager.kt:
/// Syncs 9 sub-documents under sielo_users/{userKey}/data/* and listens for remote desktop playback.
@MainActor
public final class CloudSyncManager: ObservableObject {
    @Published public private(set) var isRestoring: Bool = false

    private let database: SieloDatabase
    private let playlistsRepository: UserPlaylistsRepository
    private let settingsRepository: SettingsRepository
    private let playerManager: PlayerManager
    private var firestore: Firestore? {
        FirebaseApp.app() != nil ? Firestore.firestore() : nil
    }

    public var currentUserProvider: (() -> UserProfile?)?
    public var onProfileRestored: ((UserProfile) -> Void)?

    private var syncTask: Task<Void, Never>?
    private var telemetryTask: Task<Void, Never>?
    private var playbackListener: ListenerRegistration?

    public init(
        database: SieloDatabase,
        playlistsRepository: UserPlaylistsRepository,
        settingsRepository: SettingsRepository,
        playerManager: PlayerManager
    ) {
        self.database = database
        self.playlistsRepository = playlistsRepository
        self.settingsRepository = settingsRepository
        self.playerManager = playerManager
        startPeriodicLoops()
    }

    deinit {
        playbackListener?.remove()
        syncTask?.cancel()
        telemetryTask?.cancel()
    }

    private func resolveUserKey(for profile: UserProfile?) -> String? {
        if FirebaseApp.app() != nil, let uid = Auth.auth().currentUser?.uid, !uid.isEmpty { return uid }
        if let id = profile?.id, !id.isEmpty { return id }
        return profile?.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func dataCollection(for userKey: String) -> CollectionReference? {
        firestore?.collection("sielo_users").document(userKey).collection("data")
    }

    // MARK: - Full Backup & Restore

    public func backupAll(profile: UserProfile) async {
        guard profile.provider != .guest, !isRestoring,
              let key = resolveUserKey(for: profile),
              let col = dataCollection(for: key) else { return }

        // 1. data/profile
        let favs = (try? await database.favorites.getAllFavoritesList()) ?? []
        let history = (try? await database.listeningHistory.getAllHistoryList(limit: 1500)) ?? []
        let totalTime = history.reduce(0) { $0 + $1.durationPlayedMs }

        let profileData: [String: Any] = [
            "id": profile.id,
            "name": profile.name,
            "email": profile.email,
            "photoUrl": profile.photoUrl as Any,
            "bio": profile.bio as Any,
            "username": profile.username as Any,
            "provider": profile.provider.rawValue,
            "hasCompletedOnboarding": profile.hasCompletedOnboarding,
            "favoriteArtists": profile.favoriteArtists,
            "favoriteGenres": profile.favoriteGenres,
            "artistTasteWeights": profile.artistTasteWeights,
            "genreTasteWeights": profile.genreTasteWeights,
            "totalStreams": history.count,
            "streamCount": history.count,
            "likedCount": favs.count,
            "appVersion": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "12.0.0",
            "deviceModel": "iPhone",
            "createdAt": profile.createdAt,
            "lastSyncedAt": Int64(Date().timeIntervalSince1970 * 1000)
        ]
        try? await col.document("profile").setData(profileData, merge: true)

        // 2. data/library
        let favMaps = favs.map {
            [
                "id": $0.id,
                "title": $0.title,
                "artist": $0.artist,
                "thumbnailUrl": $0.thumbnailUrl as Any,
                "addedAt": $0.addedAt
            ] as [String: Any]
        }
        try? await col.document("library").setData(["favorites": favMaps], merge: true)

        // 3. data/playlists (Android-compatible "playlists" array)
        let playlistMaps: [[String: Any]] = playlistsRepository.customPlaylistsOnly().map { p in
            [
                "id": p.id,
                "title": p.title,
                "description": p.description,
                "coverUrl": p.coverUrl as Any,
                "createdAt": p.createdAt,
                "syncUrl": p.syncUrl as Any,
                "syncSource": p.syncSource as Any,
                "lastSyncedAt": p.lastSyncedAt as Any,
                "autoSyncEnabled": p.autoSyncEnabled,
                "tracks": p.tracks.map { t in
                    [
                        "id": t.id,
                        "title": t.title,
                        "artist": t.artist,
                        "album": t.album as Any,
                        "durationSeconds": t.durationSeconds,
                        "thumbnailUrl": t.thumbnailUrl as Any,
                        "isExplicit": t.isExplicit
                    ] as [String: Any]
                }
            ]
        }
        try? await col.document("playlists").setData(["playlists": playlistMaps], merge: true)

        // 4. data/history & data/stats (Android-compatible "events" array, merged with cloud)
        var mergedHistory = history
        if let existingDoc = try? await col.document("history").getDocument(),
           let cloudEvents = existingDoc.data()?["events"] as? [[String: Any]] {
            let localKeys = Set(history.map { "\($0.songId)_\($0.timestampMs)" })
            for raw in cloudEvents {
                if let parsed = Self.parseListeningEvent(raw),
                   !localKeys.contains("\(parsed.songId)_\(parsed.timestampMs)") {
                    mergedHistory.append(parsed)
                }
            }
            mergedHistory.sort { $0.timestampMs > $1.timestampMs }
        }
        let eventMaps: [[String: Any]] = mergedHistory.prefix(1500).map { ev in
            [
                "songId": ev.songId,
                "songTitle": ev.songTitle,
                "artistName": ev.artistName,
                "albumName": ev.albumName as Any,
                "thumbnailUrl": ev.thumbnailUrl as Any,
                "timestampMs": ev.timestampMs,
                "durationPlayedMs": ev.durationPlayedMs,
                "songDurationMs": ev.songDurationMs,
                "hourOfDay": ev.hourOfDay,
                "dayOfWeek": ev.dayOfWeek,
                "month": ev.month,
                "year": ev.year,
                "completed": ev.completed
            ]
        }
        try? await col.document("history").setData(["events": eventMaps], merge: true)
        try? await col.document("stats").setData([
            "totalListeningTimeMs": mergedHistory.reduce(0) { $0 + $1.durationPlayedMs },
            "totalStreams": mergedHistory.count
        ], merge: true)

        // 5. data/search_history
        let searches = (try? await database.searchHistory.getAllSearchQueries()) ?? []
        let searchMaps = searches.prefix(30).map { ["query": $0.query, "timestampMs": $0.timestampMs] as [String: Any] }
        try? await col.document("search_history").setData(["queries": searchMaps], merge: true)

        // 6. data/settings
        try? await col.document("settings").setData(settingsRepository.getSettingsMap(), merge: true)

        // 7. data/playback
        await backupPlayback(userKey: key)
    }

    public func restoreUserData(profile: UserProfile) async {
        guard profile.provider != .guest,
              let primaryKey = resolveUserKey(for: profile) else { return }
        isRestoring = true
        defer { isRestoring = false }

        // Check primary UID key, or fallback to legacy lowercase email key (matches Android CloudSyncManager.kt)
        var activeKey = primaryKey
        let cleanEmail = profile.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let primaryProfileDoc = try? await dataCollection(for: primaryKey)?.document("profile").getDocument(),
           primaryProfileDoc.exists != true,
           primaryKey != cleanEmail,
           let emailProfileDoc = try? await dataCollection(for: cleanEmail)?.document("profile").getDocument(),
           emailProfileDoc.exists == true {
            activeKey = cleanEmail
        }

        guard let col = dataCollection(for: activeKey) else { return }

        // 1. Restore profile & taste weights
        if let pDoc = try? await col.document("profile").getDocument(),
           let pData = pDoc.data() {
            var updated = profile
            if let name = pData["name"] as? String, !name.isEmpty { updated.name = name }
            if let photo = pData["photoUrl"] as? String { updated.photoUrl = photo }
            if let bio = pData["bio"] as? String { updated.bio = bio }
            if let username = pData["username"] as? String { updated.username = username }
            if let onboarded = pData["hasCompletedOnboarding"] as? Bool { updated.hasCompletedOnboarding = onboarded }
            if let favArtists = pData["favoriteArtists"] as? [String] { updated.favoriteArtists = favArtists }
            if let favGenres = pData["favoriteGenres"] as? [String] { updated.favoriteGenres = favGenres }
            if let aWeights = pData["artistTasteWeights"] as? [String: Int] { updated.artistTasteWeights = aWeights }
            if let gWeights = pData["genreTasteWeights"] as? [String: Int] { updated.genreTasteWeights = gWeights }
            onProfileRestored?(updated)
        }

        // 2. Restore library favorites
        if let doc = try? await col.document("library").getDocument(),
           let favs = doc.data()?["favorites"] as? [[String: Any]] {
            let entities = favs.compactMap { item -> FavoriteTrackEntity? in
                guard let id = item["id"] as? String,
                      let title = item["title"] as? String,
                      let artist = item["artist"] as? String else { return nil }
                return FavoriteTrackEntity(
                    id: id,
                    title: title,
                    artist: artist,
                    thumbnailUrl: item["thumbnailUrl"] as? String,
                    addedAt: (item["addedAt"] as? Int64) ?? Int64(Date().timeIntervalSince1970 * 1000)
                )
            }
            try? await database.favorites.insertFavorites(entities)
        }

        // 3. Restore custom playlists (Android "playlists" array + legacy "playlistsJson")
        if let doc = try? await col.document("playlists").getDocument(), let data = doc.data() {
            if let rawList = data["playlists"] as? [[String: Any]] {
                let parsed = rawList.compactMap(Self.parseUserPlaylist)
                playlistsRepository.replaceSyncedPlaylists(parsed)
            } else if let jsonStr = data["playlistsJson"] as? String,
                      let jsonData = jsonStr.data(using: .utf8),
                      let decoded = try? JSONDecoder().decode([UserPlaylist].self, from: jsonData) {
                playlistsRepository.replaceSyncedPlaylists(decoded)
            }
        }

        // 4. Restore listening history (merge without duplicating)
        if let doc = try? await col.document("history").getDocument(),
           let rawEvents = doc.data()?["events"] as? [[String: Any]] {
            let existing = (try? await database.listeningHistory.getAllHistoryList(limit: 1500)) ?? []
            let existingKeys = Set(existing.map { "\($0.songId)_\($0.timestampMs)" })
            let newEvents = rawEvents.compactMap(Self.parseListeningEvent).filter {
                !existingKeys.contains("\($0.songId)_\($0.timestampMs)")
            }
            if !newEvents.isEmpty {
                try? await database.listeningHistory.insertEvents(newEvents)
            }
        }

        // 5. Restore search history
        if let doc = try? await col.document("search_history").getDocument(),
           let queries = doc.data()?["queries"] as? [[String: Any]] {
            let items = queries.compactMap { q -> SearchHistoryEntity? in
                guard let text = q["query"] as? String, !text.isEmpty else { return nil }
                let ts = (q["timestampMs"] as? Int64) ?? Int64(Date().timeIntervalSince1970 * 1000)
                return SearchHistoryEntity(query: text, timestampMs: ts)
            }
            if !items.isEmpty {
                try? await database.searchHistory.insertSearchQueries(items)
            }
        }

        // 6. Restore settings
        if let doc = try? await col.document("settings").getDocument(),
           let settingsMap = doc.data() {
            settingsRepository.applySettingsMap(settingsMap)
        }

        startRemotePlaybackListener(userKey: activeKey)
    }

    private static func parseUserPlaylist(_ dict: [String: Any]) -> UserPlaylist? {
        guard let id = dict["id"] as? String,
              let title = dict["title"] as? String else { return nil }
        let rawTracks = (dict["tracks"] as? [[String: Any]]) ?? []
        let tracks: [SieloTrack] = rawTracks.compactMap { t in
            guard let tid = t["id"] as? String,
                  let tTitle = t["title"] as? String,
                  let tArtist = t["artist"] as? String else { return nil }
            return SieloTrack(
                id: tid,
                title: tTitle,
                artist: tArtist,
                album: t["album"] as? String,
                durationSeconds: (t["durationSeconds"] as? Int64) ?? Int64((t["durationSeconds"] as? Int) ?? 0),
                thumbnailUrl: t["thumbnailUrl"] as? String,
                isExplicit: (t["isExplicit"] as? Bool) ?? false
            )
        }
        return UserPlaylist(
            id: id,
            title: title,
            description: (dict["description"] as? String) ?? "",
            coverUrl: dict["coverUrl"] as? String,
            createdAt: (dict["createdAt"] as? Int64) ?? Int64(Date().timeIntervalSince1970 * 1000),
            tracks: tracks,
            syncUrl: dict["syncUrl"] as? String,
            syncSource: dict["syncSource"] as? String,
            lastSyncedAt: dict["lastSyncedAt"] as? Int64,
            autoSyncEnabled: (dict["autoSyncEnabled"] as? Bool) ?? true
        )
    }

    private static func parseListeningEvent(_ dict: [String: Any]) -> ListeningEventEntity? {
        guard let songId = dict["songId"] as? String,
              let songTitle = dict["songTitle"] as? String,
              let artistName = dict["artistName"] as? String else { return nil }
        let ts = (dict["timestampMs"] as? Int64) ?? Int64((dict["timestampMs"] as? Double) ?? 0)
        let durPlayed = (dict["durationPlayedMs"] as? Int64) ?? Int64((dict["durationPlayedMs"] as? Int) ?? 5000)
        let songDur = (dict["songDurationMs"] as? Int64) ?? Int64((dict["songDurationMs"] as? Int) ?? 0)
        let cal = Calendar.current
        let date = Date(timeIntervalSince1970: TimeInterval(ts) / 1000)
        return ListeningEventEntity(
            songId: songId,
            songTitle: songTitle,
            artistName: artistName,
            albumName: dict["albumName"] as? String,
            thumbnailUrl: dict["thumbnailUrl"] as? String,
            timestampMs: ts,
            durationPlayedMs: durPlayed,
            songDurationMs: songDur,
            hourOfDay: (dict["hourOfDay"] as? Int) ?? cal.component(.hour, from: date),
            dayOfWeek: (dict["dayOfWeek"] as? Int) ?? cal.component(.weekday, from: date),
            month: (dict["month"] as? Int) ?? cal.component(.month, from: date),
            year: (dict["year"] as? Int) ?? cal.component(.year, from: date),
            completed: (dict["completed"] as? Bool) ?? false
        )
    }

    private func backupPlayback(userKey: String) async {
        guard let col = dataCollection(for: userKey) else { return }
        let state = playerManager.playbackState
        var payload: [String: Any] = [
            "activeDeviceId": "ios",
            "isPlaying": state.isPlaying,
            "positionMs": state.currentPositionMs,
            "updatedAt": Int64(Date().timeIntervalSince1970 * 1000)
        ]
        if let track = state.currentTrack,
           let data = try? JSONEncoder().encode(track),
           let str = String(data: data, encoding: .utf8) {
            payload["currentTrackJson"] = str
        }
        try? await col.document("playback").setData(payload, merge: true)
    }

    private func startRemotePlaybackListener(userKey: String) {
        playbackListener?.remove()
        guard let col = dataCollection(for: userKey) else { return }
        playbackListener = col.document("playback")
            .addSnapshotListener { [weak self] snapshot, _ in
                guard let data = snapshot?.data(),
                      let activeDevice = data["activeDeviceId"] as? String,
                      let isPlaying = data["isPlaying"] as? Bool,
                      activeDevice != "ios", isPlaying else { return }
                Task { @MainActor [weak self] in
                    if self?.playerManager.playbackState.isPlaying == true {
                        self?.playerManager.pause()
                    }
                }
            }
    }

    private func startPeriodicLoops() {
        // 3-minute periodic backup
        syncTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 180_000_000_000)
                guard let self, let user = self.currentUserProvider?() else { continue }
                await self.backupAll(profile: user)
            }
        }

        // 30-second admin telemetry heartbeat
        telemetryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard let self, let user = self.currentUserProvider?(), user.provider != .guest else { continue }
                await self.sendAdminTelemetry(for: user)
            }
        }
    }

    private func sendAdminTelemetry(for user: UserProfile) async {
        guard let url = URL(string: "https://sielo.site/api/admin/users") else { return }
        let state = playerManager.playbackState
        let payload: [String: Any] = [
            "id": user.id,
            "email": user.email,
            "name": user.name,
            "username": user.username ?? "",
            "isPlaying": state.isPlaying,
            "currentTrack": state.currentTrack?.title ?? "",
            "currentArtist": state.currentTrack?.artist ?? "",
            "platform": "ios"
        ]
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        _ = try? await URLSession.shared.data(for: req)
    }
}
