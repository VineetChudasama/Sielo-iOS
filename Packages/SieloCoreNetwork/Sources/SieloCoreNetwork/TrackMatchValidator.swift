import Foundation
import SieloCoreModels

/// Exact Swift port of core-network/innertube/TrackMatchValidator.kt + InnerTubeClient artist/track anti-spam filters.
public enum TrackMatchValidator {
    private static let noiseWords: Set<String> = [
        "official", "video", "audio", "lyric", "lyrics", "hd", "4k", "mv",
        "feat", "ft", "featuring", "remix", "version", "edit", "explicit", "clean",
        "from", "the", "a", "an", "and", "or", "by", "full", "song", "music"
    ]

    public static func normalize(_ raw: String) -> String {
        let lower = raw.lowercased()
            .replacingOccurrences(of: "\\([^)]*\\)", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\[[^\\]]*\\]", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "[^a-z0-9\\s]", with: " ", options: .regularExpression)
        return lower
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    public static func tokenize(_ raw: String) -> [String] {
        normalize(raw)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { !noiseWords.contains($0) && $0.count > 1 }
    }

    public static func isStrictArtistMatch(_ candidateArtist: String, _ targetArtist: String) -> Bool {
        let cNorm = normalize(candidateArtist)
        let tNorm = normalize(targetArtist)
        guard !cNorm.isEmpty, !tNorm.isEmpty else { return false }
        if cNorm == tNorm || cNorm.contains(tNorm) || tNorm.contains(cNorm) { return true }

        let cTokens = Set(tokenize(candidateArtist))
        let tTokens = Set(tokenize(targetArtist))
        guard !cTokens.isEmpty, !tTokens.isEmpty else { return false }
        let overlap = cTokens.intersection(tTokens).count
        return Double(overlap) / Double(min(cTokens.count, tTokens.count)) >= 0.6
    }

    public static func isFuzzyMatch(
        candidateTitle: String,
        candidateArtist: String,
        targetTitle: String,
        targetArtist: String
    ) -> Bool {
        guard isStrictArtistMatch(candidateArtist, targetArtist) else { return false }
        let cTokens = Set(tokenize(candidateTitle))
        let tTokens = Set(tokenize(targetTitle))
        guard !cTokens.isEmpty, !tTokens.isEmpty else {
            return normalize(candidateTitle) == normalize(targetTitle)
        }
        let overlap = cTokens.intersection(tTokens).count
        let ratio = Double(overlap) / Double(tTokens.count)
        if tTokens.count <= 2 {
            return overlap == tTokens.count
        }
        return ratio >= 0.6
    }

    public static func isCleanOrCensored(_ title: String, album: String? = nil) -> Bool {
        let combined = "\(title) \(album ?? "")".lowercased()
        let patterns = [
            "(clean)", "[clean]", "clean version", "clean edit",
            "(censored)", "[censored]", "radio edit", "(edited)", "[edited]"
        ]
        return patterns.contains { combined.contains($0) }
    }

    public static func isCoverOrKaraokeTrack(_ title: String, artist: String = "") -> Bool {
        let combined = "\(title) \(artist)".lowercased()
        let patterns = [
            "karaoke", "instrumental", "cover version", "tribute to",
            "originally performed by", "made famous by", "in the style of",
            "soundalike", "backing track", "ringtone", "8d audio",
            "slowed + reverb", "slowed and reverb", "slowed", "sped up", "nightcore", "8-bit"
        ]
        return patterns.contains { combined.contains($0) }
    }

    public static func isMusicVideoTitle(_ title: String) -> Bool {
        let lower = title.lowercased()
        return lower.contains("official video")
            || lower.contains("music video")
            || lower.contains("(mv)")
            || lower.contains("video song")
            || lower.contains("lyrical video")
    }

    public static func isCompilationAlbum(_ album: String?, artist: String? = nil) -> Bool {
        let lowerAlbum = (album ?? "").lowercased()
        let lowerArtist = (artist ?? "").lowercased()
        if lowerArtist.contains("various artists") || lowerArtist == "various" { return true }
        guard !lowerAlbum.isEmpty else { return false }
        let markers = [
            "greatest hits", "best of", "top hits", "top 10", "top 20", "top 50",
            "collection", "anthology", "essential", "essentials", "non-stop",
            "mashup", "jukebox", "playlist", "party hits", "romantic hits",
            "superhits", "megamix", "bollywood hits", "100%", "now that's what i call"
        ]
        return markers.contains { lowerAlbum.contains($0) }
    }

    public static func isSoundtrackRelease(_ title: String) -> Bool {
        let lower = title.lowercased()
        return lower.contains("original motion picture")
            || lower.contains("soundtrack")
            || lower.contains("(ost)")
            || lower.contains("from \"")
    }

    public static func isAlbumMadeByArtist(_ albumArtist: String, targetArtist: String) -> Bool {
        let lower = albumArtist.lowercased()
        if lower.contains("various artists") || lower.contains("karaoke") || lower.contains("tribute") {
            return false
        }
        return isStrictArtistMatch(albumArtist, targetArtist)
    }

    public static func isYouTubeChannelId(_ id: String) -> Bool {
        id.hasPrefix("UC") && id.count >= 20
    }

    public static func isSongByOrFeaturingArtist(_ track: SieloTrack, targetArtist: String) -> Bool {
        isStrictArtistMatch(track.artist, targetArtist) ||
            track.title.lowercased().contains(targetArtist.lowercased())
    }

    /// Rejects fake/spam songs, compilations, covers, karaoke, sped-up/slowed, podcasts, and non-music clips.
    public static func isFakeOrSpamSong(_ track: SieloTrack) -> Bool {
        let titleLower = track.title.lowercased()
        let artistLower = track.artist.lowercased()
        let blocked = [
            "full album", "jukebox", "mashup", "podcast", "audiobook",
            "reaction", "teaser", "trailer", "ai cover", "ai version"
        ]
        if blocked.contains(where: { titleLower.contains($0) || artistLower.contains($0) }) { return true }
        if track.durationSeconds > 660 { return true }
        if (1...25).contains(track.durationSeconds) { return true }
        if isCleanOrCensored(track.title, album: track.album) { return true }
        if isCoverOrKaraokeTrack(track.title, artist: track.artist) { return true }
        if artistLower.contains("various artists") || artistLower == "various" || artistLower.contains("karaoke") { return true }
        return false
    }

    public static func canonicalTrackKey(_ track: SieloTrack) -> String {
        let titleKey = tokenize(track.title).sorted().joined(separator: "_")
        let primaryArtist = track.artist
            .components(separatedBy: CharacterSet(charactersIn: ",&"))
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? track.artist
        let artistKey = tokenize(primaryArtist).sorted().joined(separator: "_")
        return "\(titleKey)::\(artistKey)"
    }

    public static func deduplicateTracks(_ tracks: [SieloTrack]) -> [SieloTrack] {
        var bestByKey: [String: SieloTrack] = [:]
        var order: [String] = []

        for track in tracks {
            guard !isCleanOrCensored(track.title, album: track.album) else { continue }
            let key = canonicalTrackKey(track)
            if let existing = bestByKey[key] {
                if scoreTrack(track) > scoreTrack(existing) {
                    bestByKey[key] = track
                }
            } else {
                bestByKey[key] = track
                order.append(key)
            }
        }
        return order.compactMap { bestByKey[$0] }
    }

    /// Filters out fake/spam tracks, compilations, and duplicates throughout the app.
    public static func filterAuthenticTracks(_ tracks: [SieloTrack]) -> [SieloTrack] {
        let clean = tracks.filter { !isFakeOrSpamSong($0) }
        return deduplicateTracks(clean)
    }

    // MARK: - Fake & Duplicate Artist Removal (mirrors InnerTubeClient.kt)

    public static func isValidOfficialArtist(_ name: String) -> Bool {
        let lower = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }
        let spamKeywords = [
            "tribute", "karaoke", "cover band", "fan club", "various artists", "various",
            "dj remix", "compilation", "soundtrack", " party", " bar", " stanna", " fan",
            "ai studio", "ai music", " topic", "type beat", "beats"
        ]
        return !spamKeywords.contains { lower.contains($0) }
    }

