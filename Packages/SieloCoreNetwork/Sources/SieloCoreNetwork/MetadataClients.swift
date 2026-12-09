import Foundation
import SieloCoreModels

// MARK: - ArtistProfileCache

public actor ArtistProfileCache {
    public static let shared = ArtistProfileCache()
    private var cache: [String: ArtistDetails] = [:]

    public func get(_ artistName: String) -> ArtistDetails? {
        cache[artistName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()]
    }

    public func put(_ artistName: String, details: ArtistDetails) {
        cache[artistName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] = details
    }

    public func clear() {
        cache.removeAll()
    }
}

// MARK: - JioSaavnSongArtworkResolver

public actor JioSaavnSongArtworkResolver {
    public static let shared = JioSaavnSongArtworkResolver()
    private var cache: [String: String] = [:]
    private let session = URLSession.shared

    private func cleanQuery(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\\([^)]*\\)|\\[[^\\]]*\\]", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\b(feat\\.|ft\\.|official|video|audio|lyrics|acoustic|remix)\\b", with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func queryEncode(_ s: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    public func resolveArtwork(title: String, artist: String) async -> String? {
        let key = "\(title.lowercased())::\(artist.lowercased())"
        if let cached = cache[key] { return cached }

        let cleanedTitle = cleanQuery(title)
        let primaryArtist = artist.components(separatedBy: CharacterSet(charactersIn: ",&")).first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? artist
        let rawQueries = ["\(cleanedTitle) \(primaryArtist)", cleanedTitle].filter { !$0.isEmpty }

        for rawQ in rawQueries {
            let q = queryEncode(rawQ)

            // 1. JioSaavn
            if let url = URL(string: "https://www.jiosaavn.com/api.php?__call=search.getResults&q=\(q)&api_version=4&_format=json&_marker=0&n=5"),
               let (data, _) = try? await session.data(from: url),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let results = json["results"] as? [[String: Any]],
               let img = (results.first?["image"] as? String)?
                .replacingOccurrences(of: "150x150", with: "500x500")
                .replacingOccurrences(of: "http://", with: "https://"),
               !img.isEmpty {
                cache[key] = img
                return img
            }

            // 2. iTunes Search API (600x600)
            if let itunesUrl = URL(string: "https://itunes.apple.com/search?term=\(q)&entity=song&limit=3"),
               let (data, _) = try? await session.data(from: itunesUrl),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let results = json["results"] as? [[String: Any]],
               let art = (results.first?["artworkUrl100"] as? String)?
                .replacingOccurrences(of: "100x100", with: "600x600")
                .replacingOccurrences(of: "http://", with: "https://"),
               !art.isEmpty {
                cache[key] = art
                return art
            }

            // 3. Deezer
            if let dzUrl = URL(string: "https://api.deezer.com/search?q=\(q)&limit=3"),
               let (data, _) = try? await session.data(from: dzUrl),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let dataArr = json["data"] as? [[String: Any]],
               let album = dataArr.first?["album"] as? [String: Any],
               let cover = ((album["cover_xl"] as? String) ?? (album["cover_big"] as? String))?.replacingOccurrences(of: "http://", with: "https://"),
               !cover.isEmpty {
                cache[key] = cover
                return cover
            }
        }

        return nil
    }
}

// MARK: - ArtistMetadataResolver & YouTubeArtistImageResolver

