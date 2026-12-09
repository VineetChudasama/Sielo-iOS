import SwiftUI
import SieloCoreDatabase

/// Mirrors Android StatsScreen.kt + MusicUniverseHero + VibeRadarSection + WhenYouListenSection.
public struct StatsScreen: View {
    @EnvironmentObject private var container: SieloContainer

    @State private var timeframe: StatsTimeframe = .month1
    @State private var totalTimeMs: Int64 = 0
    @State private var uniqueSongs: Int = 0
    @State private var uniqueArtists: Int = 0
    @State private var streamCount: Int = 0
    @State private var topArtists: [ArtistStat] = []
    @State private var topSongs: [SongStat] = []
    @State private var streamHistory: [ListeningEventEntity] = []
    @State private var hourCounts: [HourCount] = []
    @State private var selectedMetricId: String? = nil

    public init() {}

    public var body: some View {
        let radar = VibeRadarCalculator.calculate(
            totalListeningTimeMs: totalTimeMs,
            totalUniqueSongs: uniqueSongs,
            totalUniqueArtists: uniqueArtists,
            totalStreamCount: streamCount,
            streamHistory: streamHistory,
            timeframe: timeframe
        )

        ScrollView {
            VStack(spacing: 22) {
                // Header & Timeframe Picker matching Android Screenshot 5
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("YOUR MUSIC UNIVERSE")
                            .font(SieloFont.urbanist(size: 11, weight: .bold))
                            .foregroundColor(SieloColors.sand.opacity(0.85))
                            .tracking(1.4)
                        HStack(spacing: 6) {
                            Text("Listening")
                                .foregroundColor(SieloColors.cream)
                            Text("Stats")
                                .foregroundColor(SieloColors.sand)
                        }
                        .font(SieloFont.sora(size: 26, weight: .bold))
                        Text("More than numbers, it's a part of you.")
                            .font(SieloTypography.bodySmall)
                            .foregroundColor(SieloColors.textSecondary)
                    }
                    Spacer()
                    Menu {
                        ForEach(StatsTimeframe.allCases) { tf in
                            Button(tf.rawValue) { timeframe = tf }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(timeframe.rawValue)
                                .font(SieloTypography.labelLarge)
                            Image(systemName: "chevron.down")
                                .font(.caption)
                        }
                        .foregroundColor(SieloColors.cream)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(SieloColors.oxfordBlue)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(SieloColors.borderGlass, lineWidth: 1))
                    }
                }

                // Planetary Orbiting Globe Hero with 4 Corner Stats matching Android Screenshot 5
                ZStack {
                    MusicUniverseHeroView()
                        .frame(height: 250)

                    VStack {
                        HStack {
                            cornerStat(value: formatDuration(totalTimeMs), label: timeframe.rawValue, showArrow: false, align: .leading)
                            Spacer()
                            cornerStat(value: "\(uniqueSongs)", label: "Tracks", showArrow: true, align: .trailing)
                        }
                        Spacer()
                        HStack {
                            cornerStat(value: "\(uniqueArtists)", label: "Artists", showArrow: true, align: .leading)
                            Spacer()
                            cornerStat(value: "\(streamCount)", label: "Plays", showArrow: true, align: .trailing)
                        }
                    }
                    .padding(.vertical, 8)
                }
                .frame(height: 266)