    public static func filterFakeAndDuplicateArtists(_ artists: [SieloArtist]) -> [SieloArtist] {
        let collabMarkers = [",", " feat.", " feat ", " ft.", " ft ", " / ", " & ", " and ", " vs ", " x ", ";"]
        let singleArtists = artists.filter { artist in
            let name = artist.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, isValidOfficialArtist(name) else { return false }
            let lower = name.lowercased()
            return !collabMarkers.contains { lower.contains($0) }
        }

        var accepted: [SieloArtist] = []
        var seenNormalized = Set<String>()
        var seenImages = Set<String>()

        for candidate in singleArtists {
            let norm = candidate.name.lowercased().replacingOccurrences(of: "[^a-z0-9]", with: "", options: .regularExpression)
            guard !norm.isEmpty, !seenNormalized.contains(norm) else { continue }

            // Reject spam variants of an already-accepted canonical artist (e.g. "Weeknd Bar", "The Weeknd Fan")
            let isSpamVariant = accepted.contains { canon in
                let canonNorm = canon.name.lowercased().replacingOccurrences(of: "[^a-z0-9]", with: "", options: .regularExpression)
                return norm.count > canonNorm.count + 2 && norm.hasPrefix(canonNorm)
            }
            guard !isSpamVariant else { continue }

            seenNormalized.insert(norm)
            var cleaned = candidate
            if let img = candidate.imageUrl {
                let lowerImg = img.lowercased()
                let isPlaceholder = lowerImg.isEmpty || lowerImg.contains("default") || lowerImg.contains("placeholder") || lowerImg.contains("blank")
                if isPlaceholder || seenImages.contains(img) {
                    cleaned.imageUrl = nil
                } else {
                    seenImages.insert(img)
                }
            }
            accepted.append(cleaned)
        }
        return accepted
    }

    private static func scoreTrack(_ track: SieloTrack) -> Int {
        var score = 0
        if !isCoverOrKaraokeTrack(track.title, artist: track.artist) { score += 100 }
        if track.isExplicit { score += 40 }
        if !isCleanOrCensored(track.title, album: track.album) { score += 30 }
        if !isMusicVideoTitle(track.title) { score += 20 }
        if let thumb = track.thumbnailUrl, !thumb.contains("ytimg.com") { score += 10 }
        if !isCompilationAlbum(track.album, artist: track.artist) { score += 25 }
        if track.streamUrl != nil { score += 5 }
        return score
    }
}
