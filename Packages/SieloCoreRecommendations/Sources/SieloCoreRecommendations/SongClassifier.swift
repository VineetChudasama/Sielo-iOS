import Foundation
import NaturalLanguage
import SieloCoreModels

public enum SongVibe: String, Sendable {
    case romantic, smoothCalm, lofi, rapHipHop, energeticParty, pop
}

/// Exact port of Android's SongClassifier.kt + Apple NaturalLanguage (NLLanguageRecognizer) for 50+ languages.
public enum SongClassifier {
    private static let hindiArtists: [String] = [
        "lost stories", "zaeden", "ritviz", "the local train", "twin strings", "when chai met toast",
        "taba chake", "lifafa", "peter cat recording co", "yellow diary", "the yellow diary",
        "anand bhaskar collective", "achint", "sanah moidutty", "shirley setia", "jonita gandhi",
        "arjun kanungo", "nikhita gandhi", "yashraj", "karan kanchan", "sez on the beat", "sickflip",
        "nucleya", "papon", "parvaaz", "aswekeepsearching", "kushagra", "aditya a", "aditya rikhari",
        "raghav chaitanya", "osho jain", "madhur sharma", "rahul jain", "bayaan", "mitraz",
        "ali sethi", "abdul hannan", "kaavish", "kaifi khalil", "hasan raheem", "hassan raheem", "asif ballaj", "shae gill",
        "anuv jain", "prateek kuhad", "jasleen royal", "lucky ali", "sanam", "outstation",
        "arijit singh", "arijit", "atif aslam", "atif", "shreya ghoshal", "shreya",
        "jubin nautiyal", "jubin", "mohit chauhan", "armaan malik", "armaan", "amal mallik", "amaal mallik",
        "vishal mishra", "darshan raval", "sonu nigam", "pritam", "sachin-jigar", "sachin jigar",
        "mithoon", "shankar-ehsaan-loy", "shankar ehsaan loy", "amit trivedi", "neha kakkar",
        "sunidhi chauhan", "sunidhi", "javed ali", "akhil sachdeva", "sachet tandon", "sachet",
        "parampara", "neeti mohan", "akasa", "kanika kapoor", "tulsi kumar", "dhvani bhanushali",
        "shilpa rao", "ash king", "divine", "seedhe maut", "kr$na", "krsna", "mc stan", "raftaar",
        "badshah", "emiway bantai", "emiway", "paradox", "bella", "ikka", "fotty seven",
        "young stunners", "talha anjum", "talhah yunus", "karma", "epr", "raga", "king",
        "dino james", "rawal", "bharg", "kk", "kumar sanu", "alka yagnik", "udit narayan",
        "kishore kumar", "lata mangeshkar", "mohammed rafi", "rafi", "babul supriyo", "shaan",
        "mustafa zahid", "falak shabir", "roop kumar rathod", "pankaj udhas", "jagjit singh",
        "ghulam ali", "rahat fateh ali khan", "nusrat fateh ali khan", "nusrat", "sabri brothers",
        "abida parveen", "salim-sulaiman", "salim sulaiman", "vishal-shekhar", "vishal shekhar",
        "vishal dadlani", "shekhar ravjiani", "himesh reshammiya", "himesh", "mika singh", "mika",
        "coke studio", "t-series", "zee music", "sony music india", "yrf", "saregama", "tips official",
        "faheem abdullah", "arslan nizami", "stebin ben", "rochak kohli", "ankit tiwari", "palak muchhal", "asees kaur"
    ]

    private static let punjabiArtists: [String] = [
        "ap dhillon", "diljit dosanjh", "diljit", "karan aujla", "sidhu moose", "moose wala",
        "shubh", "talwiinder", "gurinder gill", "amrit maan", "jassie gill", "jassi gill", "harrdy sandhu",
        "prem dhillon", "the prophec", "prophec", "b praak", "jaani", "mankirt aulakh", "jass manak",
        "ammy virk", "parmish verma", "jordan sandhu", "kulwinder billa", "garry sandhu",
        "jasmine sandlas", "sunanda sharma", "nimrat khaira", "baani sandhu", "jenny johal",
        "korala maan", "hustinder", "arjan dhillon", "navaan sandhu", "cheema y", "gur sidhu",
        "bohemia", "imran khan", "pav dharia", "mickey singh", "sukhe", "yo yo honey singh", "honey singh", "guru randhawa"
    ]

    private static let southArtists: [String] = [
        "anirudh ravichander", "anirudh", "sid sriram", "yuvan shankar raja", "yuvan",
        "harris jayaraj", "santhosh narayanan", "devi sri prasad", "dsp", "thaman s", "thaman",
        "sushin shyam", "g. v. prakash", "gv prakash", "hesham abdul wahab", "a.r. rahman",
        "ar rahman", "spb", "balasubrahmanyam", "k. s. chithra", "chithra", "chinmayi",
        "d. imman", "sean roldan", "ghibran", "vidyasagar", "ilaiyaraaja", "ilayaraja",
        "m. m. keeravani", "keeravaani", "hiphop tamizha", "sam c. s.", "leon james"
    ]

