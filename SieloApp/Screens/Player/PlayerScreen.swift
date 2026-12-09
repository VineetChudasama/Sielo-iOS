import SwiftUI
import SieloCoreModels
import SieloCoreAudio
import SieloCoreLyrics

/// Mirrors PlayerScreen.kt + QueueScreen.kt:
/// 3-page Horizontal Pager (Page 0 = Lyrics, Page 1 = Vinyl Now Playing, Page 2 = Queue)
/// with vertical drag-to-dismiss back gesture.
public struct PlayerScreen: View {
    @ObservedObject var playerManager: PlayerManager
    @Binding var dragOffset: CGFloat
    let onClose: () -> Void

    @State private var selectedPage: Int = 1
    @State private var lyrics: SieloLyrics?
    @State private var lyricOffsetMs: Int64 = 0
    @State private var showTransliterated: Bool = false
    @State private var vinylAngle: Double = 0
    @State private var isReorderingQueue: Bool = false
    @StateObject private var glowLoader = ArtworkGlowLoader()

    public init(playerManager: PlayerManager, dragOffset: Binding<CGFloat>, onClose: @escaping () -> Void) {
        self.playerManager = playerManager
        self._dragOffset = dragOffset
        self.onClose = onClose
    }

    public var body: some View {
        let state = playerManager.playbackState

        VStack(spacing: 0) {
            // Top Bar matching Android: X (left), "Now Playing" (center), Queue icon (right)
            HStack {
                Button {
                    if selectedPage != 1 {
                        withAnimation { selectedPage = 1 }
                    } else {
                        onClose()
                    }
                } label: {
                    Image(systemName: selectedPage != 1 ? "chevron.left" : "xmark")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(SieloColors.cream)
                        .frame(width: 40, height: 40)
                }

                Spacer()

                Text(selectedPage == 0 ? "Lyrics" : (selectedPage == 2 ? "Queue" : "Now Playing"))
                    .font(SieloFont.urbanist(size: 18, weight: .bold))
                    .foregroundColor(SieloColors.cream)

                Spacer()

                HStack(spacing: 4) {
                    if selectedPage == 2 {
                        Button {
                            playerManager.toggleShuffle()
                        } label: {
                            Image(systemName: "shuffle")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundColor(state.isShuffle ? SieloColors.sand : SieloColors.textSecondary)
                                .frame(width: 34, height: 34)
                        }
                        Button {
                            Task { await playerManager.toggleCurrentTrackFavorite() }
                        } label: {
                            Image(systemName: playerManager.isCurrentTrackFavorite ? "heart.fill" : "heart")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundColor(playerManager.isCurrentTrackFavorite ? SieloColors.sand : SieloColors.cream)
                                .frame(width: 34, height: 34)
                        }
                    } else {
                        Button {
                            withAnimation { selectedPage = 2 }
                        } label: {
                            Image(systemName: "text.line.first.and.arrowtriangle.forward")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundColor(SieloColors.cream)
                                .frame(width: 40, height: 40)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            TabView(selection: $selectedPage) {
                lyricsPageView(state: state).tag(0)
                nowPlayingPageView(state: state).tag(1)
                queuePageView(state: state).tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background(
            ZStack {
                SieloColors.obsidianBlack
                RadialGradient(
                    colors: [glowLoader.glowColor.opacity(0.28), Color.clear],
                    center: .top,
                    startRadius: 20,
                    endRadius: 460
                )
            }
            .ignoresSafeArea()
        )
        .onChange(of: state.currentTrack?.thumbnailUrl) { newUrl in
            glowLoader.update(urlString: newUrl)
        }
        .onAppear {
            glowLoader.update(urlString: state.currentTrack?.thumbnailUrl)
        }
        .offset(y: max(0, dragOffset))
        .gesture(
            DragGesture()
                .onChanged { value in
                    if value.translation.height > 20 && abs(value.translation.height) > abs(value.translation.width) {
                        dragOffset = value.translation.height
                    }
                }
                .onEnded { value in
                    if value.translation.height > 140 || value.predictedEndTranslation.height > 260 {
                        onClose()
                    } else {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            dragOffset = 0
                        }
                    }
                }
        )
        .task(id: state.currentTrack?.id) {
            guard let track = state.currentTrack else { lyrics = nil; return }
            lyrics = await LrcLibClient.shared.getLyrics(
                trackName: track.title,
                artistName: track.artist,
                durationSec: Int(track.durationSeconds)
            )
        }
    }

    // MARK: - Page 1: Vinyl Now Playing

    private func nowPlayingPageView(state: PlaybackState) -> some View {
        VStack(spacing: 26) {
            Spacer()

            // Rotating Vinyl Disc + Tonearm + Glowing Stylus Tip
            ZStack {
                // Ambient radial glow behind the vinyl
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [SieloColors.sand.opacity(0.24), glowLoader.glowColor.opacity(0.14), Color.clear],
                            center: .center,
                            startRadius: 80,
                            endRadius: 185
                        )
                    )
                    .frame(width: 340, height: 340)

                // Spinning Vinyl Record
                ZStack {
                    // Outer Sand Halo Ring
                    Circle()
                        .stroke(SieloColors.sand.opacity(0.65), lineWidth: 5)
                        .frame(width: 256, height: 256)

                    // Black Vinyl Disc
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color(red: 0.14, green: 0.14, blue: 0.16), Color(red: 0.04, green: 0.04, blue: 0.05)],
                                center: .center,
                                startRadius: 45,
                                endRadius: 126
                            )
                        )
                        .frame(width: 248, height: 248)

                    // Subtle diagonal light sheen
                    Circle()
                        .fill(
                            AngularGradient(
                                colors: [Color.white.opacity(0.08), Color.clear, Color.white.opacity(0.06), Color.clear],
                                center: .center
                            )
                        )
                        .frame(width: 246, height: 246)

                    // Concentric Vinyl Grooves
                    ForEach([76.0, 90.0, 102.0, 114.0], id: \.self) { r in
                        Circle()
                            .stroke(Color.white.opacity(0.07), lineWidth: 0.8)
                            .frame(width: r * 2, height: r * 2)
                    }

                    // Center Album Art Label
                    if let urlStr = state.currentTrack?.thumbnailUrl, let url = URL(string: urlStr) {
                        AsyncImage(url: url) { phase in
                            if case .success(let img) = phase {
                                img.resizable().scaledToFill()
                            } else {
                                Circle().fill(SieloColors.surfaceElevated)
                            }
                        }
                        .frame(width: 128, height: 128)
                        .clipShape(Circle())
                    } else {
                        Circle()
                            .fill(SieloColors.oxfordBlue)
                            .frame(width: 128, height: 128)
                    }

                    // Spindle Center Hole
                    Circle()
                        .fill(SieloColors.obsidianBlack)
                        .frame(width: 16, height: 16)
                        .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1))
                }
                .rotationEffect(.degrees(vinylAngle))
                .task(id: state.isPlaying) {
                    guard state.isPlaying else { return }
                    while !Task.isCancelled && state.isPlaying {
                        try? await Task.sleep(nanoseconds: 16_000_000)
                        vinylAngle = (vinylAngle + 0.5).truncatingRemainder(dividingBy: 360)
                    }
                }

                // Curved Tonearm + Glowing Stylus Tip
                tonearmOverlay(isPlaying: state.isPlaying)
                    .frame(width: 300, height: 280)
                    .allowsHitTesting(false)
            }
            .frame(height: 280)