public actor ArtistMetadataResolver {
    public static let shared = ArtistMetadataResolver()
    private var bioCache: [String: String] = [:]
    private var photoCache: [String: String] = [:]
    private let session = URLSession.shared

    public func fetchWikipediaBio(artistName: String) async -> String? {
        let key = artistName.lowercased()
        if let cached = bioCache[key] { return cached }

        let suffixes = ["", "_(singer)", "_(musician)", "_(band)"]
        for suffix in suffixes {
            let slug = (artistName.replacingOccurrences(of: " ", with: "_") + suffix)
                .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? artistName
            guard let url = URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/\(slug)") else { continue }
            if let (data, resp) = try? await session.data(from: url),
               let http = resp as? HTTPURLResponse, http.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let extract = json["extract"] as? String, !extract.isEmpty {
                let lower = extract.lowercased()
                if lower.contains("singer") || lower.contains("musician") || lower.contains("rapper")
                    || lower.contains("band") || lower.contains("artist") || lower.contains("composer") {
                    bioCache[key] = extract
                    return extract
                }
            }
        }
        return nil
    }

    public func resolveArtistPhoto(artistName: String) async -> String? {
        let key = artistName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
        if let cached = photoCache[key] { return cached }

        // 1. Deezer Artist Search (reject default blank hash)
        let encoded = artistName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? artistName
        if let url = URL(string: "https://api.deezer.com/search/artist?q=\(encoded)&limit=5"),
           let (data, _) = try? await session.data(from: url),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let list = json["data"] as? [[String: Any]] {
            let match = list.first(where: {
                TrackMatchValidator.isStrictArtistMatch(($0["name"] as? String) ?? "", artistName)
            }) ?? list.first
            if let pic = (match?["picture_xl"] as? String) ?? (match?["picture_big"] as? String),
               !pic.isEmpty,
               !pic.contains("d41d8cd98f00b204e9800998ecf8427e") {
                photoCache[key] = pic
                return pic
            }
        }

        // 2. Wikipedia REST Summary Image
        for suffix in ["_(singer)", "_(musician)", "_(band)", ""] {
            let slug = (artistName.replacingOccurrences(of: " ", with: "_") + suffix)
                .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? artistName
            if let wikiUrl = URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/\(slug)"),
               let (data, resp) = try? await session.data(from: wikiUrl),
               let http = resp as? HTTPURLResponse, http.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let extract = (json["extract"] as? String ?? "").lowercased()
                let isMusicPerson = extract.contains("singer") || extract.contains("musician") || extract.contains("rapper")
                    || extract.contains("band") || extract.contains("composer") || extract.contains("artist")
                if isMusicPerson,
                   let img = ((json["originalimage"] as? [String: Any])?["source"] as? String)
                    ?? ((json["thumbnail"] as? [String: Any])?["source"] as? String),
                   !img.isEmpty {
                    photoCache[key] = img
                    return img
                }
            }
        }

        // 3. JioSaavn Artist Search (prefer /artists/ portraits)
        if let saavnUrl = URL(string: "https://www.jiosaavn.com/api.php?__call=search.getArtistResults&q=\(encoded)&api_version=4&_format=json&_marker=0&n=5"),
           let (data, _) = try? await session.data(from: saavnUrl),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let results = json["results"] as? [[String: Any]] {
            let match = results.first(where: {
                TrackMatchValidator.isStrictArtistMatch(($0["name"] as? String) ?? "", artistName)
            }) ?? results.first
            if let rawImg = match?["image"] as? String, !rawImg.isEmpty, !rawImg.contains("default") {
                let pic = rawImg
                    .replacingOccurrences(of: "150x150", with: "500x500")
                    .replacingOccurrences(of: "50x50", with: "500x500")
                    .replacingOccurrences(of: "http://", with: "https://")
                photoCache[key] = pic
                return pic
            }
        }

        // 4. YouTube Music (WEB_REMIX) Artist Search fallback
        if let ytPic = await fetchYouTubeMusicArtistImage(artistName: artistName) {
            photoCache[key] = ytPic
            return ytPic
        }

        return nil
    }

    private func fetchYouTubeMusicArtistImage(artistName: String) async -> String? {
        guard let url = URL(string: "https://music.youtube.com/youtubei/v1/search?prettyPrint=false") else { return nil }
        let body: [String: Any] = [
            "context": ["client": ["clientName": "WEB_REMIX", "clientVersion": "1.20241120.01.00", "hl": "en", "gl": "IN"]],
            "query": artistName,
            "params": "EgWKAQIgAWoKEAMQBBAJEAoQBQ=="
        ]
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(StreamClientUtils.userAgentWeb, forHTTPHeaderField: "User-Agent")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        guard let (data, _) = try? await session.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        var foundUrl: String?
        func walk(_ node: Any) {
            guard foundUrl == nil else { return }
            if let dict = node as? [String: Any] {
                if let r = dict["musicResponsiveListItemRenderer"] as? [String: Any],
                   let thumb = (((r["thumbnail"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any])?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]],
                   let urlStr = thumb.last?["url"] as? String {
                    foundUrl = urlStr.replacingOccurrences(of: "=w\\d+-h\\d+[^\"&]*", with: "=w544-h544-l90-rj", options: .regularExpression)
                    return
                }
                for v in dict.values { walk(v) }
            } else if let arr = node as? [Any] {
                for item in arr { walk(item) }
            }
        }
        walk(json)
        return foundUrl
    }

    public func resolveRelatedArtists(artistName: String) async -> [SieloArtist] {
        let trimmed = artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?")
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: allowed) ?? trimmed

        // 1. Deezer Artist ID -> /artist/{id}/related
        if let searchUrl = URL(string: "https://api.deezer.com/search/artist?q=\(encoded)&limit=3"),
           let (data, _) = try? await session.data(from: searchUrl),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let list = json["data"] as? [[String: Any]],
           let match = list.first(where: { TrackMatchValidator.isStrictArtistMatch(($0["name"] as? String) ?? "", trimmed) }) ?? list.first,
           let artistId = match["id"] as? Int,
           let relUrl = URL(string: "https://api.deezer.com/artist/\(artistId)/related?limit=12"),
           let (relData, _) = try? await session.data(from: relUrl),
           let relJson = try? JSONSerialization.jsonObject(with: relData) as? [String: Any],
           let relList = relJson["data"] as? [[String: Any]] {
            let related: [SieloArtist] = relList.compactMap { item in
                guard let name = item["name"] as? String, !name.isEmpty,
                      name.caseInsensitiveCompare(trimmed) != .orderedSame else { return nil }
                let pic = ((item["picture_xl"] as? String) ?? (item["picture_big"] as? String))?.replacingOccurrences(of: "http://", with: "https://")
                let idStr = (item["id"] as? Int).map(String.init) ?? name.lowercased()
                return SieloArtist(id: idStr, name: name, imageUrl: pic)
            }
            if !related.isEmpty { return related }
        }

        // 2. Fallback: InnerTube searchArtists
        let ytArtists = await InnerTubeClient.shared.searchArtists(query: "\(trimmed) similar")
        return ytArtists.filter { $0.name.caseInsensitiveCompare(trimmed) != .orderedSame }
    }
}

