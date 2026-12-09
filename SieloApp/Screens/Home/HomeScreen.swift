import SwiftUI
import SieloCoreModels
import SieloCoreNetwork
import SieloCoreAudio
import SieloCoreDatabase

/// Mirrors Android HomeScreen.kt layout & typography:
/// Top bar -> Offline Vault -> Keep listening (HStack) -> CURATED FOR YOU / Songs for you (HStack) ->
/// Similar to [TopArtist] (Circular avatars) -> Your playlists / Curated For You (Import + Liked + Playlists) ->
/// Rediscover Your Favorites (HStack) -> Trending Music Genres (2-col gradient grid).
public struct HomeScreen: View {
    @EnvironmentObject private var container: SieloContainer
    @EnvironmentObject private var playlistsRepo: UserPlaylistsRepository
    @ObservedObject var router: SieloRouter

    @State private var keepListening: [SieloTrack] = []
    @State private var songsForYou: [SieloTrack] = []
    @State private var rediscoverFavorites: [SieloTrack] = []
    @State private var similarArtists: [SieloArtist] = []
    @State private var topArtistName: String = "Arijit Singh"
    @State private var likedCount: Int = 0
    @State private var selectedActionTrack: SieloTrack?
    @State private var showUpdateAlert = false
    @State private var isLoading = false
    @State private var isRefreshing = false
    @State private var refreshRotation: Double = 0
    @State private var refreshCycleIndex: Int = 0
    @StateObject private var updateManager = AppUpdateManager.shared
    @Environment(\.openURL) private var openURL

    private let genres = [
        "Bollywood", "Punjabi", "Pop", "Hip Hop", "Lo-Fi",
        "Indie", "R&B", "Rock", "EDM", "Acoustic"
    ]

    public init(router: SieloRouter) {
        self.router = router
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                // Top Bar
                HStack {
                    Text("Sielo")
                        .font(SieloFont.macondo(size: 32))
                        .foregroundColor(SieloColors.cream)
                        .tracking(1)

                    Spacer()

                    if let newVer = updateManager.availableVersion {
                        Button {
                            showUpdateAlert = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.down.circle.fill")
                                Text("v\(newVer)")
                            }
                            .font(SieloTypography.labelSmall)
                            .foregroundColor(SieloColors.obsidianBlack)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(SieloColors.sand)
                            .clipShape(Capsule())
                        }
                    }

                    if isRefreshing {
                        if let logoImg = UIImage(named: "ic_refresh_logo") {
                            Image(uiImage: logoImg)
                                .resizable()
                                .frame(width: 28, height: 28)
                                .clipShape(Circle())
                                .rotationEffect(.degrees(refreshRotation))
                                .onAppear {
                                    withAnimation(.linear(duration: 0.8).repeatForever(autoreverses: false)) {
                                        refreshRotation = 360
                                    }
                                }
                        } else {
                            ProgressView().tint(SieloColors.sand)
                        }
                    }

                    Button {
                        router.selectTab(.search)
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(SieloColors.cream)
                            .padding(8)
                    }
                }