            // Track Info
            VStack(spacing: 6) {
                Text(state.currentTrack?.title ?? "Not Playing")
                    .font(SieloFont.urbanist(size: 21, weight: .bold))
                    .foregroundColor(SieloColors.cream)
                    .lineLimit(1)
                Text(state.currentTrack?.artist ?? "")
                    .font(SieloFont.urbanist(size: 14, weight: .regular))
                    .foregroundColor(SieloColors.textSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 24)

            // Waveform Scrubber
            VStack(spacing: 8) {
                WaveformProgressBar(
                    currentMs: state.currentPositionMs,
                    durationMs: state.durationMs,
                    isPlaying: state.isPlaying,
                    accentColor: SieloColors.sand,
                    onSeek: { playerManager.seekTo($0) }
                )

                HStack {
                    Text(formatMs(state.currentPositionMs))
                    Spacer()
                    Text(formatMs(state.durationMs))
                }
                .font(SieloFont.urbanist(size: 12, weight: .medium))
                .foregroundColor(SieloColors.textSecondary)
            }
            .padding(.horizontal, 24)

            // Bottom 5 Controls: Lyrics icon, Prev circle, Play/Pause Sand circle, Next circle, Loop icon
            HStack(spacing: 22) {
                Button {
                    withAnimation { selectedPage = 0 }
                } label: {
                    Image(systemName: "waveform")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(SieloColors.cream)
                        .frame(width: 40, height: 40)
                }

                Button { playerManager.skipPrevious() } label: {
                    ZStack {
                        Circle()
                            .fill(SieloColors.oxfordBlue.opacity(0.9))
                            .frame(width: 52, height: 52)
                            .overlay(Circle().stroke(SieloColors.slateBlue.opacity(0.35), lineWidth: 1))
                        Image(systemName: "backward.end.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(SieloColors.cream)
                    }
                }

                Button { playerManager.togglePlayPause() } label: {
                    ZStack {
                        Circle()
                            .fill(SieloColors.sand)
                            .frame(width: 70, height: 70)
                            .shadow(color: SieloColors.sand.opacity(0.28), radius: 12, x: 0, y: 4)
                        Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundColor(SieloColors.obsidianBlack)
                            .offset(x: state.isPlaying ? 0 : 2)
                    }
                }

                Button { playerManager.skipNext() } label: {
                    ZStack {
                        Circle()
                            .fill(SieloColors.oxfordBlue.opacity(0.9))
                            .frame(width: 52, height: 52)
                            .overlay(Circle().stroke(SieloColors.slateBlue.opacity(0.35), lineWidth: 1))
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(SieloColors.cream)
                    }
                }

                Button { playerManager.toggleLoop() } label: {
                    Image(systemName: state.isLooping ? "repeat.1" : "repeat")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(state.isLooping ? SieloColors.sand : SieloColors.cream)
                        .frame(width: 40, height: 40)
                }
            }
            .padding(.bottom, 12)

            Spacer()
        }
    }

