import SwiftUI
import GoogleSignIn
import SieloCoreModels
import SieloCoreNetwork
import SieloCoreAudio

/// Root iOS shell mirroring MainActivity.kt with all 5 tabs, native iOS NavigationStack swipe-back,
/// MiniPlayerIsland, drag-to-dismiss PlayerScreen, Deep Links, Auth & Onboarding sheets.
public struct SieloRootView: View {
    @EnvironmentObject private var container: SieloContainer
    @EnvironmentObject private var playerManager: PlayerManager
    @EnvironmentObject private var userManager: UserManager
    @StateObject private var router = SieloRouter()

    @State private var showLaunchReveal = true
    @State private var playerDragOffset: CGFloat = 0

    public init() {}

    public var body: some View {
        let playbackState = playerManager.playbackState

        ZStack(alignment: .bottom) {
            SieloColors.obsidianBlack.ignoresSafeArea()

            // Per-tab NavigationStacks for native iOS interactive edge-swipe back
            TabView(selection: $router.selectedTab) {
                NavigationStack(path: $router.homePath) {
                    HomeScreen(router: router)
                        .navigationDestination(for: SieloRoute.self) { routeDestination($0) }
                }
                .tag(SieloTab.home)

                NavigationStack(path: $router.searchPath) {
                    SearchScreen(router: router)
                        .navigationDestination(for: SieloRoute.self) { routeDestination($0) }
                }
                .tag(SieloTab.search)

                NavigationStack(path: $router.echoPath) {
                    ListenTogetherScreen(router: router)
                        .navigationDestination(for: SieloRoute.self) { routeDestination($0) }
                }
                .tag(SieloTab.echo)

                NavigationStack(path: $router.statsPath) {
                    StatsScreen()
                        .navigationDestination(for: SieloRoute.self) { routeDestination($0) }
                }
                .tag(SieloTab.stats)

                NavigationStack(path: $router.profilePath) {
                    ProfileScreen(router: router)
                        .navigationDestination(for: SieloRoute.self) { routeDestination($0) }
                }
                .tag(SieloTab.profile)
            }
            .toolbar(.hidden, for: .tabBar)

            // Floating Mini-Player Island + Floating Bottom Bar
            VStack(spacing: 8) {
                if playbackState.currentTrack != nil && !router.isPlayerExpanded && !router.isInsideRoomScreen {
                    MiniPlayerIsland(
                        playbackState: playbackState,
                        onTogglePlay: { container.playerManager.togglePlayPause() },
                        onToggleMute: { container.playerManager.toggleMute() },
                        onSkipPrevious: { container.playerManager.skipPrevious() },
                        onSkipNext: { container.playerManager.skipNext() },
                        onToggleLoop: { container.playerManager.toggleLoop() },
                        onTap: {
                            withAnimation(.spring(response: 0.38, dampingFraction: 0.85)) {
                                router.isPlayerExpanded = true
                            }
                        }
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                if router.isBottomBarVisible {
                    SieloBottomBar(selectedTab: $router.selectedTab) { tab in
                        router.selectTab(tab)
                    }
                    .transition(.opacity)
                }
            }
            .padding(.bottom, 4)

            // Full-Screen Vinyl, Lyrics & Queue Player with vertical drag-to-dismiss
            if router.isPlayerExpanded {
                PlayerScreen(
                    playerManager: container.playerManager,
                    dragOffset: $playerDragOffset,
                    onClose: {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
                            router.isPlayerExpanded = false
                            playerDragOffset = 0
                        }
                    }
                )
                .transition(.move(edge: .bottom))
                .zIndex(10)
            }

            if showLaunchReveal {
                SieloLaunchReveal {
                    showLaunchReveal = false
                }
                .zIndex(20)
            }

            if let training = userManager.trainingProgress, !showLaunchReveal {
                VStack {
                    HStack {
                        Spacer()
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(training.isCompleted ? "Model Ready" : "Personalizing Sielo")
                                    .font(SieloTypography.labelMedium)
                                    .foregroundColor(SieloColors.sand)
                                Spacer()
                                Text("\(Int(training.progress * 100))%")
                                    .font(SieloTypography.labelSmall)
                                    .foregroundColor(SieloColors.cream)
                            }
                            Text(training.statusText)
                                .font(SieloTypography.labelSmall)
                                .foregroundColor(SieloColors.textSecondary)
                                .lineLimit(1)
                            ProgressView(value: min(max(training.progress, 0.0), 1.0))
                                .tint(SieloColors.sand)
                        }
                        .frame(width: 230)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(SieloColors.oxfordBlue.opacity(0.96))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .stroke(SieloColors.sand.opacity(0.45), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                    }
                    .padding(.top, 8)
                    .padding(.trailing, 12)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(30)
            }
        }
        .sheet(isPresented: Binding(
            get: { userManager.isAuthDialogOpen && !showLaunchReveal },
            set: { userManager.isAuthDialogOpen = $0 }
        )) {
            AuthDialogView(userManager: userManager)
        }
        .fullScreenCover(isPresented: Binding(
            get: { userManager.isOnboardingOpen && !showLaunchReveal },
            set: { userManager.isOnboardingOpen = $0 }
        )) {
            NewUserOnboardingScreen(userManager: userManager)
        }
        .sheet(isPresented: Binding(
            get: { userManager.showConnectYouTubePrompt && !showLaunchReveal && !userManager.isAuthDialogOpen && !userManager.isOnboardingOpen },
            set: { userManager.showConnectYouTubePrompt = $0 }
        )) {
            ConnectYouTubePromptSheet(userManager: userManager)
                .presentationDetents([.medium])
        }
        .onOpenURL { url in
            if GIDSignIn.sharedInstance.handle(url) { return }
            router.handleDeepLink(url)
        }
        .onChange(of: router.pendingDeepLinkAction) { action in
            guard let action else { return }
            router.pendingDeepLinkAction = nil
            Task { await executeDeepLink(action) }
        }
        .onAppear {
            if userManager.currentUser == nil && !userManager.isOnboardingOpen {
                userManager.isAuthDialogOpen = true
            }
        }
    }

    @ViewBuilder
    private func routeDestination(_ route: SieloRoute) -> some View {
        switch route {
        case .settings:
            SettingsScreen(router: router)
        case .userPlaylists:
            UserPlaylistsScreen(router: router)
        case .artistProfile(let artist):
            ArtistProfileScreen(artist: artist)
        case .playlistDetail(let id, let title):
            PlaylistDetailScreen(playlistId: id, title: title)
        case .genreDetail(let genre):
            GenreOrCategoryDetailScreen(title: genre)
        case .searchCategory(let category):
            GenreOrCategoryDetailScreen(title: category)
        case .albumDetail(let album):
            GenreOrCategoryDetailScreen(title: album.title)
        }
    }

    private func executeDeepLink(_ action: DeepLinkAction) async {
        switch action {
        case .playTrack(let id, let title, let artist):
            if let title, let artist {
                let placeholder = SieloTrack(id: id, title: title, artist: artist)
                container.playerManager.playTrack(placeholder)
            }
            if let resolved = await InnerTubeClient.shared.resolveTrackById(id) {
                container.playerManager.playTrack(resolved)
            }
        case .openAlbum(let id, let artist):
            if let artist {
                router.push(.artistProfile(SieloArtist(id: artist.lowercased(), name: artist)), in: .home)
            } else {
                let tracks = await InnerTubeClient.shared.getAlbumSongs(id)
                if let first = tracks.first {
                    container.playerManager.playAlbum(tracks: tracks)
                    _ = first
                }
            }
        case .joinRoom(let url, let key):
            let name = container.userManager.currentUser?.name ?? "Listener"
            _ = container.listenTogetherManager.joinRoom(rawInput: url, keyOverride: key, userName: name)
        case .openArtist(let name):
            router.push(.artistProfile(SieloArtist(id: name.lowercased(), name: name)), in: .home)
        }
    }
}

private struct ConnectYouTubePromptSheet: View {
    @EnvironmentObject private var container: SieloContainer
    @ObservedObject var userManager: UserManager
    @State private var isConnecting = false
    @State private var statusMessage = ""

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(Color(hex: 0xFF4E45).opacity(0.18))
                    .frame(width: 64, height: 64)
                Image(systemName: "play.rectangle.fill")
                    .font(.system(size: 28))
                    .foregroundColor(Color(hex: 0xFF4E45))
            }

