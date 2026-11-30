import Foundation
import SieloCoreModels
import SieloCoreDatabase
import SieloCoreNetwork

/// Mirrors core-recommendations/autoplay/AutoplaySession.kt
public actor AutoplaySession {
    public private(set) var currentSeed: SieloTrack?
    public private(set) var sessionPlayedIds: Set<String> = []
    public private(set) var generatedQueue: [SieloTrack] = []

    public init() {}

    public func startOrReseedSession(newSeed: SieloTrack, remainingQueue: [SieloTrack]) -> (excludedIds: Set<String>, reentryCandidates: [SieloTrack]) {
        if let old = currentSeed {
            sessionPlayedIds.insert(old.id)
        }
        sessionPlayedIds.insert(newSeed.id)
        let seedVibe = SongClassifier.detectVibe(newSeed)
        let seedLang = SongClassifier.detectLanguage(newSeed)

        let reentry = remainingQueue.filter { cand in
            !sessionPlayedIds.contains(cand.id) &&
            SongClassifier.detectLanguage(cand) == seedLang &&
            SongClassifier.isVibeCompatible(seed: seedVibe, candidate: SongClassifier.detectVibe(cand))
        }
        currentSeed = newSeed
        return (sessionPlayedIds, reentry)
    }

    public func recordGeneratedBatch(_ batch: [SieloTrack]) {
        generatedQueue = batch
    }

    public func markPlayed(_ songId: String) {
        sessionPlayedIds.insert(songId)
    }
}

