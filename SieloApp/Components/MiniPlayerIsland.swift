import SwiftUI
import SieloCoreModels

/// Floating Mini-Player Island matching MiniPlayerIsland.kt:
/// 116pt rotating vinyl record on the left + OxfordBlue pill with top progress bar & 5 thumb controls.
public struct MiniPlayerIsland: View {
    let playbackState: PlaybackState
    let onTogglePlay: () -> Void
    let onToggleMute: () -> Void
    let onSkipPrevious: () -> Void
    let onSkipNext: () -> Void
    let onToggleLoop: () -> Void
    let onTap: () -> Void

    @State private var vinylAngle: Double = 0

    public init(
        playbackState: PlaybackState,
        onTogglePlay: @escaping () -> Void,
        onToggleMute: @escaping () -> Void,
        onSkipPrevious: @escaping () -> Void,
        onSkipNext: @escaping () -> Void,
        onToggleLoop: @escaping () -> Void,
        onTap: @escaping () -> Void
    ) {
        self.playbackState = playbackState
        self.onTogglePlay = onTogglePlay
        self.onToggleMute = onToggleMute
        self.onSkipPrevious = onSkipPrevious
        self.onSkipNext = onSkipNext
        self.onToggleLoop = onToggleLoop
        self.onTap = onTap
    }

    public var body: some View {
        let progress: CGFloat = playbackState.durationMs > 0
            ? min(1, max(0, CGFloat(playbackState.currentPositionMs) / CGFloat(playbackState.durationMs)))
            : 0

        ZStack(alignment: .leading) {
            // Right Card Pill
            VStack(spacing: 0) {
                // Top 2.5pt Progress Bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(SieloColors.slateBlue.opacity(0.35))
                        Rectangle()
                            .fill(SieloColors.sand)
                            .frame(width: geo.size.width * progress)
                    }
                }
                .frame(height: 2.5)

                HStack(spacing: 0) {
                    Spacer().frame(width: 68)

                    VStack(alignment: .leading, spacing: 8) {
                        // Top Row: Title & Artist (full width)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(playbackState.currentTrack?.title ?? "Not Playing")
                                .font(SieloFont.urbanist(size: 15, weight: .bold))
                                .foregroundColor(SieloColors.cream)
                                .lineLimit(1)

                            Text(playbackState.currentTrack?.artist ?? "")
                                .font(SieloFont.urbanist(size: 12, weight: .regular))
                                .foregroundColor(SieloColors.textSecondary)
                                .lineLimit(1)
                        }

                        // Bottom Row: 5 Evenly-Spaced Controls matching Android
                        HStack {
                            Button(action: onToggleLoop) {
                                Image(systemName: playbackState.isLooping ? "repeat.1" : "repeat")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundColor(playbackState.isLooping ? SieloColors.sand : SieloColors.textSecondary)
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Button(action: onSkipPrevious) {
                                Image(systemName: "backward.end.fill")
                                    .font(.system(size: 16))
                                    .foregroundColor(SieloColors.cream)
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Button(action: onTogglePlay) {
                                ZStack {
                                    Circle()
                                        .fill(SieloColors.sand)
                                        .frame(width: 40, height: 40)
                                    if playbackState.isBuffering {
                                        ProgressView()
                                            .progressViewStyle(.circular)
                                            .tint(SieloColors.obsidianBlack)
                                            .scaleEffect(0.8)
                                    } else {
                                        Image(systemName: playbackState.isPlaying ? "pause.fill" : "play.fill")
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundColor(SieloColors.obsidianBlack)
                                            .offset(x: playbackState.isPlaying ? 0 : 1)
                                    }
                                }
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Button(action: onSkipNext) {
                                Image(systemName: "forward.end.fill")
                                    .font(.system(size: 16))
                                    .foregroundColor(SieloColors.cream)
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Button(action: onToggleMute) {
                                Image(systemName: playbackState.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                    .font(.system(size: 15))
                                    .foregroundColor(playbackState.isMuted ? SieloColors.sand : SieloColors.textSecondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.leading, 6)
                    .padding(.trailing, 16)
                    .padding(.vertical, 10)
                }
            }
            .background(SieloColors.oxfordBlue.opacity(0.97))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(SieloColors.borderGlass, lineWidth: 1)
            )
            .padding(.leading, 44)
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)

            // Left Z-Index 2 Rotating Vinyl Disc (104pt matching Android overlap)
            ZStack {
                Circle()
                    .fill(SieloColors.obsidianBlack)
                    .frame(width: 104, height: 104)
                    .overlay(
                        Circle()
                            .stroke(SieloColors.slateBlue.opacity(0.65), lineWidth: 1.5)
                    )

                if let urlString = playbackState.currentTrack?.thumbnailUrl, let url = URL(string: urlString) {
                    AsyncImage(url: url) { phase in
                        if case .success(let image) = phase {
                            image
                                .resizable()
                                .scaledToFill()
                        } else {
                            Circle().fill(SieloColors.surfaceElevated)
                        }
                    }
                    .frame(width: 94, height: 94)
                    .clipShape(Circle())
                } else {
                    Circle()
                        .fill(SieloColors.surfaceElevated)
                        .frame(width: 94, height: 94)
                        .overlay(
                            Image(systemName: "music.note")
                                .foregroundColor(SieloColors.sand)
                        )
                }

                // Spindle center hole
                Circle()
                    .fill(SieloColors.obsidianBlack)
                    .frame(width: 16, height: 16)
                    .overlay(Circle().stroke(SieloColors.sand.opacity(0.75), lineWidth: 1.5))
            }
            .rotationEffect(.degrees(vinylAngle))
            .onTapGesture(perform: onTap)
            .task(id: playbackState.isPlaying) {
                guard playbackState.isPlaying else { return }
                while !Task.isCancelled && playbackState.isPlaying {
                    try? await Task.sleep(nanoseconds: 16_000_000)
                    vinylAngle = (vinylAngle + 0.72).truncatingRemainder(dividingBy: 360)
                }
            }
        }
        .padding(.horizontal, 14)
        .shadow(color: Color.black.opacity(0.45), radius: 14, x: 0, y: 6)
    }
}