                // Vibe Radar Pentagon Section matching Android Screenshot 5
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(SieloColors.surfaceElevated)
                                .frame(width: 38, height: 38)
                            Image(systemName: "sparkle")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(SieloColors.cream)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("LISTENING VIBE")
                                .font(SieloFont.urbanist(size: 10, weight: .bold))
                                .foregroundColor(SieloColors.textSecondary)
                                .tracking(1.2)
                            Text("Vibe Radar")
                                .font(SieloFont.sora(size: 18, weight: .bold))
                                .foregroundColor(SieloColors.cream)
                        }
                        Spacer()
                        Text("· \(timeframe.rawValue)")
                            .font(SieloTypography.labelSmall)
                            .foregroundColor(SieloColors.cream)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(SieloColors.obsidianBlack.opacity(0.45))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(SieloColors.borderGlass, lineWidth: 1))
                    }

                    Text("Your personal sound pattern across \(timeframe.rawValue).")
                        .font(SieloTypography.bodySmall)
                        .foregroundColor(SieloColors.textSecondary)

                    VibeRadarPentagonView(metrics: radar.metricsList, selectedId: $selectedMetricId)
                        .frame(height: 250)

                    if let selId = selectedMetricId,
                       let metric = radar.metricsList.first(where: { $0.id == selId }) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(metric.label): \(Int(metric.value))%")
                                .font(SieloTypography.titleSmall)
                                .foregroundColor(SieloColors.sand)
                            Text(metric.insightSummary)
                                .font(SieloTypography.bodySmall)
                                .foregroundColor(SieloColors.textSecondary)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(SieloColors.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(18)
                .background(SieloColors.oxfordBlue)
                .clipShape(RoundedRectangle(cornerRadius: 22))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(SieloColors.borderGlass, lineWidth: 1))

                // When You Listen (Circadian Flow)
                WhenYouListenCard(hourCounts: hourCounts)

                // Top Artists (single artist per row + ArtistAvatarView)
                if !topArtists.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Top Artists")
                            .font(SieloTypography.headlineSmall)
                            .foregroundColor(SieloColors.cream)
                        ForEach(Array(topArtists.enumerated()), id: \.offset) { idx, artist in
                            HStack(spacing: 12) {
                                Text("#\(idx + 1)")
                                    .font(SieloTypography.titleSmall)
                                    .foregroundColor(SieloColors.sand)
                                    .frame(width: 26, alignment: .leading)
                                ArtistAvatarView(name: artist.artistName, imageUrl: nil, size: 40)
                                Text(artist.artistName)
                                    .font(SieloTypography.bodyLarge)
                                    .foregroundColor(SieloColors.cream)
                                    .lineLimit(1)
                                Spacer()
                                Text("\(artist.playCount) plays")
                                    .font(SieloTypography.labelMedium)
                                    .foregroundColor(SieloColors.textSecondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .padding(16)
                    .background(SieloColors.oxfordBlue)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                }

                // Top Songs (with TrackArtworkView)
                if !topSongs.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("On Heavy Repeat")
                            .font(SieloTypography.headlineSmall)
                            .foregroundColor(SieloColors.cream)
                        ForEach(Array(topSongs.prefix(10).enumerated()), id: \.offset) { idx, song in
                            HStack(spacing: 12) {
                                Text("#\(idx + 1)")
                                    .font(SieloTypography.titleSmall)
                                    .foregroundColor(SieloColors.sand)
                                    .frame(width: 26, alignment: .leading)
                                TrackArtworkView(title: song.songTitle, artist: song.artistName, urlString: song.thumbnailUrl, size: 44, cornerRadius: 8)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(song.songTitle)
                                        .font(SieloTypography.bodyLarge)
                                        .foregroundColor(SieloColors.cream)
                                        .lineLimit(1)
                                    Text(song.artistName)
                                        .font(SieloTypography.bodySmall)
                                        .foregroundColor(SieloColors.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text("\(song.playCount)x")
                                    .font(SieloTypography.labelMedium)
                                    .foregroundColor(SieloColors.sageGreen)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .padding(16)
                    .background(SieloColors.oxfordBlue)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 160)
        }
        .background(SieloColors.obsidianBlack.ignoresSafeArea())
        .task(id: timeframe) {
            await loadStats()
        }
    }

    private func cornerStat(value: String, label: String, showArrow: Bool, align: HorizontalAlignment) -> some View {
        VStack(alignment: align, spacing: 2) {
            HStack(spacing: 4) {
                Text(value)
                    .font(SieloFont.sora(size: 20, weight: .bold))
                    .foregroundColor(SieloColors.cream)
                if showArrow {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(SieloColors.sand)
                }
            }
            Text(label)
                .font(SieloTypography.bodySmall)
                .foregroundColor(SieloColors.textSecondary)
        }
    }

    private func formatDuration(_ ms: Int64) -> String {
        let mins = ms / 60_000
        if mins >= 60 { return "\(mins / 60)h \(mins % 60)m" }
        return "\(mins)m"
    }

    private func loadStats() async {
        let sinceDate = Calendar.current.date(byAdding: .day, value: -timeframe.days, to: Date()) ?? Date()
        let sinceMs = Int64(sinceDate.timeIntervalSince1970 * 1000)
        let dao = container.database.listeningHistory

        async let artists = (try? await dao.getTopArtistsSnapshot(sinceMs: sinceMs, limit: 5)) ?? []
        async let songs = (try? await dao.getTopSongsSnapshot(sinceMs: sinceMs, limit: 10)) ?? []
        async let history = (try? await dao.getAllHistoryList(limit: 500)) ?? []

        let hist = (await history).filter { $0.timestampMs >= sinceMs && $0.durationPlayedMs >= 5000 }
        let rawArtists = await artists
        // Split multi-artist credits so each Top Artist row has a single artist name
        var singleArtistCounts: [String: (name: String, count: Int, duration: Int64)] = [:]
        for item in rawArtists {
            let parts = item.artistName
                .replacingOccurrences(of: " feat. ", with: ",", options: .caseInsensitive)
                .replacingOccurrences(of: " ft. ", with: ",", options: .caseInsensitive)
                .replacingOccurrences(of: " & ", with: ",")
                .components(separatedBy: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            for p in (parts.isEmpty ? [item.artistName] : parts) {
                let key = p.lowercased()
                let existing = singleArtistCounts[key]
                singleArtistCounts[key] = (
                    name: existing?.name ?? p,
                    count: (existing?.count ?? 0) + item.playCount,
                    duration: (existing?.duration ?? 0) + item.totalDurationMs
                )
            }
        }
        self.topArtists = singleArtistCounts.values
            .sorted { $0.count > $1.count }
            .prefix(10)
            .map { ArtistStat(artistName: $0.name, playCount: $0.count, totalDurationMs: $0.duration) }

        self.topSongs = await songs
        self.streamHistory = hist
        self.streamCount = hist.count
        self.totalTimeMs = hist.reduce(0) { $0 + $1.durationPlayedMs }
        self.uniqueSongs = Set(hist.map(\.songId)).count
        self.uniqueArtists = Set(hist.map(\.artistName)).count

        var byHour: [Int: Int] = [:]
        for ev in hist { byHour[ev.hourOfDay, default: 0] += 1 }
        self.hourCounts = byHour.map { HourCount(hourOfDay: $0.key, count: $0.value, totalDurationMs: 0) }
    }
}

// MARK: - Planetary Orbiting Globe Hero (4 pearls orbiting tilted -22°)

private struct MusicUniverseHeroView: View {
    private struct OrbitPearl {
        let phaseOffset: Double
        let speed: Double
        let radiusX: CGFloat
        let radiusY: CGFloat
        let size: CGFloat
        let color: Color
    }

    private let orbits: [(rx: CGFloat, ry: CGFloat, strokeOpacity: Double)] = [
        (108, 32, 0.34),
        (140, 44, 0.28)
    ]

    // 2 rings, 2 pearls per ring placed 180° (.pi) apart at identical orbit speed so they never overlap
    private let pearls: [OrbitPearl] = [
        OrbitPearl(phaseOffset: 0.0, speed: 0.72, radiusX: 108, radiusY: 32, size: 10, color: SieloColors.sand),
        OrbitPearl(phaseOffset: .pi, speed: 0.72, radiusX: 108, radiusY: 32, size: 8, color: SieloColors.cream),
        OrbitPearl(phaseOffset: .pi * 0.5, speed: 0.52, radiusX: 140, radiusY: 44, size: 9, color: SieloColors.sageGreen),
        OrbitPearl(phaseOffset: .pi * 1.5, speed: 0.52, radiusX: 140, radiusY: 44, size: 9, color: SieloColors.slateBlue)
    ]

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let tilt = -22.0 * .pi / 180.0

            GeometryReader { geo in
                let cx = geo.size.width / 2
                let cy = geo.size.height / 2

                ZStack {
                    // Ambient radial glow behind globe
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [SieloColors.sand.opacity(0.20), SieloColors.slateBlue.opacity(0.08), .clear],
                                center: .center,
                                startRadius: 10,
                                endRadius: 115
                            )
                        )
                        .frame(width: 230, height: 230)

                    // Only 2 tilted orbital ring paths matching Android
                    ForEach(0..<orbits.count, id: \.self) { i in
                        Ellipse()
                            .stroke(SieloColors.slateBlue.opacity(orbits[i].strokeOpacity), lineWidth: 1)
                            .frame(width: orbits[i].rx * 2, height: orbits[i].ry * 2)
                            .rotationEffect(.degrees(-22))
                    }

                    // Back-arc pearls (sin(angle) < 0 -> behind globe)
                    ForEach(0..<pearls.count, id: \.self) { i in
                        let p = pearls[i]
                        let angle = t * p.speed + p.phaseOffset
                        if sin(angle) < 0 {
                            let pos = rotatedOrbitPoint(cx: cx, cy: cy, rx: p.radiusX, ry: p.radiusY, angle: angle, tilt: tilt)
                            pearlDot(p, alpha: 0.55)
                                .position(pos)
                        }
                    }

                    // Center Sielo Globe
                    if let uiImg = UIImage(named: "img_stats_globe") {
                        Image(uiImage: uiImg)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 116, height: 116)
                            .clipShape(Circle())
                            .shadow(color: SieloColors.sand.opacity(0.28), radius: 18)
                    } else {
                        Circle()
                            .fill(
                                RadialGradient(colors: [SieloColors.sand, SieloColors.oxfordBlue], center: .topLeading, startRadius: 10, endRadius: 70)
                            )
                            .frame(width: 112, height: 112)
                            .overlay(
                                Image(systemName: "globe.americas.fill")
                                    .font(.system(size: 54))
                                    .foregroundColor(SieloColors.cream.opacity(0.9))
                            )
                    }

                    // Front-arc pearls (sin(angle) >= 0 -> in front of globe)
                    ForEach(0..<pearls.count, id: \.self) { i in
                        let p = pearls[i]
                        let angle = t * p.speed + p.phaseOffset
                        if sin(angle) >= 0 {
                            let pos = rotatedOrbitPoint(cx: cx, cy: cy, rx: p.radiusX, ry: p.radiusY, angle: angle, tilt: tilt)
                            pearlDot(p, alpha: 1.0)
                                .position(pos)
                        }
                    }
                }
            }
        }
    }

    private func pearlDot(_ p: OrbitPearl, alpha: Double) -> some View {
        Circle()
            .fill(p.color.opacity(alpha))
            .frame(width: p.size, height: p.size)
            .shadow(color: p.color.opacity(0.65 * alpha), radius: 5)
    }

    private func rotatedOrbitPoint(cx: CGFloat, cy: CGFloat, rx: CGFloat, ry: CGFloat, angle: Double, tilt: Double) -> CGPoint {
        let x0 = rx * CGFloat(cos(angle))
        let y0 = ry * CGFloat(sin(angle))
        let xr = x0 * CGFloat(cos(tilt)) - y0 * CGFloat(sin(tilt))
        let yr = x0 * CGFloat(sin(tilt)) + y0 * CGFloat(cos(tilt))
        return CGPoint(x: cx + xr, y: cy + yr)
    }
}

