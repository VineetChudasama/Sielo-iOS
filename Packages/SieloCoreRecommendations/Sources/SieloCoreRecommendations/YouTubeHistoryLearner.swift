import Foundation
import SieloCoreModels
import SieloCoreDatabase
import SieloCoreNetwork

public struct YouTubeHistoryImportSummary: Sendable {
    public let totalEntries: Int
    public let musicTracksImported: Int
    public let nonMusicSkipped: Int
    public let transitionsLearned: Int
    public let topArtists: [String]
}

/// Persists sequential song-to-song and artist-to-artist listening order transitions
/// learned from YouTube Watch History & Sielo playback.
public actor ListeningPatternStore {
    public static let shared = ListeningPatternStore()

    private let prefs = UserDefaults(suiteName: "sielo_listening_patterns") ?? .standard
    private let keySongTransitions = "song_transitions_v1"
    private let keyArtistTransitions = "artist_transitions_v1"

    private var songTransitions: [String: [String: Int]] = [:]
    private var artistTransitions: [String: [String: Int]] = [:]

    private init() {
        if let sData = prefs.data(forKey: keySongTransitions),
           let decoded = try? JSONDecoder().decode([String: [String: Int]].self, from: sData) {
            self.songTransitions = decoded
        }
        if let aData = prefs.data(forKey: keyArtistTransitions),
           let decoded = try? JSONDecoder().decode([String: [String: Int]].self, from: aData) {
            self.artistTransitions = decoded
        }
    }

    public func recordTransition(from prev: SieloTrack, to next: SieloTrack) {
        guard prev.id != next.id else { return }
        var songMap = songTransitions[prev.id] ?? [:]
        songMap[next.id, default: 0] += 1
        songTransitions[prev.id] = songMap

        let prevArtist = prev.artist.lowercased()
        let nextArtist = next.artist.lowercased()
        if prevArtist != nextArtist {
            var artMap = artistTransitions[prevArtist] ?? [:]
            artMap[nextArtist, default: 0] += 1
            artistTransitions[prevArtist] = artMap
        }
    }

    public func persist() {
        if let sData = try? JSONEncoder().encode(songTransitions) {
            prefs.set(sData, forKey: keySongTransitions)
        }
        if let aData = try? JSONEncoder().encode(artistTransitions) {
            prefs.set(aData, forKey: keyArtistTransitions)
        }
    }

    /// Returns song IDs most frequently played immediately after `songId`, ordered by transition count.
    public func nextSongIds(after songId: String, limit: Int = 10) -> [String] {
        guard let map = songTransitions[songId] else { return [] }
        return map.sorted { $0.value > $1.value }.prefix(limit).map(\.key)
    }

    /// Returns artist names most frequently played after `artistName`.
    public func nextArtists(after artistName: String, limit: Int = 5) -> [String] {
        guard let map = artistTransitions[artistName.lowercased()] else { return [] }
        return map.sorted { $0.value > $1.value }.prefix(limit).map(\.key)
    }
}