            Text("Connect YouTube & YT Music")
                .font(SieloFont.sora(size: 20, weight: .bold))
                .foregroundColor(SieloColors.cream)

            Text("Import all playlists you created on YouTube & YouTube Music, your liked songs, and subscribed artists in one tap to personalize your recommendations.")
                .font(SieloTypography.bodyMedium)
                .foregroundColor(SieloColors.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)

            if !statusMessage.isEmpty {
                Text(statusMessage)
                    .font(SieloTypography.labelMedium)
                    .foregroundColor(SieloColors.sageGreen)
                    .multilineTextAlignment(.center)
            }

            Button {
                Task {
                    isConnecting = true
                    do {
                        let summary = try await YouTubeAccountImporter.shared.connectAndImport(
                            userManager: userManager,
                            playlistsRepo: container.playlistsRepository,
                            database: container.database
                        )
                        statusMessage = "Imported \(summary.playlistsImported) playlists, \(summary.likedSongsImported) liked songs, \(summary.artistsAdded) artists!"
                        try? await Task.sleep(nanoseconds: 1_200_000_000)
                        userManager.showConnectYouTubePrompt = false
                    } catch {
                        statusMessage = error.localizedDescription
                    }
                    isConnecting = false
                }
            } label: {
                HStack {
                    if isConnecting { ProgressView().tint(SieloColors.obsidianBlack) }
                    Text(isConnecting ? "Importing Playlists & Likes..." : "Connect YouTube & YT Music")
                        .font(SieloFont.urbanist(size: 15, weight: .bold))
                }
                .foregroundColor(SieloColors.obsidianBlack)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(SieloColors.sand)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .disabled(isConnecting)

            Button("Maybe Later") {
                userManager.showConnectYouTubePrompt = false
            }
            .font(SieloTypography.labelLarge)
            .foregroundColor(SieloColors.textSecondary)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SieloColors.obsidianBlack.ignoresSafeArea())
    }
}