// MARK: - When You Listen (Circadian Flow)

private struct WhenYouListenCard: View {
    let hourCounts: [HourCount]

    var body: some View {
        let morning = hourCounts.filter { (6...11).contains($0.hourOfDay) }.reduce(0) { $0 + $1.count }
        let afternoon = hourCounts.filter { (12...16).contains($0.hourOfDay) }.reduce(0) { $0 + $1.count }
        let evening = hourCounts.filter { (17...21).contains($0.hourOfDay) }.reduce(0) { $0 + $1.count }
        let night = hourCounts.filter { $0.hourOfDay >= 22 || $0.hourOfDay <= 5 }.reduce(0) { $0 + $1.count }
        let maxVal = max(1, max(morning, afternoon, evening, night))

        VStack(alignment: .leading, spacing: 14) {
            Text("When You Listen")
                .font(SieloTypography.headlineMedium)
                .foregroundColor(SieloColors.cream)

            HStack(alignment: .bottom, spacing: 14) {
                slotBar(label: "Morning", count: morning, maxVal: maxVal, icon: "sunrise.fill")
                slotBar(label: "Afternoon", count: afternoon, maxVal: maxVal, icon: "sun.max.fill")
                slotBar(label: "Evening", count: evening, maxVal: maxVal, icon: "sunset.fill")
                slotBar(label: "Night", count: night, maxVal: maxVal, icon: "moon.stars.fill")
            }
            .frame(height: 110)
        }
        .padding(16)
        .background(SieloColors.oxfordBlue)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(SieloColors.borderGlass, lineWidth: 1))
    }

    private func slotBar(label: String, count: Int, maxVal: Int, icon: String) -> some View {
        let ratio = CGFloat(count) / CGFloat(maxVal)
        return VStack(spacing: 6) {
            Spacer()
            Text("\(count)")
                .font(SieloTypography.labelSmall)
                .foregroundColor(SieloColors.sand)
            RoundedRectangle(cornerRadius: 6)
                .fill(
                    LinearGradient(colors: [SieloColors.sand, SieloColors.sageGreen], startPoint: .top, endPoint: .bottom)
                )
                .frame(height: max(8, 52 * ratio))
            Image(systemName: icon)
                .font(.caption2)
                .foregroundColor(SieloColors.textSecondary)
            Text(label)
                .font(.system(size: 10))
                .foregroundColor(SieloColors.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct VibeRadarPentagonView: View {
    let metrics: [VibeRadarMetric]
    @Binding var selectedId: String?

    var body: some View {
        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let radius = min(geo.size.width, geo.size.height) * 0.36

            ZStack {
                Canvas { context, _ in
                    for ring in [CGFloat(0.25), CGFloat(0.5), CGFloat(0.75), CGFloat(1.0)] {
                        var path = Path()
                        for i in 0..<5 {
                            let angle = (-90.0 + Double(i) * 72.0) * .pi / 180.0
                            let pt = CGPoint(
                                x: center.x + CGFloat(cos(angle)) * radius * ring,
                                y: center.y + CGFloat(sin(angle)) * radius * ring
                            )
                            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                        }
                        path.closeSubpath()
                        context.stroke(path, with: .color(SieloColors.slateBlue.opacity(0.45)), lineWidth: 1)
                    }

                    var dataPath = Path()
                    for (i, m) in metrics.enumerated() {
                        let angle = (-90.0 + Double(i) * 72.0) * .pi / 180.0
                        let r = radius * CGFloat(max(Float(0.08), m.value / 100.0))
                        let pt = CGPoint(x: center.x + CGFloat(cos(angle)) * r, y: center.y + CGFloat(sin(angle)) * r)
                        if i == 0 { dataPath.move(to: pt) } else { dataPath.addLine(to: pt) }
                    }
                    dataPath.closeSubpath()
                    context.fill(dataPath, with: .color(SieloColors.sand.opacity(0.28)))
                    context.stroke(dataPath, with: .color(SieloColors.sand), lineWidth: 2)
                }

                ForEach(Array(metrics.enumerated()), id: \.element.id) { i, metric in
                    let angle = (-90.0 + Double(i) * 72.0) * .pi / 180.0
                    let labelR = radius + 28
                    let pt = CGPoint(x: center.x + CGFloat(cos(angle)) * labelR, y: center.y + CGFloat(sin(angle)) * labelR)
                    Button {
                        selectedId = (selectedId == metric.id) ? nil : metric.id
                    } label: {
                        VStack(spacing: 1) {
                            Text(metric.label)
                                .font(SieloTypography.labelSmall)
                                .foregroundColor(selectedId == metric.id ? SieloColors.sand : SieloColors.cream)
                            Text("\(Int(metric.value))")
                                .font(SieloFont.urbanist(size: 11, weight: .bold))
                                .foregroundColor(selectedId == metric.id ? SieloColors.sand : SieloColors.textSecondary)
                        }
                    }
                    .position(pt)
                }
            }
        }
    }
}
