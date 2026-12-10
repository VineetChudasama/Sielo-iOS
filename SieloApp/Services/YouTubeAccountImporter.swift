import Foundation
import UIKit
import FirebaseCore
import GoogleSignIn
import SieloCoreModels
import SieloCoreDatabase
import SieloCoreNetwork
import SieloCoreRecommendations

public struct YouTubeImportSummary: Sendable {
    public let playlistsImported: Int
    public let likedSongsImported: Int
    public let artistsAdded: Int
}

/// Incremental YouTube & YouTube Music OAuth importer:
/// Requests `youtube.readonly` only when the user taps "Connect YouTube & YT Music"
/// and imports generated playlists, liked music, and subscribed artists.
@MainActor
public final class YouTubeAccountImporter {
    public static let shared = YouTubeAccountImporter()
    public static let youtubeReadonlyScope = "https://www.googleapis.com/auth/youtube.readonly"

    private init() {}

    public func connectAndImport(
        userManager: UserManager,
        playlistsRepo: UserPlaylistsRepository,
        database: SieloDatabase
    ) async throws -> YouTubeImportSummary {
        let token = try await acquireYouTubeAccessToken()
        return try await importFromAPI(
            accessToken: token,
            userManager: userManager,
            playlistsRepo: playlistsRepo,
            database: database
        )
    }

    private func acquireYouTubeAccessToken() async throws -> String {
        guard let clientID = FirebaseApp.app()?.options.clientID else {
            throw NSError(domain: "YouTubeAccountImporter", code: -1, userInfo: [NSLocalizedDescriptionKey: "Firebase clientID missing."])
        }
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let rootVC = windowScene.windows.first?.rootViewController else {
            throw NSError(domain: "YouTubeAccountImporter", code: -2, userInfo: [NSLocalizedDescriptionKey: "No active window to present Google OAuth."])
        }

        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)

