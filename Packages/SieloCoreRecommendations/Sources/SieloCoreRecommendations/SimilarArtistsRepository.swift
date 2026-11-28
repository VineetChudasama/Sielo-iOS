import Foundation
import SieloCoreDatabase
import SieloCoreNetwork

public struct SimilarArtistResult: Codable, Sendable {
    public let name: String
    public let score: Double
    public let matchScore: Double
    public let tagOverlap: Double
    public let originBonus: Double

    public init(name: String, score: Double, matchScore: Double = 0, tagOverlap: Double = 0, originBonus: Double = 0) {
        self.name = name
        self.score = score
        self.matchScore = matchScore
        self.tagOverlap = tagOverlap
        self.originBonus = originBonus
    }
}

/// Coroutine-safe rate limiter mirroring core-recommendations/util/RateLimiter.kt.
public actor RateLimiter {
    private let minIntervalSec: TimeInterval
    private var lastCallTime: Date = .distantPast

    public init(requestsPerSecond: Double) {
        self.minIntervalSec = 1.0 / max(0.1, requestsPerSecond)
    }

    public func throttle<T: Sendable>(_ block: @Sendable () async throws -> T) async rethrows -> T {
        let elapsed = Date().timeIntervalSince(lastCallTime)
        if elapsed < minIntervalSec {
            try? await Task.sleep(nanoseconds: UInt64((minIntervalSec - elapsed) * 1_000_000_000))
        }
        lastCallTime = Date()
        return try await block()
    }
}

/// Mirrors core-recommendations/repository/SimilarArtistsRepository.kt:
/// 7-day SQLite cache + Last.fm + MusicBrainz origin scoring + InnerTube fallback.
public actor SimilarArtistsRepository {
    private let database: SieloDatabase
    private let lastFmApiKey: String?
    private let lastFmLimiter = RateLimiter(requestsPerSecond: 5.0)
    private let session = URLSession.shared

    private let cacheTtlMs: Int64 = 7 * 24 * 3600 * 1000
    private let countryTtlMs: Int64 = 30 * 24 * 3600 * 1000

    public init(database: SieloDatabase, lastFmApiKey: String? = nil) {
        self.database = database
        self.lastFmApiKey = lastFmApiKey
    }

    public func getSimilarArtists(for artistName: String, limit: Int = 10) async -> [SimilarArtistResult] {
        let key = artistName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        // 1. Check 7-day SQLite cache
        if let cached = try? await database.similarArtistCache.getCache(seedArtistId: key),
           (nowMs - cached.cachedAt) < cacheTtlMs,
           let data = cached.resultsJson.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([SimilarArtistResult].self, from: data),
           !decoded.isEmpty {
            return Array(decoded.prefix(limit))
        }

        // 2. Fetch from Last.fm if API key is provided
        var results: [SimilarArtistResult] = []
        if let apiKey = lastFmApiKey, !apiKey.isEmpty {
            results = await fetchFromLastFm(artistName: artistName, apiKey: apiKey, limit: limit)
        }

        // 3. InnerTube fallback if Last.fm unavailable or empty
        if results.isEmpty {
            let ytNames = await InnerTubeClient.shared.getSimilarArtistNames(artistName)
            results = ytNames.prefix(limit).enumerated().map { idx, name in
                let score = max(0.3, 0.9 - Double(idx) * 0.05)
                return SimilarArtistResult(name: name, score: score, matchScore: score)
            }
        }

        // 4. Cache results
        if !results.isEmpty,
           let data = try? JSONEncoder().encode(results),
           let jsonStr = String(data: data, encoding: .utf8) {
            try? await database.similarArtistCache.insertCache(
                SimilarArtistCacheEntity(seedArtistId: key, resultsJson: jsonStr, cachedAt: nowMs)
            )
        }

        return Array(results.prefix(limit))
    }

    private func fetchFromLastFm(artistName: String, apiKey: String, limit: Int) async -> [SimilarArtistResult] {
        guard let encoded = artistName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let simURL = URL(string: "https://ws.audioscrobbler.com/2.0/?method=artist.getsimilar&artist=\(encoded)&api_key=\(apiKey)&format=json&limit=\(limit)") else {
            return []
        }

        let seedOrigin = await getArtistOrigin(artistName)
        let seedTags = await fetchTopTags(artistName: artistName, apiKey: apiKey)

        guard let (data, _) = try? await lastFmLimiter.throttle({ try await self.session.data(from: simURL) }),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let simObj = json["similarartists"] as? [String: Any],
              let rawList = simObj["artist"] as? [[String: Any]] else {
            return []
        }

        var scored: [SimilarArtistResult] = []
        for item in rawList.prefix(limit) {
            guard let name = item["name"] as? String else { continue }
            let matchVal = Double((item["match"] as? String) ?? "0") ?? 0
            let candTags = await fetchTopTags(artistName: name, apiKey: apiKey)
            let tagOverlap = computeTagOverlap(seedTags, candTags)
            let candOrigin = await getArtistOrigin(name)
            let originBonus = (seedOrigin != nil && seedOrigin == candOrigin) ? 1.0 : 0.0
            let totalScore = (0.6 * matchVal) + (0.25 * tagOverlap) + (0.15 * originBonus)
            scored.append(SimilarArtistResult(
                name: name,
                score: totalScore,
                matchScore: matchVal,
                tagOverlap: tagOverlap,
                originBonus: originBonus
            ))
        }
        return scored.sorted { $0.score > $1.score }
    }

    private func fetchTopTags(artistName: String, apiKey: String) async -> Set<String> {
        guard let encoded = artistName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://ws.audioscrobbler.com/2.0/?method=artist.gettoptags&artist=\(encoded)&api_key=\(apiKey)&format=json") else {
            return []
        }
        guard let (data, _) = try? await lastFmLimiter.throttle({ try await self.session.data(from: url) }),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let toptags = json["toptags"] as? [String: Any],
              let tags = toptags["tag"] as? [[String: Any]] else {
            return []
        }
        return Set(tags.prefix(8).compactMap { ($0["name"] as? String)?.lowercased() })
    }

    private func getArtistOrigin(_ artistName: String) async -> String? {
        let key = artistName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        if let cached = try? await database.artistCountryCache.getCountry(artistName: key),
           (nowMs - cached.cachedAt) < countryTtlMs {
            return cached.country
        }
        let mb = await MusicBrainzClient.shared.searchArtist(name: artistName)
        try? await database.artistCountryCache.insertCountry(
            ArtistCountryCacheEntity(artistName: key, country: mb?.country, cachedAt: nowMs)
        )
        return mb?.country
    }

    private func computeTagOverlap(_ a: Set<String>, _ b: Set<String>) -> Double {
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        let unionCount = a.union(b).count
        return unionCount > 0 ? Double(a.intersection(b).count) / Double(unionCount) : 0
    }
}