                // Offline Vault Card (when offline or has cached songs)
                if !NetworkHelper.shared.isOnline || !OfflineCacheManager.shared.getCachedTracks().isEmpty {
                    Button {
                        router.push(.playlistDetail(id: UserPlaylist.downloadedCacheId, title: "Downloaded Cache"))
                    } label: {
                        HStack(spacing: 14) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(SieloColors.sand.opacity(0.18))
                                    .frame(width: 48, height: 48)
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.title2)
                                    .foregroundColor(SieloColors.sand)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Downloaded Cache")
                                    .font(SieloTypography.titleMedium)
                                    .foregroundColor(SieloColors.cream)
                                Text("Offline Vault • \(OfflineCacheManager.shared.getCachedTracks().count) songs ready")
                                    .font(SieloTypography.bodySmall)
                                    .foregroundColor(SieloColors.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundColor(SieloColors.textSecondary)
                        }
                        .padding(14)
                        .background(SieloColors.oxfordBlue)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(SieloColors.borderGlass, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                // Section 1: Keep listening (Horizontal cards)
                if !keepListening.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Keep listening")
                            .font(SieloFont.sora(size: 22, weight: .bold))
                            .foregroundColor(SieloColors.sand)

                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 14) {
                                ForEach(keepListening) { track in
                                    keepListeningCard(track)
                                }
                            }
                        }
                    }
                }

                // Section 2: CURATED FOR YOU / Songs for you (Horizontal cards matching Android)
                if !songsForYou.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("CURATED FOR YOU")
                            .font(SieloFont.urbanist(size: 12, weight: .bold))
                            .foregroundColor(SieloColors.sageGreen)
                            .tracking(1)
                        Text("Songs for you")
                            .font(SieloFont.sora(size: 22, weight: .bold))
                            .foregroundColor(SieloColors.sand)

                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 14) {
                                ForEach(songsForYou) { track in
                                    keepListeningCard(track)
                                }
                            }
                        }
                    }
                }

                // Section 3: Similar to [Artist]
                if !similarArtists.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Similar to")
                                .font(SieloFont.urbanist(size: 13, weight: .medium))
                                .foregroundColor(SieloColors.textSecondary)
                            Text(topArtistName)
                                .font(SieloFont.sora(size: 22, weight: .bold))
                                .foregroundColor(SieloColors.sand)
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 18) {
                                ForEach(similarArtists) { artist in
                                    Button {
                                        router.push(.artistProfile(artist))
                                    } label: {
                                        VStack(spacing: 8) {
                                            ArtistAvatarView(name: artist.name, imageUrl: artist.imageUrl, size: 88)
                                            Text(artist.name)
                                                .font(SieloTypography.labelMedium)
                                                .foregroundColor(SieloColors.cream)
                                                .lineLimit(1)
                                        }
                                        .frame(width: 92)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                // Section 4: Your playlists / Curated For You
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your playlists")
                            .font(SieloFont.urbanist(size: 13, weight: .medium))
                            .foregroundColor(SieloColors.textSecondary)
                        Text("Curated For You")
                            .font(SieloFont.sora(size: 22, weight: .bold))
                            .foregroundColor(SieloColors.sand)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 14) {
                            // Import Bento Card
                            Button {
                                router.selectTab(.profile)
                                router.push(.userPlaylists, in: .profile)
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    RoundedRectangle(cornerRadius: 16)
                                        .fill(
                                            LinearGradient(
                                                colors: [SieloColors.sand.opacity(0.28), SieloColors.oxfordBlue],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 136, height: 136)
                                        .overlay(
                                            VStack(spacing: 6) {
                                                Image(systemName: "square.and.arrow.down.fill")
                                                    .font(.title)
                                                    .foregroundColor(SieloColors.sand)
                                                Text("Import")
                                                    .font(SieloTypography.labelMedium)
                                                    .foregroundColor(SieloColors.cream)
                                            }
                                        )
                                    Text("Import Playlist")
                                        .font(SieloTypography.titleSmall)
                                        .foregroundColor(SieloColors.cream)
                                        .lineLimit(1)
                                    Text("Spotify & YouTube")
                                        .font(SieloTypography.bodySmall)
                                        .foregroundColor(SieloColors.textSecondary)
                                }
                                .frame(width: 136)
                            }
                            .buttonStyle(.plain)

                            // Liked Songs Card
                            Button {
                                router.selectTab(.profile)
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    RoundedRectangle(cornerRadius: 16)
                                        .fill(
                                            LinearGradient(
                                                colors: [Color(hex: 0x5C2A3E), SieloColors.oxfordBlue],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 136, height: 136)
                                        .overlay(
                                            Image(systemName: "heart.fill")
                                                .font(.largeTitle)
                                                .foregroundColor(SieloColors.sand)
                                        )
                                    Text("Liked Songs")
                                        .font(SieloTypography.titleSmall)
                                        .foregroundColor(SieloColors.cream)
                                        .lineLimit(1)
                                    Text("\(likedCount) favorites")
                                        .font(SieloTypography.bodySmall)
                                        .foregroundColor(SieloColors.textSecondary)
                                }
                                .frame(width: 136)
                            }
                            .buttonStyle(.plain)

                            ForEach(playlistsRepo.playlists) { playlist in
                                Button {
                                    router.push(.playlistDetail(id: playlist.id, title: playlist.title))
                                } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        TrackArtworkView(
                                            title: playlist.title,
                                            artist: "",
                                            urlString: playlist.coverUrl,
                                            size: 136,
                                            cornerRadius: 16
                                        )
                                        Text(playlist.title)
                                            .font(SieloTypography.titleSmall)
                                            .foregroundColor(SieloColors.cream)
                                            .lineLimit(1)
                                        Text("\(playlist.tracks.count) tracks")
                                            .font(SieloTypography.bodySmall)
                                            .foregroundColor(SieloColors.textSecondary)
                                    }
                                    .frame(width: 136)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // Section 5: Rediscover Your Favorites
                if !rediscoverFavorites.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Rediscover Your Favorites")
                            .font(SieloFont.sora(size: 22, weight: .bold))
                            .foregroundColor(SieloColors.sand)

                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 14) {
                                ForEach(rediscoverFavorites) { track in
                                    keepListeningCard(track)
                                }
                            }
                        }
                    }
                }

                // Section 6: Trending Music Genres
                VStack(alignment: .leading, spacing: 12) {
                    Text("Trending Music Genres")
                        .font(SieloFont.sora(size: 22, weight: .bold))
                        .foregroundColor(SieloColors.sand)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(Array(genres.enumerated()), id: \.element) { idx, genre in
                            Button {
                                router.push(.genreDetail(genre))
                            } label: {
                                ZStack(alignment: .bottomTrailing) {
                                    Text(genre)
                                        .font(SieloTypography.titleSmall)
                                        .foregroundColor(SieloColors.cream)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                        .padding(14)
                                    Image(systemName: "waveform")
                                        .font(.title3)
                                        .foregroundColor(SieloColors.cream.opacity(0.28))
                                        .padding(12)
                                }
                                .frame(height: 76)
                                .background(genreGradient(idx))
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 160)
        }
        .background(SieloColors.obsidianBlack.ignoresSafeArea())
        .refreshable {
            refreshRotation = 0
            isRefreshing = true
            await refreshHome(rotateArtist: true)
            isRefreshing = false
        }
        .sheet(item: $selectedActionTrack) { track in
            SongActionsSheet(track: track) { artistName in
                router.push(.artistProfile(SieloArtist(id: artistName.lowercased(), name: artistName)))
            }
        }
        .alert("Update Available (v\(updateManager.availableVersion ?? ""))", isPresented: $showUpdateAlert) {
            Button("Update in AltStore") {
                if let url = URL(string: "altstore://") { openURL(url) }
            }
            Button("Later", role: .cancel) {}
        } message: {
            Text(updateManager.releaseNotes ?? "A newer build of Sielo iOS is ready.")
        }
        .task {
            await updateManager.checkForUpdates()
            if songsForYou.isEmpty {
                await refreshHome()
            }
        }
    }

    private func keepListeningCard(_ track: SieloTrack) -> some View {
        Button {
            container.playerManager.playTrack(track)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    TrackArtworkView(title: track.title, artist: track.artist, urlString: track.thumbnailUrl, size: 146, cornerRadius: 16)

                    // Centered translucent Play circle overlay matching Android
                    ZStack {
                        Circle()
                            .fill(Color.black.opacity(0.48))
                            .frame(width: 42, height: 42)
                            .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1))
                        Image(systemName: "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(SieloColors.cream)
                            .offset(x: 1.5)
                    }

                    VStack {
                        HStack {
                            Spacer()
                            Button {
                                selectedActionTrack = track
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.caption)
                                    .foregroundColor(SieloColors.cream)
                                    .padding(6)
                                    .background(SieloColors.obsidianBlack.opacity(0.65))
                                    .clipShape(Circle())
                            }
                        }
                        Spacer()
                    }
                    .padding(6)
                }
                .frame(width: 146, height: 146)

                Text(track.title)
                    .font(SieloTypography.titleSmall)
                    .foregroundColor(SieloColors.cream)
                    .lineLimit(1)
                Text(trackSubtitle(track))
                    .font(SieloTypography.bodySmall)
                    .foregroundColor(SieloColors.textSecondary)
                    .lineLimit(1)
            }
            .frame(width: 146)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { container.playerManager.playNext(track) } label: { Label("Play Next", systemImage: "text.insert") }
            Button { container.playerManager.appendToQueue(track) } label: { Label("Add to Queue", systemImage: "text.append") }
            Button { selectedActionTrack = track } label: { Label("More Actions", systemImage: "ellipsis.circle") }
        }
    }

    private func trackSubtitle(_ track: SieloTrack) -> String {
        guard track.durationSeconds > 0 else { return track.artist }
        let mins = track.durationSeconds / 60
        let secs = track.durationSeconds % 60
        return String(format: "%@ · %d:%02d", track.artist, mins, secs)
    }

    private func genreGradient(_ index: Int) -> LinearGradient {
        let palettes: [(Color, Color)] = [
            (Color(hex: 0x3D2645), Color(hex: 0x1B263B)),
            (Color(hex: 0x1F4E5F), Color(hex: 0x0D1B2A)),
            (Color(hex: 0x5C3D2E), Color(hex: 0x1B263B)),
            (Color(hex: 0x2D4059), Color(hex: 0x1B263B)),
            (Color(hex: 0x4A2545), Color(hex: 0x1B263B)),
            (Color(hex: 0x2B580C), Color(hex: 0x0D1B2A)),
            (Color(hex: 0x6B2D5C), Color(hex: 0x1B263B)),
            (Color(hex: 0x3F4E4F), Color(hex: 0x0D1B2A)),
            (Color(hex: 0x2B3A67), Color(hex: 0x0D1B2A)),
            (Color(hex: 0x4E3D42), Color(hex: 0x1B263B))
        ]
        let pair = palettes[index % palettes.count]
        return LinearGradient(colors: [pair.0, pair.1], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private func refreshHome(rotateArtist: Bool = false) async {
        isLoading = true
        defer { isLoading = false }

        if let recent = try? await container.database.listeningHistory.getAllHistoryList(limit: 20) {
            var seen = Set<String>()
            keepListening = recent.compactMap { ev in
                guard seen.insert(ev.songId).inserted else { return nil }
                return SieloTrack(id: ev.songId, title: ev.songTitle, artist: ev.artistName, album: ev.albumName, thumbnailUrl: ev.thumbnailUrl)
            }.prefix(6).map { $0 }
        }

        if let favs = try? await container.database.favorites.getAllFavoritesList() {
            likedCount = favs.count
            let twoDaysAgoMs = Int64((Date().timeIntervalSince1970 - 48 * 3600) * 1000)
            let recentIds = Set((try? await container.database.listeningHistory.getSongIdsPlayedSince(twoDaysAgoMs)) ?? [])
            rediscoverFavorites = favs
                .filter { !recentIds.contains($0.id) }
                .prefix(8)
                .map { SieloTrack(id: $0.id, title: $0.title, artist: $0.artist, thumbnailUrl: $0.thumbnailUrl) }
        }

        let dbArtists = (try? await container.database.listeningHistory.getTopArtistsSnapshot(sinceMs: 0, limit: 10))?.map(\.artistName) ?? []
        let seedPool = Array(Set(container.userManager.getTopTasteArtists() + (container.userManager.currentUser?.favoriteArtists ?? []) + dbArtists))
        if rotateArtist && !seedPool.isEmpty {
            refreshCycleIndex = (refreshCycleIndex + 1) % seedPool.count
        }
        let seedQuery = seedPool.isEmpty ? "Arijit Singh" : seedPool[refreshCycleIndex % seedPool.count]
        topArtistName = seedQuery

        async let searchRes = InnerTubeClient.shared.search(query: seedQuery)
        async let artistsRes = InnerTubeClient.shared.searchArtists(query: seedQuery)
        songsForYou = TrackMatchValidator.filterAuthenticTracks(await searchRes.tracks)
        similarArtists = Array(TrackMatchValidator.filterFakeAndDuplicateArtists(await artistsRes).prefix(10))
    }
}