        if let current = GIDSignIn.sharedInstance.currentUser {
            let granted = current.grantedScopes ?? []
            if granted.contains(Self.youtubeReadonlyScope) {
                try await current.refreshTokensIfNeeded()
                return current.accessToken.tokenString
            }
            let result = try await current.addScopes([Self.youtubeReadonlyScope], presenting: rootVC)
            return result.user.accessToken.tokenString
        } else {
            let result = try await GIDSignIn.sharedInstance.signIn(
                withPresenting: rootVC,
                hint: nil,
                additionalScopes: [Self.youtubeReadonlyScope]
            )
            return result.user.accessToken.tokenString
        }
    }

    private func importFromAPI(
        accessToken: String,
        userManager: UserManager,
        playlistsRepo: UserPlaylistsRepository,
        database: SieloDatabase
    ) async throws -> YouTubeImportSummary {
        var playlistsImported = 0
        var likedSongsImported = 0
        var artistsAdded = 0

        // 1. User's generated & saved playlists (works for both YouTube & YouTube Music)
        if let plJson = await getJSON(
            urlStr: "https://www.googleapis.com/youtube/v3/playlists?part=snippet,contentDetails&mine=true&maxResults=50",
            token: accessToken
        ),
           let items = plJson["items"] as? [[String: Any]] {
            for item in items {
                guard let playlistId = item["id"] as? String,
                      let snippet = item["snippet"] as? [String: Any],
                      let title = snippet["title"] as? String, !title.isEmpty else { continue }

                let tracks = await fetchPlaylistTracks(playlistId: playlistId, token: accessToken)
                guard !tracks.isEmpty else { continue }

                let syncUrl = "https://music.youtube.com/playlist?list=\(playlistId)"
                if !playlistsRepo.playlists.contains(where: { $0.syncUrl == syncUrl || $0.title.caseInsensitiveCompare(title) == .orderedSame }) {
                    _ = playlistsRepo.createPlaylist(
                        title: title,
                        tracks: tracks,
                        syncUrl: syncUrl,
                        syncSource: "youtube"
                    )
                    playlistsImported += 1
                }
            }
        }

        // 2. Liked videos/music (myRating=like)
        if let likedJson = await getJSON(
            urlStr: "https://www.googleapis.com/youtube/v3/videos?part=snippet,contentDetails&myRating=like&maxResults=50",
            token: accessToken
        ),
           let items = likedJson["items"] as? [[String: Any]] {
            var likedTracks: [SieloTrack] = []
            for item in items {
                guard let videoId = item["id"] as? String,
                      let snippet = item["snippet"] as? [String: Any],
                      let rawTitle = snippet["title"] as? String else { continue }
                let categoryId = snippet["categoryId"] as? String ?? ""
                let channelTitle = (snippet["channelTitle"] as? String ?? "Unknown Artist")
                    .replacingOccurrences(of: " - Topic", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)

                // Category 10 = Music on YouTube; also allow clean music-formatted titles
                guard categoryId == "10" || rawTitle.contains(" - ") || channelTitle.localizedCaseInsensitiveContains("music") else {
                    continue
                }

                let thumbs = snippet["thumbnails"] as? [String: Any]
                let thumb = ((thumbs?["high"] as? [String: Any])?["url"] as? String)
                    ?? ((thumbs?["medium"] as? [String: Any])?["url"] as? String)
                    ?? "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg"

                let track = SieloTrack(id: videoId, title: rawTitle, artist: channelTitle, thumbnailUrl: thumb)
                likedTracks.append(track)

                try? await database.favorites.insertFavorite(
                    FavoriteTrackEntity(id: track.id, title: track.title, artist: track.artist, thumbnailUrl: track.thumbnailUrl)
                )
                likedSongsImported += 1
            }
            if likedTracks.count >= 2 {
                for i in 0..<(likedTracks.count - 1) {
                    await ListeningPatternStore.shared.recordTransition(from: likedTracks[i], to: likedTracks[i + 1])
                }
                await ListeningPatternStore.shared.persist()
            }
        }

        // 3. Subscribed music channels / artists
        if let subJson = await getJSON(
            urlStr: "https://www.googleapis.com/youtube/v3/subscriptions?part=snippet&mine=true&maxResults=50",
            token: accessToken
        ),
           let items = subJson["items"] as? [[String: Any]] {
            var discoveredArtists: [String] = []
            for item in items {
                guard let snippet = item["snippet"] as? [String: Any],
                      let title = snippet["title"] as? String else { continue }
                let clean = title.replacingOccurrences(of: " - Topic", with: "")
                    .replacingOccurrences(of: "VEVO", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if title.hasSuffix(" - Topic") || title.localizedCaseInsensitiveContains("music") {
                    if !clean.isEmpty { discoveredArtists.append(clean) }
                }
            }
            for artist in discoveredArtists.prefix(12) {
                if !(userManager.currentUser?.favoriteArtists.contains(where: { $0.caseInsensitiveCompare(artist) == .orderedSame }) ?? false) {
                    userManager.toggleFollowArtist(artist)
                    artistsAdded += 1
                }
            }
        }

        return YouTubeImportSummary(
            playlistsImported: playlistsImported,
            likedSongsImported: likedSongsImported,
            artistsAdded: artistsAdded
        )
    }

    private func fetchPlaylistTracks(playlistId: String, token: String) async -> [SieloTrack] {
        guard let json = await getJSON(
            urlStr: "https://www.googleapis.com/youtube/v3/playlistItems?part=snippet,contentDetails&playlistId=\(playlistId)&maxResults=50",
            token: token
        ),
              let items = json["items"] as? [[String: Any]] else {
            return []
        }
        return items.compactMap { item in
            guard let snippet = item["snippet"] as? [String: Any],
                  let resource = snippet["resourceId"] as? [String: Any],
                  let videoId = resource["videoId"] as? String,
                  let title = snippet["title"] as? String,
                  title != "Private video", title != "Deleted video" else {
                return nil
            }
            let artistRaw = (snippet["videoOwnerChannelTitle"] as? String)
                ?? (snippet["channelTitle"] as? String)
                ?? "Unknown Artist"
            let artist = artistRaw
                .replacingOccurrences(of: " - Topic", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let thumbs = snippet["thumbnails"] as? [String: Any]
            let thumb = ((thumbs?["high"] as? [String: Any])?["url"] as? String)
                ?? ((thumbs?["medium"] as? [String: Any])?["url"] as? String)
                ?? "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg"
            return SieloTrack(id: videoId, title: title, artist: artist, thumbnailUrl: thumb)
        }
    }

    private func getJSON(urlStr: String, token: String) async -> [String: Any]? {
        guard let url = URL(string: urlStr) else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 15
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return json
    }
}