    private func tonearmOverlay(isPlaying: Bool) -> some View {
        ZStack {
            // Pivot ring at top-right
            Circle()
                .fill(SieloColors.oxfordBlue)
                .frame(width: 22, height: 22)
                .overlay(Circle().stroke(SieloColors.slateBlue.opacity(0.6), lineWidth: 2))
                .position(x: 276, y: 54)

            // Secondary rest pin lower-right
            Circle()
                .fill(SieloColors.obsidianBlack)
                .frame(width: 14, height: 14)
                .overlay(Circle().stroke(SieloColors.slateBlue.opacity(0.5), lineWidth: 1.5))
                .position(x: 268, y: 178)

            // Curved arm + glowing stylus tip rotating around pivot
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 276, y: 54))
                    path.addQuadCurve(
                        to: CGPoint(x: 204, y: 142),
                        control: CGPoint(x: 268, y: 108)
                    )
                }
                .stroke(
                    LinearGradient(
                        colors: [SieloColors.slateBlue.opacity(0.9), SieloColors.cream.opacity(0.65)],
                        startPoint: .topTrailing,
                        endPoint: .bottomLeading
                    ),
                    style: StrokeStyle(lineWidth: 3.5, lineCap: .round)
                )

                // Glowing stylus head
                Circle()
                    .fill(SieloColors.sand)
                    .frame(width: 10, height: 10)
                    .shadow(color: SieloColors.sand, radius: 8)
                    .shadow(color: Color.white.opacity(0.9), radius: 3)
                    .position(x: 204, y: 142)
            }
            .rotationEffect(.degrees(isPlaying ? 0 : -18), anchor: UnitPoint(x: 276.0 / 300.0, y: 54.0 / 280.0))
            .animation(.spring(response: 0.45, dampingFraction: 0.8), value: isPlaying)
        }
    }

    // MARK: - Page 0: Synced Lyrics

    private func lyricsPageView(state: PlaybackState) -> some View {
        VStack(spacing: 12) {
            HStack {
                Button("-0.5s") { lyricOffsetMs -= 500 }
                Button("Reset") { lyricOffsetMs = 0 }
                Button("+0.5s") { lyricOffsetMs += 500 }
                Spacer()
                Button(showTransliterated ? "Original" : "Romanize") {
                    showTransliterated.toggle()
                }
            }
            .font(SieloTypography.labelMedium)
            .foregroundColor(SieloColors.sand)
            .padding(.horizontal, 20)

            if let lines = lyrics?.lines, !lines.isEmpty {
                let effectivePos = state.currentPositionMs + lyricOffsetMs
                let activeIdx = lines.lastIndex(where: { $0.timestampMs <= effectivePos }) ?? 0

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { idx, line in
                            let text = showTransliterated ? HomophonicTransliterator.transliterate(line.text) : line.text
                            Button {
                                playerManager.seekTo(max(0, line.timestampMs - lyricOffsetMs))
                            } label: {
                                Text(text)
                                    .font(SieloFont.urbanist(size: idx == activeIdx ? 22 : 17, weight: idx == activeIdx ? .bold : .medium))
                                    .foregroundColor(idx == activeIdx ? SieloColors.cream : SieloColors.textSecondary.opacity(0.65))
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .padding(24)
                }
            } else if let plain = lyrics?.plainLyrics, !plain.isEmpty {
                ScrollView {
                    Text(showTransliterated ? HomophonicTransliterator.transliterate(plain) : plain)
                        .font(SieloTypography.bodyLarge)
                        .foregroundColor(SieloColors.cream)
                        .padding(24)
                }
            } else {
                Spacer()
                Text("No lyrics available for this track.")
                    .font(SieloTypography.bodyMedium)
                    .foregroundColor(SieloColors.textSecondary)
                Spacer()
            }
        }
    }

    // MARK: - Page 2: Queue

    private func queuePageView(state: PlaybackState) -> some View {
        let upcomingStart = min(state.queue.count, max(0, state.queueIndex + 1))
        let upcoming = Array(state.queue[upcomingStart...])

        return List {
            if let cur = state.currentTrack {
                Section("NOW PLAYING") {
                    HStack(spacing: 12) {
                        TrackArtworkView(title: cur.title, artist: cur.artist, urlString: cur.thumbnailUrl, size: 46, cornerRadius: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cur.title).font(SieloTypography.titleSmall).foregroundColor(SieloColors.sand).lineLimit(1)
                            Text(cur.artist).font(SieloTypography.bodySmall).foregroundColor(SieloColors.textSecondary).lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "waveform").foregroundColor(SieloColors.sand)
                    }
                    .listRowBackground(SieloColors.oxfordBlue)
                }
            }

            Section {
                ForEach(Array(upcoming.enumerated()), id: \.element.id) { offset, track in
                    Button {
                        playerManager.playTrack(track, queue: state.queue, resetScope: false)
                    } label: {
                        HStack(spacing: 12) {
                            TrackArtworkView(title: track.title, artist: track.artist, urlString: track.thumbnailUrl, size: 46, cornerRadius: 8)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title).font(SieloTypography.bodyLarge).foregroundColor(SieloColors.cream).lineLimit(1)
                                Text(track.artist).font(SieloTypography.bodySmall).foregroundColor(SieloColors.textSecondary).lineLimit(1)
                            }
                            Spacer()
                        }
                    }
                    .listRowBackground(SieloColors.oxfordBlue)
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                                playerManager.removeTrackFromQueue(at: upcomingStart + offset)
                            }
                        } label: {
                            Label("Remove", systemImage: "trash.fill")
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                                playerManager.removeTrackFromQueue(at: upcomingStart + offset)
                            }
                        } label: {
                            Label("Remove", systemImage: "trash.fill")
                        }
                    }
                }
                .onMove { from, to in
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                        playerManager.reorderUpcomingTracks(fromOffsets: from, toOffset: to)
                    }
                }
            } header: {
                HStack(spacing: 8) {
                    Text("UP NEXT (\(upcoming.count))")
                        .font(SieloTypography.labelMedium)
                        .foregroundColor(SieloColors.textSecondary)
                    Spacer()
                    Button {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                            isReorderingQueue.toggle()
                        }
                    } label: {
                        Text(isReorderingQueue ? "Done" : "Reorder")
                            .font(SieloTypography.labelSmall)
                            .foregroundColor(isReorderingQueue ? SieloColors.obsidianBlack : SieloColors.cream)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(isReorderingQueue ? SieloColors.sageGreen : SieloColors.oxfordBlue)
                            .clipShape(Capsule())
                    }
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            playerManager.shuffleQueue()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "shuffle")
                            Text("Shuffle")
                        }
                        .font(SieloTypography.labelSmall)
                        .foregroundColor(SieloColors.obsidianBlack)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(SieloColors.sand)
                        .clipShape(Capsule())
                    }
                }
            }
        }
        .environment(\.editMode, .constant(isReorderingQueue ? .active : .inactive))
        .animation(.spring(response: 0.32, dampingFraction: 0.8), value: state.queue)
        .scrollContentBackground(.hidden)
        .background(SieloColors.obsidianBlack)
    }

    private func formatMs(_ ms: Int64) -> String {
        let totalSec = max(0, ms / 1000)
        return String(format: "%d:%02d", totalSec / 60, totalSec % 60)
    }
}
