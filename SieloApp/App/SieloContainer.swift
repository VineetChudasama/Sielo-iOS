import Foundation
import Combine
import FirebaseCore
import FirebaseAuth
import SieloCoreModels
import SieloCoreDatabase
import SieloCoreNetwork
import SieloCoreAudio
import SieloCoreRecommendations

/// Central dependency container wiring all Sielo iOS modules together.
@MainActor
public final class SieloContainer: ObservableObject {
    public let database: SieloDatabase
    public let databaseCleaner: DatabaseCleaner
    public let playerManager: PlayerManager
    public let settingsRepository: SettingsRepository
    public let playlistsRepository: UserPlaylistsRepository
    public let playlistSyncManager: PlaylistSyncManager
    public let cloudSyncManager: CloudSyncManager
    public let userManager: UserManager
    public let listenTogetherManager: ListenTogetherManager
    public let autoplayEngine: AutoplayQueueEngine
    public let eventDispatcher: ListeningEventDispatcher

    public init() {
        let db = (try? SieloDatabase.openDefault()) ?? (try! SieloDatabase.openInMemory())
        self.database = db
        self.databaseCleaner = DatabaseCleaner(database: db)

        let player = PlayerManager(database: db)
        let settings = SettingsRepository()
        let playlists = UserPlaylistsRepository()
        let playlistSync = PlaylistSyncManager(playlistsRepository: playlists, settingsRepository: settings)
        let sync = CloudSyncManager(
            database: db,
            playlistsRepository: playlists,
            settingsRepository: settings,
            playerManager: player
        )
        let userMgr = UserManager(
            databaseCleaner: DatabaseCleaner(database: db),
            playerManager: player,
            cloudSyncManager: sync,
            playlistsRepository: playlists
        )
        let listenMgr = ListenTogetherManager(playerManager: player)
        let apiClient = RecommendationApiClient(tokenProvider: {
            guard FirebaseApp.app() != nil, let user = Auth.auth().currentUser else { return nil }
            return try? await user.getIDToken()
        })
        let autoplay = AutoplayQueueEngine(database: db, apiClient: apiClient)
        let dispatcher = ListeningEventDispatcher(apiClient: apiClient)
        userMgr.database = db
        userMgr.eventDispatcher = dispatcher

        self.playerManager = player
        self.settingsRepository = settings
        self.playlistsRepository = playlists
        self.playlistSyncManager = playlistSync
        self.cloudSyncManager = sync
        self.userManager = userMgr
        self.listenTogetherManager = listenMgr
        self.autoplayEngine = autoplay
        self.eventDispatcher = dispatcher

        // Wire cross-module hooks
        player.onTrackPlayedTasteListener = { [weak userMgr] artist, genre in
            userMgr?.recordSongPlayed(artist: artist, genre: genre)
        }
        player.onTrackTransitionLearned = { prev, next in
            Task {
                await ListeningPatternStore.shared.recordTransition(from: prev, to: next)
                await ListeningPatternStore.shared.persist()
            }
        }
        player.userTasteSeedsProvider = { [weak userMgr] in
            guard let userMgr else { return [] }
            return userMgr.getTopTasteArtists() + (userMgr.currentUser?.favoriteArtists ?? [])
        }
        player.autoplayReplenisher = { [weak autoplay, weak userMgr, weak player, weak playlists, weak db] seed, excluded in
            let userId = userMgr?.currentUser?.id
            let tasteArtists = await MainActor.run {
                (userMgr?.getTopTasteArtists() ?? []) + (userMgr?.currentUser?.favoriteArtists ?? [])
            }
            let playlistTracks = await MainActor.run {
                playlists?.customPlaylistsOnly().flatMap(\.tracks) ?? []
            }
            let favTracks = ((try? await db?.favorites.getAllFavoritesList()) ?? []).map {
                SieloTrack(id: $0.id, title: $0.title, artist: $0.artist, thumbnailUrl: $0.thumbnailUrl)
            }
            let remaining = await MainActor.run { () -> [SieloTrack] in
                guard let player else { return [] }
                let idx = player.playbackState.queueIndex + 1
                guard idx >= 0, idx < player.playbackState.queue.count else { return [] }
                return Array(player.playbackState.queue[idx...])
            }
            return await autoplay?.generateBatch(
                seedSong: seed,
                userId: userId,
                excludedSongIds: excluded,
                remainingQueue: remaining,
                tasteArtists: tasteArtists,
                tasteTracks: favTracks + playlistTracks
            ) ?? []
        }
        player.onListeningEvent = { [weak dispatcher, weak userMgr] type, track, posMs, durMs in
            let uid = userMgr?.currentUser?.id ?? "guest"
            let event = ClientListeningEvent(
                userId: uid,
                trackId: track.id,
                eventType: type,
                playbackPositionMs: posMs,
                durationMs: durMs,
                trackTitle: track.title,
                trackArtist: track.artist,
                trackAlbum: track.album
            )
            Task { await dispatcher?.dispatch(event) }
        }

        Task {
            await dispatcher.setPrivateListening(settings.privateListening)
            await dispatcher.start()
        }
    }
}