// MARK: - MusicBrainzClient (950ms rate limit) & CoverArtArchiveClient

public actor MusicBrainzClient {
    public static let shared = MusicBrainzClient()
    private var lastRequestTime: Date = .distantPast
    private let session: URLSession

    public init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 8
        self.session = URLSession(configuration: config)
    }

    private func throttle() async {
        let elapsed = Date().timeIntervalSince(lastRequestTime)
        if elapsed < 0.95 {
            try? await Task.sleep(nanoseconds: UInt64((0.95 - elapsed) * 1_000_000_000))
        }
        lastRequestTime = Date()
    }

    public func searchArtist(name: String) async -> (id: String, name: String, country: String?)? {
        await throttle()
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? name
        guard let url = URL(string: "https://musicbrainz.org/ws/2/artist/?query=artist:\(encoded)&fmt=json&limit=3") else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Sielo/12.0.0 (ios@sielo.site)", forHTTPHeaderField: "User-Agent")

        guard let (data, _) = try? await session.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let artists = json["artists"] as? [[String: Any]],
              let first = artists.first,
              let id = first["id"] as? String,
              let mbName = first["name"] as? String else {
            return nil
        }
        return (id, mbName, first["country"] as? String)
    }
}

public actor MusicMetadataRepository {
    public static let shared = MusicMetadataRepository()

    public func getArtistDetails(_ artistName: String) async -> ArtistDetails? {
        if let cached = await ArtistProfileCache.shared.get(artistName) {
            return cached
        }

        async let ytDetails = InnerTubeClient.shared.getArtistDetails(artistName)
        async let wikiBio = ArtistMetadataResolver.shared.fetchWikipediaBio(artistName: artistName)
        async let photo = ArtistMetadataResolver.shared.resolveArtistPhoto(artistName: artistName)
        async let related = ArtistMetadataResolver.shared.resolveRelatedArtists(artistName: artistName)
        async let mbArtist = MusicBrainzClient.shared.searchArtist(name: artistName)

        let base = await ytDetails ?? ArtistDetails(id: artistName.lowercased(), name: artistName)
        let bio = await wikiBio
        let resolvedPhoto = await photo
        let resolvedSimilar = await related
        let mb = await mbArtist

        let merged = ArtistDetails(
            id: base.id,
            name: base.name,
            imageUrl: resolvedPhoto ?? base.imageUrl,
            heroImageUrl: resolvedPhoto ?? base.heroImageUrl ?? base.imageUrl,
            bio: bio ?? base.bio,
            latestAlbum: base.latestAlbum,
            topSongs: base.topSongs,
            pastAlbums: base.pastAlbums,
            originalAlbums: base.originalAlbums,
            featuredAlbums: base.featuredAlbums,
            singles: base.singles,
            similarArtists: base.similarArtists.isEmpty ? resolvedSimilar : base.similarArtists,
            monthlyListeners: base.monthlyListeners,
            followerCount: base.followerCount,
            dominantLanguage: base.dominantLanguage,
            dominantType: base.dominantType,
            isVerified: true,
            origin: mb?.country,
            musicBrainzId: mb?.id
        )

        await ArtistProfileCache.shared.put(artistName, details: merged)
        return merged
    }
}
