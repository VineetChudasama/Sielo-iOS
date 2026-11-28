import Foundation
import NaturalLanguage
import SieloCoreModels

public enum SongVibe: String, Sendable {
    case romantic, smoothCalm, lofi, rapHipHop, energeticParty, pop
}

/// Universal language & vibe classifier using Unicode scripts, Romanized Indic markers,
/// curated artist maps, and Apple's NaturalLanguage (NLLanguageRecognizer) for 50+ languages.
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
        "rekha bhardwaj", "lucky ali", "papon", "ankit tiwari", "mustafa zahid",
        "javed ali", "mohammad irfan", "benny dayal", "neeti mohan", "jonita gandhi",
        "palak muchhal", "asees kaur", "jasleen royal", "zaeden", "ritviz", "nucleya",
        "faheem abdullah", "arslan nizami", "hassan raheem", "ali sethi", "kaifi khalil",
        "aditya rikhari", "t-series", "zee music", "sony music india", "utkarsh sharma",
        "shankar-ehsaan-loy", "salim-sulaiman", "himesh reshammiya", "yo yo honey singh",
        "honey singh", "mika singh", "sukhwinder singh", "monali thakur", "shilpa rao"
    ]

    private static let punjabiArtists: Set<String> = [
        "diljit dosanjh", "ap dhillon", "karan aujla", "sidhu moose wala", "shubh",
        "ammy virk", "gurdas maan", "harrdy sandhu", "jass manak", "guru randhawa",
        "talwiinder", "arpit bala", "prophec", "navaan sandhu", "garry sandhu",
        "parmish verma", "jassi gill", "babbu maan", "satinder sartaaj", "gippy grewal",
        "nimrat khaira", "sunanda sharma", "cheema y", "talha anjum", "young stunners",
        "wazir patar", "arjan dhillon", "amrinder gill", "raf-saperra", "sukha", "channi nattan"
    ]

    private static let southArtists: Set<String> = [
        "anirudh ravichander", "yuvan shankar raja", "thaman s", "devi sri prasad",
        "sid sriram", "vijay antony", "ilayaraja", "santhosh narayanan", "gv prakash",
        "harris jayaraj", "hesham abdul wahab", "sushin shyam", "pradeep kumar",
        "sp balasubrahmanyam", "s.p. balasubrahmanyam"
    ]

    private static let koreanArtists: Set<String> = [
        "bts", "blackpink", "newjeans", "stray kids", "iu", "exo", "twice", "seventeen",
        "jungkook", "jimin", "suga", "j-hope", "lisa", "jennie", "aespa", "le sserafim"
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
        "shayad", "zaalima", "gerua", "janam", "maahi", "fitoor", "bedardeya", "pehle",
        "kabira", "ilahi", "subhanallah", "agar", "bin", "bina", "deewana", "deewani",
        "mast", "malang", "kalank", "tadap", "judai", "dard", "khwab", "sapna", "mehboob",
        "jatt", "gabru", "mundiyan", "kudi", "sohniye", "pind", "patiala", "chitta", "yaari"
    ]

    /// Returns a canonical ISO language code ("en", "hi", "pa", "south", "ko", "ja", "es", "fr", "ar", etc.).
    public static func detectLanguage(_ track: SieloTrack) -> String {
        let combined = "\(track.title) \(track.artist)"
        // 1. Unicode script detection (instant & exact)
        for scalar in combined.unicodeScalars {
            let v = scalar.value
            if (0x0A00...0x0A7F).contains(v) { return "pa" }
            if (0x0900...0x097F).contains(v) || (0x0980...0x09FF).contains(v) || (0x0A80...0x0AFF).contains(v) { return "hi" }
            if (0x0B80...0x0DFF).contains(v) { return "south" }
            if (0xAC00...0xD7AF).contains(v) { return "ko" }
            if (0x3040...0x30FF).contains(v) { return "ja" }
            if (0x0600...0x06FF).contains(v) { return "ar" }
            if (0x0400...0x04FF).contains(v) { return "ru" }
        }

        // 2. Curated artist matching
        let artistLower = track.artist.lowercased()
        let albumLower = (track.album ?? "").lowercased()
        if punjabiArtists.contains(where: { artistLower.contains($0) }) { return "pa" }
        if hindiArtists.contains(where: { artistLower.contains($0) }) { return "hi" }
        if southArtists.contains(where: { artistLower.contains($0) }) { return "south" }
        if koreanArtists.contains(where: { artistLower.contains($0) }) { return "ko" }
        if latinArtists.contains(where: { artistLower.contains($0) }) { return "es" }

        // 3. Album / Title Bollywood / Hindi markers (handles Romanized Hindi)
        if albumLower.contains("motion picture") || albumLower.contains("bollywood") || albumLower.contains("from \"") {
            // Check if title has any Indic/Bollywood clue or Indian film pattern
            if containsHindiMarker(track.title) || containsHindiMarker(albumLower) { return "hi" }
        }
        if containsHindiMarker(track.title) { return "hi" }

        // 4. Apple NaturalLanguage recognizer for universal language detection (es, fr, de, pt, it, tr, id, en, etc.)
        let sample = "\(track.title) \(track.album ?? "")".trimmingCharacters(in: .whitespacesAndNewlines)
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 2)
        if let dominant = recognizer.dominantLanguage,
           let conf = hypotheses[dominant],
           conf >= 0.40 {
            return dominant.rawValue
        }

        return "en"
    }

    public static func detectLanguage(forArtist artistName: String) -> String {
        let lower = artistName.lowercased()
        if punjabiArtists.contains(where: { lower.contains($0) }) { return "pa" }
        if hindiArtists.contains(where: { lower.contains($0) }) { return "hi" }
        if southArtists.contains(where: { lower.contains($0) }) { return "south" }
        if koreanArtists.contains(where: { lower.contains($0) }) { return "ko" }
        if latinArtists.contains(where: { lower.contains($0) }) { return "es" }
        return "en"
    }

    private static func containsHindiMarker(_ text: String) -> Bool {
        let tokens = text.lowercased().split { !$0.isLetter }.map(String.init)
        let hits = tokens.filter { hindiTitleKeywords.contains($0) }.count
        return hits >= 1
    }

    /// Universal strict language isolation: every language stays in its own lane.
    public static func isLanguageCompatible(seed: String, candidate: String) -> Bool {
        seed == candidate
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

    public static func similarArtistsCluster(for artist: String, language: String) -> [String] {
        switch language {
        case "hi":
            return ["Arijit Singh", "Pritam", "Vishal Mishra", "Jubin Nautiyal", "Atif Aslam", "Anuv Jain", "Amit Trivedi"]
        case "pa":
            return ["Diljit Dosanjh", "AP Dhillon", "Karan Aujla", "Shubh", "Talwiinder", "Sidhu Moose Wala"]
        case "south":
            return ["Anirudh Ravichander", "Sid Sriram", "Yuvan Shankar Raja", "A.R. Rahman", "Santhosh Narayanan"]
        case "ko":
            return ["BTS", "BLACKPINK", "NewJeans", "Stray Kids", "IU"]
        case "es":
            return ["Bad Bunny", "J Balvin", "Karol G", "Feid", "Rauw Alejandro"]
        case "ja":
            return ["YOASOBI", "Kenshi Yonezu", "Ado", "Official HIGE DANdism", "Fujii Kaze"]
        case "fr":
            return ["Stromae", "Indila", "Aya Nakamura", "Gims", "Angèle"]
        case "ar":
            return ["Amr Diab", "Wegz", "Nancy Ajram", "Elissa", "Tamer Hosny"]
        default:
            return ["The Weeknd", "Drake", "Taylor Swift", "Post Malone", "Billie Eilish", "Coldplay"]
        }
    }
}
