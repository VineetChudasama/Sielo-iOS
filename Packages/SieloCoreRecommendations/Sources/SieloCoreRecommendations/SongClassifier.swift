import Foundation
import SieloCoreModels

public enum SongLanguage: String, Sendable {
    case hindi, punjabi, southIndian, english, korean, latin, other
}

public enum SongVibe: String, Sendable {
    case romantic, smoothCalm, lofi, rapHipHop, energeticParty, pop
}

/// Mirrors core-recommendations/autoplay/SongClassifier.kt & CuratedArtistClusters.kt
public enum SongClassifier {
    private static let hindiArtists: Set<String> = [
        "arijit singh", "pritam", "shreya ghoshal", "jubin nautiyal", "atif aslam",
        "armaan malik", "vishal mishra", "sachin-jigar", "sachet-parampara", "darshan raval",
        "amit trivedi", "a.r. rahman", "kk", "sonu nigam", "mohit chauhan", "badshah",
        "raftaar", "divine", "kr$na", "seedhe maut", "king", "anuv jain", "prateek kuhad",
        "neha kakkar", "tanishk bagchi", "mithoon", "shankar mahadevan", "sunidhi chauhan",
        "udit narayan", "alka yagnik", "kumar sanu", "kishore kumar", "lata mangeshkar",
        "rahat fateh ali khan", "vishal-shekhar", "ajay-atul", "b praak", "jaani",
        "tulsi kumar", "stebin ben", "rochak kohli", "shaan", "kailash kher",
        "rekha bhardwaj", "lucky ali", "papon", "arjit", "ankit tiwari", "mustafa zahid",
        "javed ali", "mohammad irfan", "benny dayal", "neeti mohan", "jonita gandhi",
        "palak muchhal", "asees kaur", "jasleen royal", "zaeden", "ritviz", "nucleya",
        "faheem abdullah", "arslan nizami", "hassan raheem", "ali sethi", "kaifi khalil",
        "aditya rikhari", "tseries", "t-series", "zee music", "sony music india"
    ]

    private static let punjabiArtists: Set<String> = [
        "diljit dosanjh", "ap dhillon", "karan aujla", "sidhu moose wala", "shubh",
        "ammy virk", "gurdas maan", "harrdy sandhu", "jass manak", "guru randhawa",
        "talwiinder", "arpit bala", "prophec", "navaan sandhu", "garry sandhu",
        "parmish verma", "jassi gill", "babbu maan", "satinder sartaaj", "gippy grewal",
        "nimrat khaira", "sunanda sharma", "cheema y", "premi", "talah anjum", "talha anjum",
        "young stunners", "wazir patar", "jerry", "arjan dhillon", "amrinder gill", "raf-saperra"
    ]

    private static let southArtists: Set<String> = [
        "anirudh ravichander", "yuvan shankar raja", "thaman s", "devi sri prasad",
        "sid sriram", "vijay antony", "ilayaraja", "santhosh narayanan", "gv prakash",
        "harris jayaraj", "hesam abdul wahab", "sushin shyam", "pradeep kumar",
        "karthik", "shankar", "chitra", "sp balasubrahmanyam", "s.p. balasubrahmanyam"
    ]

    private static let koreanArtists: Set<String> = [
        "bts", "blackpink", "newjeans", "stray kids", "iu", "exo", "twice", "seventeen",
        "jungkook", "jimin", "v", "suga", "j-hope", "lisa", "jennie", "rose", "aespa", "le sserafim"
    ]

    private static let latinArtists: Set<String> = [
        "bad bunny", "j balvin", "karol g", "feid", "shakira", "daddy yankee",
        "maluma", "ozuna", "rauw alejandro", "peso pluma", "rosalia", "anitta"
    ]

    private static let hindiTitleKeywords: Set<String> = [
        "ishq", "pyaar", "pyar", "dil", "tum", "mera", "meri", "mere", "tera", "teri", "tere",
        "yaar", "zindagi", "mohabbat", "naina", "sajna", "khuda", "sanam", "rabba", "duniya",
        "raanjha", "heer", "tujhe", "hum", "humdum", "chahun", "kaise", "kyun", "kya",
        "aankhon", "saanson", "khamoshiyan", "beintehaan", "channa", "kesariya", "apna",
        "pal", "raat", "chand", "chandni", "saath", "humsafar", "ashiqui", "aashiqui",
        "shayad", "zaalima", "gerua", "janam", "maahi", "ve", "oh", "o", "ki", "ka", "ke",
        "jatt", "gabru", "mundiyan", "kudi", "sohniye", "pind", "patiala", "chitta"
    ]