/// Parses Google Takeout `watch-history.json`, filters strictly for music tracks,
/// learns sequential listening order & frequency, and trains local DB + backend model.
public actor YouTubeHistoryLearner {
    public static let shared = YouTubeHistoryLearner()

    private struct TakeoutEntry: Decodable {
        struct Subtitle: Decodable {
            let name: String?
            let url: String?
        }
        let header: String?
        let title: String?
        let titleUrl: String?
        let subtitles: [Subtitle]?
        let time: String?
    }

    private let nonMusicKeywords: [String] = [
        "podcast", "episode", "ep.", "trailer", "teaser", "gameplay", "walkthrough",
        "tutorial", "course", "lecture", "vlog", "unboxing", "review", "news",
        "highlights", "reaction", "shorts", "#shorts", "interview", "standup",
        "comedy", "documentary", "coding", "programming", "how to", "diy", "recipe"
    ]

    public func importTakeoutJSON(
        data: Data,
        userId: String?,
        database: SieloDatabase,
        dispatcher: ListeningEventDispatcher,
        onArtistWeight: @Sendable (String, Int) -> Void
    ) async throws -> YouTubeHistoryImportSummary {
        let entries = try JSONDecoder().decode([TakeoutEntry].self, from: data)
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fallbackISO = ISO8601DateFormatter()

        var parsedMusic: [(track: SieloTrack, date: Date)] = []
        var skipped = 0

        for entry in entries {
            guard let rawTitle = entry.title,
                  let titleUrl = entry.titleUrl,
                  let videoId = extractVideoId(from: titleUrl) else {
                skipped += 1
                continue
            }

            let header = (entry.header ?? "").lowercased()
            let cleanTitle = rawTitle.replacingOccurrences(of: "^Watched\\s+", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rawChannel = (entry.subtitles?.first?.name ?? "")
                .replacingOccurrences(of: " - Topic", with: "", options: .caseInsensitive)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let isTopicChannel = (entry.subtitles?.first?.name ?? "").lowercased().hasSuffix("- topic")

            let isYouTubeMusic = header.contains("youtube music")
            let isMusic = isYouTubeMusic || isTopicChannel || isLikelyMusicTrack(title: cleanTitle, channel: rawChannel)

            guard isMusic, !TrackMatchValidator.isCleanOrCensored(cleanTitle),
                  !TrackMatchValidator.isCoverOrKaraokeTrack(cleanTitle, artist: rawChannel) else {
                skipped += 1
                continue
            }

            let (songTitle, artistName) = splitTitleAndArtist(title: cleanTitle, channel: rawChannel)
            let date = (entry.time.flatMap { isoFormatter.date(from: $0) ?? fallbackISO.date(from: $0) }) ?? Date()
            let track = SieloTrack(
                id: videoId,
                title: songTitle,
                artist: artistName,
                thumbnailUrl: "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg"
            )
            parsedMusic.append((track, date))
        }

        // Sort chronologically (oldest -> newest) to learn true listening sequence
        parsedMusic.sort { $0.date < $1.date }

        let cal = Calendar.current
        var dbEvents: [ListeningEventEntity] = []
        var artistCounts: [String: Int] = [:]
        var transitions = 0

        for (idx, item) in parsedMusic.enumerated() {
            let tsMs = Int64(item.date.timeIntervalSince1970 * 1000)
            let ev = ListeningEventEntity(
                songId: item.track.id,
                songTitle: item.track.title,
                artistName: item.track.artist,
                thumbnailUrl: item.track.thumbnailUrl,
                timestampMs: tsMs,
                durationPlayedMs: 180_000,
                songDurationMs: 180_000,
                hourOfDay: cal.component(.hour, from: item.date),
                dayOfWeek: cal.component(.weekday, from: item.date),
                month: cal.component(.month, from: item.date),
                year: cal.component(.year, from: item.date),
                completed: true
            )
            dbEvents.append(ev)
            artistCounts[item.track.artist, default: 0] += 1

            // Learn sequential transition if played within 30 minutes of previous song
            if idx > 0 {
                let prev = parsedMusic[idx - 1]
                if item.date.timeIntervalSince(prev.date) <= 1800 {
                    await ListeningPatternStore.shared.recordTransition(from: prev.track, to: item.track)
                    transitions += 1
                }
            }

            // Train backend CF / PersonalTasteScorer via /v1/events (cap burst to latest 250)
            if idx >= max(0, parsedMusic.count - 250), let uid = userId {
                await dispatcher.dispatch(ClientListeningEvent(
                    userId: uid,
                    trackId: item.track.id,
                    eventType: "play_completed",
                    timestampMs: tsMs,
                    playbackPositionMs: 180_000,
                    durationMs: 180_000,
                    trackTitle: item.track.title,
                    trackArtist: item.track.artist,
                    source: "youtube_history"
                ))
            }
        }

        await ListeningPatternStore.shared.persist()
        await dispatcher.flush()

        // Deduplicate against existing listening_history before inserting
        let existing = (try? await database.listeningHistory.getAllHistoryList(limit: 1500)) ?? []
        let existingKeys = Set(existing.map { "\($0.songId)_\($0.timestampMs)" })
        let freshEvents = dbEvents.filter { !existingKeys.contains("\($0.songId)_\($0.timestampMs)") }
        if !freshEvents.isEmpty {
            try? await database.listeningHistory.insertEvents(Array(freshEvents.suffix(1500)))
        }

        for (artist, count) in artistCounts {
            onArtistWeight(artist, count * 3)
        }

        let topArtists = artistCounts.sorted { $0.value > $1.value }.prefix(10).map(\.key)
        return YouTubeHistoryImportSummary(
            totalEntries: entries.count,
            musicTracksImported: parsedMusic.count,
            nonMusicSkipped: skipped,
            transitionsLearned: transitions,
            topArtists: topArtists
        )
    }

    private func extractVideoId(from urlString: String) -> String? {
        guard let url = URL(string: urlString),
              let v = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "v" })?.value,
              v.count == 11 else {
            return nil
        }
        return v
    }

    private func isLikelyMusicTrack(title: String, channel: String) -> Bool {
        let lowerTitle = title.lowercased()
        let lowerChannel = channel.lowercased()
        if nonMusicKeywords.contains(where: { lowerTitle.contains($0) || lowerChannel.contains($0) }) {
            return false
        }
        let musicChannelHints = ["vevo", "records", "music", "t-series", "zee music", "sony music", "saregama", "yrf", "coke studio"]
        if musicChannelHints.contains(where: { lowerChannel.contains($0) }) {
            return true
        }
        let musicTitleHints = ["official audio", "official video", "lyric video", "lyrical", "(audio)", "[audio]", "ft.", "feat."]
        if musicTitleHints.contains(where: { lowerTitle.contains($0) }) {
            return true
        }
        // "Artist - Song Title" pattern
        return title.contains(" - ") && title.count <= 90
    }

    private func splitTitleAndArtist(title: String, channel: String) -> (String, String) {
        let cleaned = title
            .replacingOccurrences(of: "\\([^)]*(official|video|audio|lyric|hd|4k)[^)]*\\)", with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "\\[[^\\]]*\\]", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let range = cleaned.range(of: " - ") {
            let left = String(cleaned[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            let right = String(cleaned[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !left.isEmpty && !right.isEmpty {
                return (right, left)
            }
        }
        return (cleaned, channel.isEmpty ? "Unknown Artist" : channel)
    }
}
