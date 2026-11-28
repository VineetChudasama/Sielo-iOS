import Foundation
import Combine
import SieloCoreModels
import SieloCoreNetwork
import SieloCorePlaylistImport

public enum PlaylistSyncStatus: Equatable {
    case idle
    case syncing
    case upToDate
    case added(Int)
    case failed(String)
}

/// Mirrors app/core/playlist/PlaylistSyncManager.kt:
/// Background YouTube & Spotify playlist auto-sync (20s initial delay, 15-min check loop,
/// Wi-Fi-only & interval-hours support, fuzzy deduplication, and manual Sync Now).
@MainActor
public final class PlaylistSyncManager: ObservableObject {
    @Published public private(set) var syncStatuses: [String: PlaylistSyncStatus] = [:]

    private let playlistsRepository: UserPlaylistsRepository
    private let settingsRepository: SettingsRepository
    private var syncLoopTask: Task<Void, Never>?
    private var isSyncing = false

    public init(playlistsRepository: UserPlaylistsRepository, settingsRepository: SettingsRepository) {
        self.playlistsRepository = playlistsRepository
        self.settingsRepository = settingsRepository
        startBackgroundSyncLoop()
    }

    deinit {
        syncLoopTask?.cancel()
    }

    private func startBackgroundSyncLoop() {
        syncLoopTask = Task { [weak self] in
            // 20s initial delay to avoid competing with app startup
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            while !Task.isCancelled {
                await self?.syncDuePlaylists()
                // Poll every 15 minutes
                try? await Task.sleep(nanoseconds: 15 * 60 * 1_000_000_000)
            }
        }
    }

    public func syncDuePlaylists() async {
        guard settingsRepository.playlistAutoSyncEnabled,
              NetworkHelper.shared.isOnline else { return }
        if settingsRepository.playlistSyncWifiOnly && !NetworkHelper.shared.isWifi { return }

        let intervalHours = max(1, settingsRepository.playlistAutoSyncIntervalHours)
        let intervalMs = Int64(intervalHours) * 3600 * 1000
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        for playlist in playlistsRepository.customPlaylistsOnly() {
            guard playlist.autoSyncEnabled,
                  let syncUrl = playlist.syncUrl, !syncUrl.isEmpty else { continue }
            let last = playlist.lastSyncedAt ?? 0
            if (nowMs - last) >= intervalMs {
                _ = await syncPlaylistNow(playlist.id)
            }
        }
    }

    @discardableResult
    public func syncPlaylistNow(_ playlistId: String) async -> PlaylistSyncStatus {
        guard !isSyncing else { return .idle }
        guard NetworkHelper.shared.isOnline else {
            let status: PlaylistSyncStatus = .failed("Offline")
            syncStatuses[playlistId] = status
            return status
        }
        guard let playlist = playlistsRepository.playlists.first(where: { $0.id == playlistId }),
              let syncUrl = playlist.syncUrl, !syncUrl.isEmpty else {
            return .idle
        }

        isSyncing = true
        syncStatuses[playlistId] = .syncing
        defer { isSyncing = false }

        do {
            let result = try await PlaylistImportRepository.shared.importFromInput(syncUrl, customTitle: playlist.title)
            let newTracks = result.importedTracks.filter { cand in
                !playlist.tracks.contains { existing in
                    existing.id == cand.id ||
                    TrackMatchValidator.isFuzzyMatch(
                        candidateTitle: existing.title,
                        candidateArtist: existing.artist,
                        targetTitle: cand.title,
                        targetArtist: cand.artist
                    )
                }
            }

            if !newTracks.isEmpty {
                playlistsRepository.appendSyncedTracks(newTracks, toPlaylistId: playlistId)
                let status: PlaylistSyncStatus = .added(newTracks.count)
                syncStatuses[playlistId] = status
                return status
            } else {
                playlistsRepository.markPlaylistSynced(playlistId)
                syncStatuses[playlistId] = .upToDate
                return .upToDate
            }
        } catch {
            let status: PlaylistSyncStatus = .failed(error.localizedDescription)
            syncStatuses[playlistId] = status
            return status
        }
    }
}