    public static func detectLanguage(_ track: SieloTrack) -> SongLanguage {
        let combined = "\(track.title) \(track.artist)"
        // 1. Unicode script detection
        for scalar in combined.unicodeScalars {
            let v = scalar.value
            if (0x0A00...0x0A7F).contains(v) { return .punjabi }
            if (0x0900...0x097F).contains(v) || (0x0980...0x09FF).contains(v) || (0x0A80...0x0AFF).contains(v) { return .hindi }
            if (0x0B80...0x0DFF).contains(v) { return .southIndian }
            if (0xAC00...0xD7AF).contains(v) { return .korean }
        }

        // 2. Artist matching
        let artistLower = track.artist.lowercased()
        let albumLower = (track.album ?? "").lowercased()
        if punjabiArtists.contains(where: { artistLower.contains($0) }) { return .punjabi }
        if hindiArtists.contains(where: { artistLower.contains($0) }) { return .hindi }
        if southArtists.contains(where: { artistLower.contains($0) }) { return .southIndian }
        if koreanArtists.contains(where: { artistLower.contains($0) }) { return .korean }
        if latinArtists.contains(where: { artistLower.contains($0) }) { return .latin }

        // 3. Album / Title Bollywood / Hindi markers (e.g. From "Movie")
        if albumLower.contains("motion picture") || albumLower.contains("bollywood") { return .hindi }
        let titleTokens = track.title.lowercased()
            .split { !$0.isLetter }
            .map(String.init)
        let hindiHits = titleTokens.filter { hindiTitleKeywords.contains($0) }.count
        if hindiHits >= 2 || (hindiHits == 1 && titleTokens.count <= 3) {
            return .hindi
        }

        return .english
    }

    public static func detectLanguage(forArtist artistName: String) -> SongLanguage {
        let lower = artistName.lowercased()
        if punjabiArtists.contains(where: { lower.contains($0) }) { return .punjabi }
        if hindiArtists.contains(where: { lower.contains($0) }) { return .hindi }
        if southArtists.contains(where: { lower.contains($0) }) { return .southIndian }
        if koreanArtists.contains(where: { lower.contains($0) }) { return .korean }
        if latinArtists.contains(where: { lower.contains($0) }) { return .latin }
        return .english
    }

    /// Strict language boundary: English queues only play English, Hindi/Bollywood stays separate from Hollywood.
    public static func isLanguageCompatible(seed: SongLanguage, candidate: SongLanguage) -> Bool {
        return seed == candidate
    }

    public static func detectVibe(_ track: SieloTrack) -> SongVibe {
        let lower = "\(track.title) \(track.artist) \(track.album ?? "")".lowercased()
        if lower.contains("lofi") || lower.contains("lo-fi") || lower.contains("chill") { return .lofi }
        if lower.contains("ishq") || lower.contains("pyaar") || lower.contains("love") || lower.contains("romantic") || lower.contains("tum") { return .romantic }
        if lower.contains("rap") || lower.contains("hip hop") || lower.contains("freestyle") || lower.contains("drill") { return .rapHipHop }
        if lower.contains("party") || lower.contains("club") || lower.contains("dance") || lower.contains("bass") { return .energeticParty }
        if lower.contains("acoustic") || lower.contains("unplugged") || lower.contains("calm") { return .smoothCalm }
        return .pop
    }

    public static func isVibeCompatible(seed: SongVibe, candidate: SongVibe) -> Bool {
        switch seed {
        case .romantic, .smoothCalm, .lofi:
            return candidate != .rapHipHop && candidate != .energeticParty
        case .rapHipHop:
            return candidate == .rapHipHop || candidate == .energeticParty || candidate == .pop
        case .energeticParty:
            return candidate != .lofi
        case .pop:
            return true
        }
    }

    public static func similarArtistsCluster(for artist: String, language: SongLanguage) -> [String] {
        switch language {
        case .hindi:
            return ["Arijit Singh", "Pritam", "Vishal Mishra", "Jubin Nautiyal", "Atif Aslam", "Anuv Jain", "Amit Trivedi"]
        case .punjabi:
            return ["Diljit Dosanjh", "AP Dhillon", "Karan Aujla", "Shubh", "Talwiinder", "Sidhu Moose Wala"]
        case .southIndian:
            return ["Anirudh Ravichander", "Sid Sriram", "Yuvan Shankar Raja", "A.R. Rahman", "Santhosh Narayanan"]
        case .korean:
            return ["BTS", "BLACKPINK", "NewJeans", "Stray Kids", "IU"]
        case .latin:
            return ["Bad Bunny", "J Balvin", "Karol G", "Feid", "Rauw Alejandro"]
        default:
            return ["The Weeknd", "Drake", "Taylor Swift", "Post Malone", "Billie Eilish", "Coldplay"]
        }
    }
}