/// Mirrors core-recommendations/autoplay/AutoplayQueueEngine.kt, CandidatePoolBuilder.kt,
/// RecommendationRepository.kt, and ListeningEventDispatcher.kt.
public actor AutoplayQueueEngine {
    private let database: SieloDatabase
    private let apiClient: RecommendationApiClient
    private let similarArtistsRepo: SimilarArtistsRepository
    private let session = AutoplaySession()
    private let artistSeparationDistance = 3

    public init(database: SieloDatabase, apiClient: RecommendationApiClient = RecommendationApiClient()) {
        self.database = database
        self.apiClient = apiClient
        self.similarArtistsRepo = SimilarArtistsRepository(database: database)
    }

    public func generateBatch(
        seedSong: SieloTrack,
        userId: String?,
        excludedSongIds: Set<String>,
        remainingQueue: [SieloTrack] = [],
        tasteArtists: [String] = [],
        tasteTracks: [SieloTrack] = [],
        batchSize: Int = 20
    ) async -> [SieloTrack] {
        let reseed = await session.startOrReseedSession(newSeed: seedSong, remainingQueue: remainingQueue)
        let today = Self.todayISO()
        let ineligibleToday = Set((try? await database.recommendationHistory.getIneligibleSongIds(todayDate: today)) ?? [])
        let blockedIds = excludedSongIds.union(reseed.excludedIds).union(ineligibleToday).union([seedSong.id])

        // 1. Try Hybrid Backend (/v1/recommendations)
        let request = RecommendationRequestDto(
            userId: userId,
            seedTrackId: seedSong.id,
            seedArtist: seedSong.artist,
            seedTitle: seedSong.title,
            excludedTrackIds: Array(blockedIds),
            limit: batchSize
        )
        var backendPool: [SieloTrack] = []
        if let response = await apiClient.getRecommendations(request) {
            backendPool = response.recommendations.map { item in
                SieloTrack(
                    id: item.trackId,
                    title: item.title ?? "",
                    artist: item.artist ?? "",
                    album: item.album,
                    thumbnailUrl: item.thumbnailUrl
                )
            }
            .filter { !$0.title.isEmpty && !blockedIds.contains($0.id) }
        }

        // 2. Build local 3-Tier Pools (A: 60% Familiar, B: 25% Discovery, C: 15% Moderate)
        let seedLang = SongClassifier.detectLanguage(seedSong)
        let seedVibe = SongClassifier.detectVibe(seedSong)
        let nowMs = Double(Date().timeIntervalSince1970 * 1000)

        let topArtists = (try? await database.listeningHistory.getTopArtistsSnapshot(
            sinceMs: Self.daysAgoMs(90), limit: 15
        ))?.map(\.artistName) ?? []
        let combinedArtists = Array(Set([seedSong.artist] + topArtists + tasteArtists)).filter {
            SongClassifier.isLanguageCompatible(seed: seedLang, candidate: SongClassifier.detectLanguage(forArtist: $0))
        }

        // Pool A: Sequential listening transitions (what user plays right after this song/artist)
        // + exponential recency decay (playCount * exp(-daysAgo / 30.0)) + language-matched taste/favorites
        let sequentialSongIds = Set(await ListeningPatternStore.shared.nextSongIds(after: seedSong.id, limit: 10))
        let sequentialArtists = await ListeningPatternStore.shared.nextArtists(after: seedSong.artist, limit: 5)
        let poolAArtists = Array(Set(combinedArtists + sequentialArtists)).filter {
            SongClassifier.isLanguageCompatible(seed: seedLang, candidate: SongClassifier.detectLanguage(forArtist: $0))
        }

        let poolAStats = (try? await database.listeningHistory.getSongsByArtists(poolAArtists)) ?? []
        let historyPoolA = poolAStats
            .sorted { a, b in
                let seqBoostA = sequentialSongIds.contains(a.songId) ? 100.0 : 0.0
                let seqBoostB = sequentialSongIds.contains(b.songId) ? 100.0 : 0.0
                let daysA = max(0, (nowMs - Double(a.lastPlayedMs)) / 86_400_000.0)
                let daysB = max(0, (nowMs - Double(b.lastPlayedMs)) / 86_400_000.0)
                let scoreA = seqBoostA + (Double(a.playCount) * exp(-daysA / 30.0))
                let scoreB = seqBoostB + (Double(b.playCount) * exp(-daysB / 30.0))
                return scoreA > scoreB
            }
            .map { SieloTrack(id: $0.songId, title: $0.songTitle, artist: $0.artistName, album: $0.albumName, thumbnailUrl: $0.thumbnailUrl) }
        var poolA = historyPoolA + tasteTracks.filter {
            SongClassifier.isLanguageCompatible(seed: seedLang, candidate: SongClassifier.detectLanguage($0))
        }.shuffled()
        if poolA.count < 8 {
            for artist in combinedArtists.prefix(3) {
                let res = await InnerTubeClient.shared.search(query: artist)
                poolA.append(contentsOf: res.tracks.prefix(4))
            }
        }

        // Pool B: Backend + SimilarArtistsRepository + Curated clusters (strictly same language)
        var poolB = (backendPool + reseed.reentryCandidates).filter {
            SongClassifier.isLanguageCompatible(seed: seedLang, candidate: SongClassifier.detectLanguage($0))
        }
        if poolB.count < 8 {
            let isIndic = (seedLang == "hi" || seedLang == "pa" || seedLang == "south")
            let simArtists = isIndic ? await similarArtistsRepo.getSimilarArtists(for: seedSong.artist, limit: 6).map(\.name) : []
            let filteredSim = simArtists.filter {
                SongClassifier.isLanguageCompatible(seed: seedLang, candidate: SongClassifier.detectLanguage(forArtist: $0))
            }
            let artistNames = filteredSim.isEmpty
                ? SongClassifier.similarArtistsCluster(for: seedSong.artist, language: seedLang)
                : filteredSim
            for artist in artistNames.prefix(4) {
                let res = await InnerTubeClient.shared.search(query: artist)
                poolB.append(contentsOf: res.tracks.filter {
                    SongClassifier.isLanguageCompatible(seed: seedLang, candidate: SongClassifier.detectLanguage($0))
                }.prefix(3))
            }
        }

        // Pool C: Moderate rotation (2..5 plays in last 60 days)
        let poolCStats = (try? await database.listeningHistory.getSongsByPlayCountRange(
            sinceMs: Self.daysAgoMs(60), minPlays: 2, maxPlays: 5
        )) ?? []
        let poolC = poolCStats.map {
            SieloTrack(id: $0.songId, title: $0.songTitle, artist: $0.artistName, album: $0.albumName, thumbnailUrl: $0.thumbnailUrl)
        }

        func cleanFilter(_ tracks: [SieloTrack]) -> [SieloTrack] {
            let filtered = tracks.filter { track in
                !blockedIds.contains(track.id) &&
                !isTitleTooSimilar(track.title, seedTitle: seedSong.title) &&
                !TrackMatchValidator.isFakeOrSpamSong(track) &&
                !TrackMatchValidator.isCompilationAlbum(track.album, artist: track.artist) &&
                SongClassifier.isLanguageCompatible(seed: seedLang, candidate: SongClassifier.detectLanguage(track)) &&
                SongClassifier.isVibeCompatible(seed: seedVibe, candidate: SongClassifier.detectVibe(track))
            }
            return TrackMatchValidator.deduplicateTracks(filtered)
        }

        let cleanA = cleanFilter(poolA)
        let cleanB = cleanFilter(poolB)
        let cleanC = cleanFilter(poolC)

        // 3. Allocate 60% Pool A / 25% Pool B / 15% Pool C (deduplicating by canonicalTrackKey across pools)
        let countA = Int(Double(batchSize) * 0.60)
        let countB = Int(Double(batchSize) * 0.25)
        let countC = max(0, batchSize - countA - countB)

        var combined: [SieloTrack] = []
        var seenIds = Set<String>()
        var seenCanonical = Set<String>([TrackMatchValidator.canonicalTrackKey(seedSong)])

        func take(_ source: [SieloTrack], maxCount: Int) {
            var added = 0
            for t in source where added < maxCount {
                let canonKey = TrackMatchValidator.canonicalTrackKey(t)
                if seenIds.insert(t.id).inserted && seenCanonical.insert(canonKey).inserted {
                    combined.append(t)
                    added += 1
                }
            }
        }

        take(cleanA, maxCount: countA)
        take(cleanB, maxCount: countB)
        take(cleanC, maxCount: countC)
        take(cleanB + cleanA, maxCount: max(0, batchSize - combined.count))

        // 4. Interleave with artist separation distance = 3
        let spaced = interleaveWithArtistSpacing(combined, distance: artistSeparationDistance)

        // 5. Mark in same-day duplicate shield & record in session
        await session.recordGeneratedBatch(spaced)
        try? await database.recommendationHistory.markRecommended(songIds: spaced.map(\.id), date: today)
        return spaced
    }

    private func isTitleTooSimilar(_ title: String, seedTitle: String) -> Bool {
        let a = TrackMatchValidator.normalize(title)
        let b = TrackMatchValidator.normalize(seedTitle)
        return !a.isEmpty && (a == b || a.contains(b) || b.contains(a))
    }

    private func interleaveWithArtistSpacing(_ tracks: [SieloTrack], distance: Int) -> [SieloTrack] {
        var remaining = tracks
        var result: [SieloTrack] = []

        while !remaining.isEmpty {
            let recentArtists = Set(result.suffix(distance).map { $0.artist.lowercased() })
            if let idx = remaining.firstIndex(where: { !recentArtists.contains($0.artist.lowercased()) }) {
                result.append(remaining.remove(at: idx))
            } else {
                result.append(remaining.removeFirst())
            }
        }
        return result
    }

    private static func todayISO() -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        fmt.locale = Locale(identifier: "en_US_POSIX")
        return fmt.string(from: Date())
    }

    private static func daysAgoMs(_ days: Int) -> Int64 {
        let date = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        return Int64(date.timeIntervalSince1970 * 1000)
    }
}

/// Batches listening events (up to 50) every 30s to POST /v1/events.
public actor ListeningEventDispatcher {
    private let apiClient: RecommendationApiClient
    private var queue: [ClientListeningEvent] = []
    private var isPrivateListening = false
    private var flushTask: Task<Void, Never>?

    public init(apiClient: RecommendationApiClient = RecommendationApiClient()) {
        self.apiClient = apiClient
    }

    public func setPrivateListening(_ enabled: Bool) {
        self.isPrivateListening = enabled
    }

    public func start() {
        flushTask?.cancel()
        flushTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                await self?.flush()
            }
        }
    }

    public func dispatch(_ event: ClientListeningEvent) async {
        guard !isPrivateListening else { return }
        queue.append(event)
        if queue.count >= 50 {
            await flush()
        }
    }

    public func flush() async {
        guard !queue.isEmpty else { return }
        let batch = Array(queue.prefix(50))
        queue.removeFirst(batch.count)
        let ok = await apiClient.sendBatchEvents(batch)
        if !ok {
            queue = Array((batch + queue).prefix(200))
        }
    }
}