    private static let koreanArtists: [String] = [
        "bts", "blackpink", "newjeans", "stray kids", "iu", "exo", "twice", "seventeen",
        "jungkook", "jimin", "suga", "j-hope", "lisa", "jennie", "aespa", "le sserafim"
    ]

    private static let latinArtists: [String] = [
        "bad bunny", "j balvin", "karol g", "feid", "shakira", "daddy yankee",
        "maluma", "ozuna", "rauw alejandro", "peso pluma", "rosalia", "anitta"
    ]

    private static let hindiKeywords: Set<String> = [
        "dil", "ishq", "pyaar", "pyar", "tere", "teri", "mera", "meri", "hum", "tum",
        "humsafar", "raat", "raatan", "aankhon", "naina", "barsaat", "baarishein",
        "zindagi", "sanam", "jaan", "khuda", "sukoon", "shiddat", "kasam", "duniya",
        "afreen", "fitoor", "kahaani", "kahani", "chaha", "deewana", "aasman", "hawa", "sajna",
        "rooh", "channa", "mehboob", "tujhe", "apna", "apne", "saath", "chal",
        "kabhi", "pehla", "kuch", "koi", "khwab", "dard", "yaad", "judai", "jeena",
        "marne", "rang", "suroor", "waada", "khabar", "jogan", "soch", "akhiyaan",
        "saajna", "maahi", "ve", "tu", "hai", "yeh", "woh", "nahin", "kyun", "kesariya",
        "tumhi", "kasoor", "alvida", "musafir", "muskurane", "chupke", "duaa", "dua",
        "shayad", "bekhayali", "bol", "tera", "rabba", "khairiyat", "ghungroo", "chale",
        "taaj", "taj", "sunehra", "sunehre", "sunehri", "afsana", "afsanay", "khoya",
        "dhundhta", "dhundhla", "bematlab", "choolo", "waqt", "parinda",
        "safarnama", "manzil", "intezaar", "intezar", "khwaab", "khwahish", "khwabon",
        "junoon", "mohabbat", "dastaan", "fariyaad", "jazbaat", "ehsaas", "nazrein",
        "hawayein", "badal", "saaya", "tasveer", "tamanna", "khushboo", "umeed", "jahan",
        "shikwa", "rehnuma", "mann", "banjara", "sufi", "malang", "ibadat", "deewangi",
        "aashiqui", "aashiq", "jogi", "jogiya", "ranjha", "piya", "sawariya", "tarana",
        "geet", "awaaz", "awaz", "chalo", "dooriyan", "doorie", "kareeb", "paas",
        "lamha", "lamhe", "zamana", "chaand", "chand", "sitare", "khamoshi", "mishri",
        "husn", "gul", "faasle", "faasley", "juda", "hasrat", "kashmakash", "nazar",
        "khayaal", "khayal", "leja", "bedardeya", "pehle"
    ]

    private static let punjabiKeywords: Set<String> = [
        "kudi", "munda", "yaari", "pind", "jatt", "sohneya", "gedi", "wakhra",
        "gabru", "chobbar", "bapu", "punjab", "sohna", "suit", "lahore", "jatti",
        "akh", "surma", "mittran", "mitran", "yaar", "patiala", "jalandhar", "amritsar",
        "cheques", "dhol", "bhangra", "gidda", "boliyan", "tappe", "koka", "jutti",
        "chitta", "paranda", "jhanjhar", "taare", "mutiyare", "challa", "jugni",
        "pagri", "turban", "sardaar", "sardar", "kharku", "pendu", "velly", "badmashi",
        "dhillon", "dosanjh", "aujla", "moosewala", "talwiinder"
    ]

    private static let latinKeywords: Set<String> = [
        "amor", "te quiero", "corazon", "noche", "baila", "ella", "beso", "loco",
        "loca", "vida", "suave", "reggaeton", "playa", "amiga", "senorita", "despacito",
        "mamacita", "bonita", "contigo", "siempre"
    ]

    /// Returns a canonical ISO language code ("en", "hi", "pa", "south", "ko", "ja", "es", "fr", "ar", etc.).
    public static func detectLanguage(_ track: SieloTrack) -> String {
        let combined = "\(track.title) \(track.artist)"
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

        let artistLang = detectLanguage(forArtist: track.artist)
        if artistLang != "en" { return artistLang }

        let tokens = track.title.lowercased().split { !$0.isLetter }.map(String.init)
        if tokens.contains(where: { punjabiKeywords.contains($0) }) { return "pa" }
        if tokens.contains(where: { hindiKeywords.contains($0) }) { return "hi" }
        if tokens.contains(where: { latinKeywords.contains($0) }) { return "es" }

        let albumLower = (track.album ?? "").lowercased()
        if albumLower.contains("bollywood") || albumLower.contains("hindi") || albumLower.contains("t-series") {
            return "hi"
        }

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
