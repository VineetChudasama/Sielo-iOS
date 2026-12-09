import SwiftUI
import SieloCoreModels
import SieloCoreNetwork
import SieloCoreDatabase

/// Mirrors SearchScreen.kt:
/// Live search with All / Songs / Artists filter chips, Recent Searches, Recently Played, and Browse Categories.
public struct SearchScreen: View {
    @EnvironmentObject private var container: SieloContainer
    @ObservedObject var router: SieloRouter

    @State private var query: String = ""
    @State private var selectedFilter: String = "All"
    @State private var tracks: [SieloTrack] = []
    @State private var artists: [SieloArtist] = []
    @State private var recentQueries: [String] = []
    @State private var recentPlayedFromSearch: [SieloTrack] = []
    @State private var selectedActionTrack: SieloTrack?
    @State private var isSearching = false

    private let filters = ["All", "Songs", "Artists"]
    private let categories = ["Pop & Hits", "Hip-Hop & R&B", "Bollywood", "Punjabi", "Lo-Fi", "Romantic", "Workout", "Party"]

    public init(router: SieloRouter) {
        self.router = router
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Top "Search" title matching Android Screenshot 6
            Text("Search")
                .font(SieloFont.sora(size: 28, weight: .bold))
                .foregroundColor(SieloColors.cream)
                .padding(.horizontal, 16)
                .padding(.top, 12)

            // Search Bar
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(SieloColors.textSecondary)
                TextField("Songs, artists, genres...", text: $query)
                    .font(SieloTypography.bodyLarge)
                    .foregroundColor(SieloColors.cream)
                    .submitLabel(.search)
                    .onSubmit {
                        Task { await performSearch() }
                    }
                if !query.isEmpty {
                    Button {
                        query = ""
                        tracks = []
                        artists = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(SieloColors.textSecondary)
                    }
                }
            }
            .padding(14)
            .background(SieloColors.oxfordBlue)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(SieloColors.borderGlass, lineWidth: 1))
            .padding(.horizontal, 16)

            if query.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if !recentQueries.isEmpty {
                            HStack {
                                Text("Recent Searches")
                                    .font(SieloFont.sora(size: 18, weight: .bold))
                                    .foregroundColor(SieloColors.cream)
                                Spacer()
                                Button("Clear all") {
                                    Task {
                                        try? await container.database.searchHistory.clearAllSearchHistory()
                                        recentQueries = []
                                    }
                                }
                                .font(SieloTypography.labelMedium)
                                .foregroundColor(SieloColors.textSecondary)
                            }

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(recentQueries.prefix(10), id: \.self) { q in
                                        HStack(spacing: 8) {
                                            Button {
                                                query = q
                                                Task { await performSearch() }
                                            } label: {
                                                HStack(spacing: 6) {
                                                    Image(systemName: "magnifyingglass")
                                                        .font(.caption2)
                                                        .foregroundColor(SieloColors.textSecondary)
                                                    Text(q)
                                                        .font(SieloTypography.labelMedium)
                                                        .foregroundColor(SieloColors.cream)
                                                }
                                            }
                                            Button {
                                                recentQueries.removeAll { $0 == q }
                                            } label: {
                                                Image(systemName: "xmark")
                                                    .font(.system(size: 10, weight: .bold))
                                                    .foregroundColor(SieloColors.textSecondary)
                                            }
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(SieloColors.oxfordBlue)
                                        .clipShape(Capsule())
                                        .overlay(Capsule().stroke(SieloColors.borderGlass, lineWidth: 1))
                                    }
                                }
                            }
                        }

                        if !recentPlayedFromSearch.isEmpty {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Recently Played & Searched")
                                    .font(SieloFont.sora(size: 18, weight: .bold))
                                    .foregroundColor(SieloColors.cream)
                                Text("Quick replay from your recent searches")
                                    .font(SieloTypography.bodySmall)
                                    .foregroundColor(SieloColors.textSecondary)
                            }

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 14) {
                                    ForEach(recentPlayedFromSearch) { item in
                                        Button {
                                            container.playerManager.playTrack(item)
                                        } label: {
                                            VStack(alignment: .leading, spacing: 6) {
                                                ZStack {
                                                    TrackArtworkView(title: item.title, artist: item.artist, urlString: item.thumbnailUrl, size: 138, cornerRadius: 16)
                                                    ZStack {
                                                        Circle()
                                                            .fill(Color.black.opacity(0.48))
                                                            .frame(width: 40, height: 40)
                                                            .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1))
                                                        Image(systemName: "play.fill")
                                                            .font(.system(size: 13, weight: .bold))
                                                            .foregroundColor(SieloColors.cream)
                                                            .offset(x: 1.5)
                                                    }
                                                }
                                                .frame(width: 138, height: 138)

                                                Text(item.title)
                                                    .font(SieloTypography.titleSmall)
                                                    .foregroundColor(SieloColors.cream)
                                                    .lineLimit(1)
                                                Text(item.artist)
                                                    .font(SieloTypography.bodySmall)
                                                    .foregroundColor(SieloColors.textSecondary)
                                                    .lineLimit(1)
                                            }
                                            .frame(width: 138)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        Text("Browse Categories")
                            .font(SieloFont.sora(size: 18, weight: .bold))
                            .foregroundColor(SieloColors.cream)

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                            ForEach(Array(categories.enumerated()), id: \.element) { idx, cat in
                                Button {
                                    router.push(.searchCategory(cat))
                                } label: {
                                    ZStack(alignment: .bottomLeading) {
                                        Image(systemName: "music.quarternote.3")
                                            .font(.system(size: 34))
                                            .foregroundColor(SieloColors.cream.opacity(0.18))
                                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                                            .padding(12)
                                        Text(cat)
                                            .font(SieloFont.sora(size: 16, weight: .bold))
                                            .foregroundColor(SieloColors.cream)
                                            .padding(16)
                                    }
                                    .frame(height: 98)
                                    .background(categoryGradient(index: idx))
                                    .clipShape(RoundedRectangle(cornerRadius: 16))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 160)
                }
            } else {
                // Filter Chips
                HStack(spacing: 10) {
                    ForEach(filters, id: \.self) { filter in
                        Button {
                            selectedFilter = filter
                        } label: {
                            Text(filter)
                                .font(SieloTypography.labelMedium)
                                .foregroundColor(selectedFilter == filter ? SieloColors.obsidianBlack : SieloColors.cream)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .background(selectedFilter == filter ? SieloColors.sand : SieloColors.oxfordBlue)
                                .clipShape(Capsule())
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)

                if isSearching {
                    Spacer()
                    ProgressView().tint(SieloColors.sand)
                    Spacer()
                } else {
                    List {
                        if (selectedFilter == "All" || selectedFilter == "Artists") && !artists.isEmpty {
                            Section("Artists") {
                                ForEach(artists.prefix(5)) { artist in
                                    Button {
                                        router.push(.artistProfile(artist))
                                    } label: {
                                        HStack(spacing: 12) {
                                            ArtistAvatarView(name: artist.name, imageUrl: artist.imageUrl, size: 46)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(artist.name)
                                                    .font(SieloTypography.titleSmall)
                                                    .foregroundColor(SieloColors.cream)
                                                Text("Artist")
                                                    .font(SieloTypography.labelSmall)
                                                    .foregroundColor(SieloColors.textSecondary)
                                            }
                                        }
                                    }
                                    .listRowBackground(SieloColors.oxfordBlue)
                                }
                            }
                        }

                        if selectedFilter == "All" || selectedFilter == "Songs" {
                            Section("Songs") {
                                ForEach(tracks) { track in
                                    Button {
                                        container.playerManager.playTrack(track)
                                        Task {
                                            try? await container.database.searchPlayHistory.insertSearchPlay(
                                                SearchPlayHistoryEntity(
                                                    songId: track.id,
                                                    songTitle: track.title,
                                                    artistName: track.artist,
                                                    albumName: track.album,
                                                    thumbnailUrl: track.thumbnailUrl
                                                )
                                            )
                                        }
                                    } label: {
                                        HStack(spacing: 12) {
                                            TrackArtworkView(title: track.title, artist: track.artist, urlString: track.thumbnailUrl, size: 50, cornerRadius: 10)
                                            VStack(alignment: .leading, spacing: 2) {
                                                HStack(spacing: 6) {
                                                    Text(track.title)
                                                        .font(SieloTypography.titleSmall)
                                                        .foregroundColor(SieloColors.cream)
                                                        .lineLimit(1)
                                                    if track.isExplicit {
                                                        Text("E")
                                                            .font(.system(size: 10, weight: .bold))
                                                            .foregroundColor(SieloColors.obsidianBlack)
                                                            .padding(.horizontal, 4)
                                                            .background(SieloColors.textSecondary)
                                                            .clipShape(RoundedRectangle(cornerRadius: 3))
                                                    }
                                                }
                                                Text(track.artist)
                                                    .font(SieloTypography.bodySmall)
                                                    .foregroundColor(SieloColors.textSecondary)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            Text(track.formattedDuration)
                                                .font(SieloTypography.labelSmall)
                                                .foregroundColor(SieloColors.textMuted)
                                            Button {
                                                selectedActionTrack = track
                                            } label: {
                                                Image(systemName: "ellipsis")
                                                    .foregroundColor(SieloColors.textSecondary)
                                                    .padding(6)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .listRowBackground(SieloColors.oxfordBlue)
                                    .contextMenu {
                                        Button { container.playerManager.playNext(track) } label: { Label("Play Next", systemImage: "text.insert") }
                                        Button { container.playerManager.appendToQueue(track) } label: { Label("Add to Queue", systemImage: "text.append") }
                                        Button { selectedActionTrack = track } label: { Label("More Actions", systemImage: "ellipsis.circle") }
                                    }
                                }
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
        }
        .background(SieloColors.obsidianBlack.ignoresSafeArea())
        .sheet(item: $selectedActionTrack) { track in
            SongActionsSheet(track: track) { artistName in
                router.push(.artistProfile(SieloArtist(id: artistName.lowercased(), name: artistName)))
            }
        }
        .task {
            if let list = try? await container.database.searchHistory.getAllSearchQueries() {
                recentQueries = list.map(\.query)
            }
            do {
                for try await plays in container.database.searchPlayHistory.observeRecentSearchPlays(limit: 10) {
                    recentPlayedFromSearch = plays.map {
                        SieloTrack(id: $0.songId, title: $0.songTitle, artist: $0.artistName, album: $0.albumName, thumbnailUrl: $0.thumbnailUrl)
                    }
                    break
                }
            } catch {}
        }
    }

    private func performSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSearching = true
        defer { isSearching = false }

        try? await container.database.searchHistory.insertSearchQuery(SearchHistoryEntity(query: trimmed))
        if !recentQueries.contains(trimmed) {
            recentQueries.insert(trimmed, at: 0)
        }

        async let searchRes = InnerTubeClient.shared.search(query: trimmed)
        async let artistRes = InnerTubeClient.shared.searchArtists(query: trimmed)
        tracks = await searchRes.tracks
        artists = await artistRes
    }
    private func categoryGradient(index: Int) -> LinearGradient {
        let palettes: [(Color, Color)] = [
            (Color(hex: 0x3D2645), Color(hex: 0x1B263B)),
            (Color(hex: 0x1F4E5F), Color(hex: 0x0D1B2A)),
            (Color(hex: 0x5C3D2E), Color(hex: 0x1B263B)),
            (Color(hex: 0x2D4059), Color(hex: 0x1B263B)),
            (Color(hex: 0x4A2545), Color(hex: 0x1B263B)),
            (Color(hex: 0x2B580C), Color(hex: 0x0D1B2A)),
            (Color(hex: 0x6B2D5C), Color(hex: 0x1B263B)),
            (Color(hex: 0x3F4E4F), Color(hex: 0x0D1B2A))
        ]
        let pair = palettes[index % palettes.count]
        return LinearGradient(colors: [pair.0, pair.1], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Reusable Artist Avatar with async Deezer/Wikipedia photo fallback.
public struct ArtistAvatarView: View {
    let name: String
    let imageUrl: String?
    let size: CGFloat

    @State private var resolvedUrl: String?

    public init(name: String, imageUrl: String?, size: CGFloat) {
        self.name = name
        self.imageUrl = imageUrl
        self.size = size
    }

    public var body: some View {
        let activeUrl = (resolvedUrl ?? imageUrl).flatMap(URL.init)
        Group {
            if let activeUrl {
                AsyncImage(url: activeUrl) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    case .failure:
                        fallbackCircle
                            .task {
                                if resolvedUrl == nil {
                                    resolvedUrl = await ArtistMetadataResolver.shared.resolveArtistPhoto(artistName: name)
                                }
                            }
                    default:
                        fallbackCircle
                    }
                }
            } else {
                fallbackCircle
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(SieloColors.borderGlass, lineWidth: 1))
        .task(id: name) {
            if imageUrl == nil || imageUrl?.isEmpty == true || imageUrl?.contains("default") == true {
                resolvedUrl = await ArtistMetadataResolver.shared.resolveArtistPhoto(artistName: name)
            }
        }
    }

    private var fallbackCircle: some View {
        Circle()
            .fill(SieloColors.surfaceElevated)
            .overlay(
                Text(String(name.prefix(1)).uppercased())
                    .font(SieloTypography.titleMedium)
                    .foregroundColor(SieloColors.sand)
            )
    }
}

/// Reusable Track Artwork with JioSaavn/iTunes/Deezer fallback.
public struct TrackArtworkView: View {
    let title: String
    let artist: String
    let urlString: String?
    let size: CGFloat
    let cornerRadius: CGFloat

    @State private var resolvedUrl: String?
    @State private var failedOriginalUrl: Bool = false

    public init(title: String, artist: String, urlString: String?, size: CGFloat, cornerRadius: CGFloat = 10) {
        self.title = title
        self.artist = artist
        self.urlString = urlString
        self.size = size
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        let rawStr = failedOriginalUrl ? resolvedUrl : (resolvedUrl ?? urlString)
        let normalizedStr = rawStr?.replacingOccurrences(of: "http://", with: "https://")
        let activeUrl = normalizedStr.flatMap(URL.init)
        Group {
            if let activeUrl {
                AsyncImage(url: activeUrl) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    case .failure:
                        placeholder
                            .onAppear {
                                if !failedOriginalUrl {
                                    failedOriginalUrl = true
                                }
                            }
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: "\(title)|\(artist)|\(failedOriginalUrl)") {
            if urlString == nil || urlString?.isEmpty == true || failedOriginalUrl {
                if let fallback = await JioSaavnSongArtworkResolver.shared.resolveArtwork(title: title, artist: artist) {
                    resolvedUrl = fallback
                }
            }
        }
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(SieloColors.surfaceElevated)
            .overlay(Image(systemName: "music.note").foregroundColor(SieloColors.sand.opacity(0.6)))
    }
}

private struct FlowLayout<Data: RandomAccessCollection, Content: View>: View where Data.Element: Hashable {
    let items: Data
    let content: (Data.Element) -> Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(items, id: \.self) { item in
                content(item)
            }
        }
    }
}
