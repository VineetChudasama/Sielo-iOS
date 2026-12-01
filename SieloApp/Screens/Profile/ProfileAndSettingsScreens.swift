import SwiftUI
import UniformTypeIdentifiers
import SieloCoreModels
import SieloCoreDatabase
import SieloCoreAudio
import SieloCorePlaylistImport
import SieloCoreRecommendations

// MARK: - ProfileScreen (mirrors ProfileScreen.kt)

public struct ProfileScreen: View {
    @EnvironmentObject private var container: SieloContainer
    @EnvironmentObject private var userManager: UserManager
    @EnvironmentObject private var playlistsRepo: UserPlaylistsRepository
    @ObservedObject var router: SieloRouter

    @State private var favorites: [FavoriteTrackEntity] = []
    @State private var heavyRepeat: [SongStat] = []
    @State private var showLikedSheet = false
    @State private var showHistorySheet = false
    @State private var showEditProfile = false
    @State private var selectedActionTrack: SieloTrack?

    public init(router: SieloRouter) {
        self.router = router
    }

    public var body: some View {
        let user = userManager.currentUser

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                // Header Card (mirrors ProfileScreen.kt)
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 14) {
                        if let photoStr = user?.photoUrl, let photoUrl = URL(string: photoStr) {
                            AsyncImage(url: photoUrl) { phase in
                                if case .success(let img) = phase {
                                    img.resizable().scaledToFill()
                                } else {
                                    initialAvatar(name: user?.name ?? "S")
                                }
                            }
                            .frame(width: 68, height: 68)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(SieloColors.sand.opacity(0.6), lineWidth: 1.5))
                        } else {
                            initialAvatar(name: user?.name ?? "S")
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                Text(user?.name ?? "Guest Listener")
                                    .font(SieloFont.sora(size: 20, weight: .bold))
                                    .foregroundColor(SieloColors.cream)
                                if user != nil && user?.provider != .guest {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.caption)
                                        .foregroundColor(SieloColors.sand)
                                }
                            }
                            if let handle = user?.username, !handle.isEmpty {
                                Text("@\(handle)")
                                    .font(SieloTypography.labelMedium)
                                    .foregroundColor(SieloColors.sand)
                            } else {
                                Text(user?.email ?? "Not signed in")
                                    .font(SieloTypography.bodySmall)
                                    .foregroundColor(SieloColors.textSecondary)
                            }
                        }

                        Spacer()
                    }

                    if let bio = user?.bio, !bio.isEmpty {
                        Text(bio)
                            .font(SieloTypography.bodySmall)
                            .foregroundColor(SieloColors.textSecondary)
                            .lineLimit(3)
                    }

                    HStack(spacing: 10) {
                        if user != nil && user?.provider != .guest {
                            Button {
                                showEditProfile = true
                            } label: {
                                Label("Edit Profile", systemImage: "pencil")
                                    .font(SieloTypography.labelMedium)
                                    .foregroundColor(SieloColors.cream)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(SieloColors.surfaceElevated)
                                    .clipShape(Capsule())
                            }
                        }

                        Button {
                            userManager.isOnboardingOpen = true
                        } label: {
                            Label("Edit Taste", systemImage: "sparkles")
                                .font(SieloTypography.labelMedium)
                                .foregroundColor(SieloColors.sand)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(SieloColors.surfaceElevated)
                                .clipShape(Capsule())
                        }

                        Spacer()

                        Button {
                            if user == nil || user?.provider == .guest {
                                userManager.isAuthDialogOpen = true
                            } else {
                                Task { await userManager.signOut() }
                            }
                        } label: {
                            Text(user == nil || user?.provider == .guest ? "Sign In" : "Log Out")
                                .font(SieloTypography.labelMedium)
                                .foregroundColor(SieloColors.obsidianBlack)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(SieloColors.sand)
                                .clipShape(Capsule())
                        }
                    }
                }
                .padding(16)
                .background(SieloColors.oxfordBlue)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(SieloColors.borderGlass, lineWidth: 1))

                // Your Music Bento Grid (2x2 with instant Play on Liked Songs)
                Text("Your Music")
                    .font(SieloFont.sora(size: 20, weight: .bold))
                    .foregroundColor(SieloColors.sand)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ZStack(alignment: .bottomTrailing) {
                        bentoCard(title: "Liked Songs", subtitle: "\(favorites.count) tracks", icon: "heart.fill", accent: Color(hex: 0x6B2D5C)) {
                            showLikedSheet = true
                        }
                        if !favorites.isEmpty {
                            Button {
                                let tracks = favorites.map { SieloTrack(id: $0.id, title: $0.title, artist: $0.artist, thumbnailUrl: $0.thumbnailUrl) }
                                container.playerManager.playAlbum(tracks: tracks)
                            } label: {
                                Image(systemName: "play.fill")
                                    .font(.caption)
                                    .foregroundColor(SieloColors.obsidianBlack)
                                    .padding(9)
                                    .background(SieloColors.sand)
                                    .clipShape(Circle())
                            }
                            .padding(10)
                        }
                    }
                    bentoCard(title: "Playlists", subtitle: "\(playlistsRepo.playlists.count) lists", icon: "music.note.list", accent: SieloColors.slateBlue) {
                        router.push(.userPlaylists, in: .profile)
                    }
                    bentoCard(title: "History", subtitle: "Recently played", icon: "clock.arrow.circlepath", accent: SieloColors.sageGreen) {
                        showHistorySheet = true
                    }
                    bentoCard(title: "Downloads", subtitle: "\(OfflineCacheManager.shared.getCachedTracks().count) cached", icon: "arrow.down.circle.fill", accent: SieloColors.sand) {
                        router.push(.playlistDetail(id: UserPlaylist.downloadedCacheId, title: "Downloaded Cache"), in: .profile)
                    }
                }

                // Favorite Artists + Add Artists
                HStack {
                    Text("Favorite Artists")
                        .font(SieloFont.sora(size: 19, weight: .bold))
                        .foregroundColor(SieloColors.sand)
                    Spacer()
                    Button {
                        userManager.isOnboardingOpen = true
                    } label: {
                        Text("+ Add Artists")
                            .font(SieloTypography.labelSmall)
                            .foregroundColor(SieloColors.sand)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(SieloColors.oxfordBlue)
                            .clipShape(Capsule())
                    }
                }

                if let favArtists = user?.favoriteArtists, !favArtists.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(favArtists, id: \.self) { name in
                                Button {
                                    router.push(.artistProfile(SieloArtist(id: name.lowercased(), name: name)), in: .profile)
                                } label: {
                                    VStack(spacing: 6) {
                                        ArtistAvatarView(name: name, imageUrl: nil, size: 70)
                                        Text(name)
                                            .font(SieloTypography.labelSmall)
                                            .foregroundColor(SieloColors.cream)
                                            .lineLimit(1)
                                    }
                                    .frame(width: 76)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // On Heavy Repeat + PLAY HEAVY ROTATION
                if !heavyRepeat.isEmpty {
                    HStack {
                        Text("On Heavy Repeat")
                            .font(SieloFont.sora(size: 19, weight: .bold))
                            .foregroundColor(SieloColors.sand)
                        Spacer()
                        Button {
                            let tracks = heavyRepeat.map {
                                SieloTrack(id: $0.songId, title: $0.songTitle, artist: $0.artistName, thumbnailUrl: $0.thumbnailUrl)
                            }
                            container.playerManager.playAlbum(tracks: tracks)
                        } label: {
                            Label("PLAY ALL", systemImage: "play.fill")
                                .font(SieloTypography.labelSmall)
                                .foregroundColor(SieloColors.obsidianBlack)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(SieloColors.sand)
                                .clipShape(Capsule())
                        }
                    }

                    ForEach(Array(heavyRepeat.prefix(10).enumerated()), id: \.offset) { idx, song in
                        let track = SieloTrack(id: song.songId, title: song.songTitle, artist: song.artistName, thumbnailUrl: song.thumbnailUrl)
                        HStack(spacing: 12) {
                            Text("#\(idx + 1)")
                                .font(SieloTypography.titleSmall)
                                .foregroundColor(SieloColors.sand)
                                .frame(width: 26, alignment: .leading)
                            TrackArtworkView(title: song.songTitle, artist: song.artistName, urlString: song.thumbnailUrl, size: 46, cornerRadius: 8)
                            VStack(alignment: .leading) {
                                Text(song.songTitle).font(SieloTypography.titleSmall).foregroundColor(SieloColors.cream).lineLimit(1)
                                Text(song.artistName).font(SieloTypography.bodySmall).foregroundColor(SieloColors.textSecondary).lineLimit(1)
                            }
                            Spacer()
                            Text("\(song.playCount)x").font(SieloTypography.labelSmall).foregroundColor(SieloColors.sageGreen)
                            Button { selectedActionTrack = track } label: {
                                Image(systemName: "ellipsis").foregroundColor(SieloColors.textSecondary).padding(6)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(10)
                        .background(SieloColors.oxfordBlue)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            let tracks = heavyRepeat.map {
                                SieloTrack(id: $0.songId, title: $0.songTitle, artist: $0.artistName, thumbnailUrl: $0.thumbnailUrl)
                            }
                            container.playerManager.playTrack(tracks[idx], queue: tracks)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 160)
        }
        .background(SieloColors.obsidianBlack.ignoresSafeArea())
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { router.push(.userPlaylists, in: .profile) } label: {
                    Image(systemName: "music.note.list").foregroundColor(SieloColors.cream)
                }
                Button { router.push(.settings, in: .profile) } label: {
                    Image(systemName: "gearshape.fill").foregroundColor(SieloColors.cream)
                }
            }
        }
        .sheet(isPresented: $showEditProfile) {
            EditProfileSheet(userManager: userManager, cloudSyncManager: container.cloudSyncManager)
        }
        .sheet(item: $selectedActionTrack) { track in
            SongActionsSheet(track: track) { artistName in
                router.push(.artistProfile(SieloArtist(id: artistName.lowercased(), name: artistName)), in: .profile)
            }
        }
        .sheet(isPresented: $showLikedSheet) {
            NavigationStack {
                List(favorites) { fav in
                    Button {
                        let tracks = favorites.map { SieloTrack(id: $0.id, title: $0.title, artist: $0.artist, thumbnailUrl: $0.thumbnailUrl) }
                        if let match = tracks.first(where: { $0.id == fav.id }) {
                            container.playerManager.playTrack(match, queue: tracks)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            TrackArtworkView(title: fav.title, artist: fav.artist, urlString: fav.thumbnailUrl, size: 46, cornerRadius: 8)
                            VStack(alignment: .leading) {
                                Text(fav.title).foregroundColor(SieloColors.cream).lineLimit(1)
                                Text(fav.artist).font(.caption).foregroundColor(SieloColors.textSecondary).lineLimit(1)
                            }
                        }
                    }
                    .listRowBackground(SieloColors.oxfordBlue)
                }
                .scrollContentBackground(.hidden)
                .background(SieloColors.obsidianBlack)
                .navigationTitle("Liked Songs")
            }
        }
        .sheet(isPresented: $showHistorySheet) {
            NavigationStack {
                HistorySheetView(database: container.database, playerManager: container.playerManager)
            }
        }
        .task {
            favorites = (try? await container.database.favorites.getAllFavoritesList()) ?? []
            heavyRepeat = (try? await container.database.listeningHistory.getTopSongsSnapshot(sinceMs: 0, limit: 10)) ?? []
        }
    }

    private func initialAvatar(name: String) -> some View {
        Circle()
            .fill(SieloColors.surfaceElevated)
            .frame(width: 68, height: 68)
            .overlay(
                Text(String(name.prefix(1)).uppercased())
                    .font(SieloTypography.headlineLarge)
                    .foregroundColor(SieloColors.sand)
            )
    }

    private func bentoCard(title: String, subtitle: String, icon: String, accent: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon).foregroundColor(accent).font(.title3)
                Text(title).font(SieloTypography.titleMedium).foregroundColor(SieloColors.cream)
                Text(subtitle).font(SieloTypography.bodySmall).foregroundColor(SieloColors.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(
                LinearGradient(colors: [accent.opacity(0.18), SieloColors.oxfordBlue], startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(SieloColors.borderGlass, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

private struct EditProfileSheet: View {
    @ObservedObject var userManager: UserManager
    @ObservedObject var cloudSyncManager: CloudSyncManager
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var username = ""
    @State private var bio = ""
    @State private var status = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Display Name") {
                    TextField("Your name", text: $name)
                }
                Section("Username (@handle)") {
                    TextField("username", text: $username)
                        .textInputAutocapitalization(.never)
                    if !status.isEmpty {
                        Text(status).font(.caption).foregroundColor(SieloColors.sand)
                    }
                }
                Section("Bio (160 chars)") {
                    TextField("About your music taste...", text: $bio)
                }
            }
            .scrollContentBackground(.hidden)
            .background(SieloColors.obsidianBlack)
            .navigationTitle("Edit Profile")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        Task {
                            if !username.isEmpty {
                                let (ok, msg) = await userManager.checkUsernameAvailability(username)
                                if !ok { status = msg; return }
                                _ = await userManager.claimUsername(username)
                            }
                            if var user = userManager.currentUser {
                                if !name.isEmpty { user.name = name }
                                user.bio = String(bio.prefix(160))
                                userManager.saveUser(user)
                                await cloudSyncManager.backupAll(profile: user)
                            }
                            dismiss()
                        }
                    }
                    .foregroundColor(SieloColors.sand)
                }
            }
            .onAppear {
                name = userManager.currentUser?.name ?? ""
                username = userManager.currentUser?.username ?? ""
                bio = userManager.currentUser?.bio ?? ""
            }
        }
    }
}

private struct HistorySheetView: View {
    let database: SieloDatabase
    let playerManager: PlayerManager
    @State private var events: [ListeningEventEntity] = []

    var body: some View {
        List(events) { ev in
            Button {
                let track = SieloTrack(id: ev.songId, title: ev.songTitle, artist: ev.artistName, album: ev.albumName, thumbnailUrl: ev.thumbnailUrl)
                playerManager.playTrack(track)
            } label: {
                VStack(alignment: .leading) {
                    Text(ev.songTitle).foregroundColor(SieloColors.cream)
                    Text(ev.artistName).font(.caption).foregroundColor(SieloColors.textSecondary)
                }
            }
            .listRowBackground(SieloColors.oxfordBlue)
        }
        .scrollContentBackground(.hidden)
        .background(SieloColors.obsidianBlack)
        .navigationTitle("Listening History")
        .task {
            events = (try? await database.listeningHistory.getAllHistoryList(limit: 100)) ?? []
        }
    }
}

// MARK: - SettingsScreen (12 Subscreens with native iOS NavigationLink swipe-back)

public struct SettingsScreen: View {
    @EnvironmentObject private var container: SieloContainer
    @ObservedObject var router: SieloRouter

    public init(router: SieloRouter) {
        self.router = router
    }

    public var body: some View {
        let settings = container.settingsRepository

        List {
            Section("Account") {
                NavigationLink("Account & @Username") {
                    AccountSettingsSubscreen(userManager: container.userManager)
                }
                NavigationLink("Connected Services") {
                    YouTubeHistoryImportView()
                }
            }

            Section("Audio & Playback") {
                NavigationLink("Audio Quality & Equalizer") {
                    AudioPlaybackSettingsView(settings: settings)
                }
                NavigationLink("Player Behavior") {
                    PlayerBehaviorSettingsView(settings: settings)
                }
                NavigationLink("Audio Output") {
                    Form {
                        Toggle("Pause on Disconnect", isOn: Binding(
                            get: { settings.pauseOnDisconnect },
                            set: { settings.pauseOnDisconnect = $0; container.playerManager.pauseOnDisconnect = $0 }
                        ))
                        Toggle("Bluetooth Auto-Resume", isOn: Binding(get: { settings.bluetoothAutoResume }, set: { settings.bluetoothAutoResume = $0 }))
                        Toggle("Volume Normalization", isOn: Binding(get: { settings.volumeNormalization }, set: { settings.volumeNormalization = $0 }))
                    }
                    .scrollContentBackground(.hidden).background(SieloColors.obsidianBlack)
                    .navigationTitle("Audio Output")
                }
            }

            Section("Storage, Appearance & Privacy") {
                NavigationLink("Downloads & Storage (\(settings.cacheSizeFormatted))") {
                    Form {
                        Toggle("Download on Wi-Fi Only", isOn: Binding(get: { settings.downloadWifiOnly }, set: { settings.downloadWifiOnly = $0 }))
                        Toggle("Auto-Sync Imported Playlists", isOn: Binding(get: { settings.playlistAutoSyncEnabled }, set: { settings.playlistAutoSyncEnabled = $0 }))
                        Button("Clear Offline Cache", role: .destructive) { settings.clearCache() }
                    }
                    .scrollContentBackground(.hidden).background(SieloColors.obsidianBlack)
                    .navigationTitle("Downloads & Storage")
                }
                NavigationLink("Appearance") {
                    Form {
                        Toggle("OLED Dark Theme", isOn: Binding(get: { settings.oledDarkTheme }, set: { settings.oledDarkTheme = $0 }))
                        Toggle("Dynamic Artwork Tint", isOn: Binding(get: { settings.dynamicArtworkTint }, set: { settings.dynamicArtworkTint = $0 }))
                    }
                    .scrollContentBackground(.hidden).background(SieloColors.obsidianBlack)
                    .navigationTitle("Appearance")
                }
                NavigationLink("Privacy & Recommendations") {
                    Form {
                        Toggle("Private Listening", isOn: Binding(
                            get: { settings.privateListening },
                            set: { val in
                                settings.privateListening = val
                                Task { await container.eventDispatcher.setPrivateListening(val) }
                            }
                        ))
                        Toggle("Prioritize Followed Artists", isOn: Binding(get: { settings.prioritizeFollowedArtists }, set: { settings.prioritizeFollowedArtists = $0 }))
                    }
                    .scrollContentBackground(.hidden).background(SieloColors.obsidianBlack)
                    .navigationTitle("Privacy & Recommendations")
                }
            }

            Section("Info") {
                NavigationLink("About Sielo") {
                    VStack(spacing: 12) {
                        Text("Sielo Music").font(SieloFont.macondo(size: 36)).foregroundColor(SieloColors.cream)
                        Text("iOS Edition • v12.0.0").font(SieloTypography.bodyMedium).foregroundColor(SieloColors.sand)
                        Link("Official Website (sielo.site)", destination: URL(string: "https://sielo.site")!)
                            .foregroundColor(SieloColors.sageGreen)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(SieloColors.obsidianBlack)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(SieloColors.obsidianBlack.ignoresSafeArea())
        .navigationTitle("Settings")
        .onDisappear { router.isBottomBarHiddenForDetail = false }
    }
}

private struct YouTubeHistoryImportView: View {
    @EnvironmentObject private var container: SieloContainer
    @State private var showFileImporter = false
    @State private var isImporting = false
    @State private var resultMessage = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Train Model from YouTube History")
                .font(SieloTypography.headlineSmall)
                .foregroundColor(SieloColors.cream)

            Text("Export your YouTube & YouTube Music watch-history.json from takeout.google.com (JSON format). Sielo filters out all non-music videos, learns your song listening order and play frequency, and trains both your personal & cloud recommendation models.")
                .font(SieloTypography.bodyMedium)
                .foregroundColor(SieloColors.textSecondary)

            Button {
                showFileImporter = true
            } label: {
                HStack {
                    Image(systemName: "doc.badge.plus")
                    Text(isImporting ? "Learning Listening Patterns..." : "Import watch-history.json")
                        .font(SieloTypography.titleSmall)
                }
                .foregroundColor(SieloColors.obsidianBlack)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(SieloColors.sand)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .disabled(isImporting)

            if !resultMessage.isEmpty {
                Text(resultMessage)
                    .font(SieloTypography.bodyMedium)
                    .foregroundColor(SieloColors.sageGreen)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(SieloColors.oxfordBlue)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            Spacer()
        }
        .padding(20)
        .background(SieloColors.obsidianBlack.ignoresSafeArea())
        .navigationTitle("YouTube History Training")
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.json]) { res in
            guard case .success(let url) = res else { return }
            isImporting = true
            resultMessage = ""
            Task {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                do {
                    let data = try Data(contentsOf: url)
                    let userMgr = container.userManager
                    let summary = try await YouTubeHistoryLearner.shared.importTakeoutJSON(
                        data: data,
                        userId: userMgr.currentUser?.id,
                        database: container.database,
                        dispatcher: container.eventDispatcher,
                        onArtistWeight: { artist, weight in
                            Task { @MainActor in
                                userMgr.boostArtistTasteWeight(artist, by: weight)
                            }
                        }
                    )
                    if let user = userMgr.currentUser {
                        await container.cloudSyncManager.backupAll(profile: user)
                    }
                    resultMessage = "Imported \(summary.musicTracksImported) music tracks (skipped \(summary.nonMusicSkipped) non-music videos) and learned \(summary.transitionsLearned) song-to-song transitions!"
                } catch {
                    resultMessage = "Import failed: \(error.localizedDescription)"
                }
                isImporting = false
            }
        }
    }
}

private struct AccountSettingsSubscreen: View {
    @ObservedObject var userManager: UserManager
    @State private var usernameInput = ""
    @State private var statusMessage = ""

    var body: some View {
        Form {
            Section("Username") {
                TextField("@username", text: $usernameInput)
                if !statusMessage.isEmpty {
                    Text(statusMessage).font(.caption).foregroundColor(SieloColors.sand)
                }
                Button("Check & Claim Username") {
                    Task {
                        let (_, msg) = await userManager.checkUsernameAvailability(usernameInput)
                        statusMessage = msg
                        _ = await userManager.claimUsername(usernameInput)
                    }
                }
            }
            Section {
                Button("Delete Account Permanently", role: .destructive) {
                    Task { await userManager.deleteAccount() }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(SieloColors.obsidianBlack)
        .navigationTitle("Account")
        .onAppear { usernameInput = userManager.currentUser?.username ?? "" }
    }
}

private struct AudioPlaybackSettingsView: View {
    @ObservedObject var settings: SettingsRepository

    var body: some View {
        Form {
            Picker("Stream Quality", selection: $settings.streamQuality) {
                Text("Master (320kbps Opus / FLAC)").tag("Master (320kbps Opus / FLAC)")
                Text("High (160kbps)").tag("High (160kbps)")
                Text("Data Saver (96kbps)").tag("Data Saver (96kbps)")
            }
            Toggle("Equalizer", isOn: $settings.equalizerEnabled)
            Picker("EQ Preset", selection: $settings.equalizerPreset) {
                ForEach(AudioEffectsManager.shared.availablePresets, id: \.self) { preset in
                    Text(preset).tag(preset)
                }
            }
            Toggle("Bass Boost", isOn: $settings.bassBoostEnabled)
            Slider(value: Binding(get: { Double(settings.bassStrength) }, set: { settings.bassStrength = Int($0) }), in: 0...1000)
        }
        .scrollContentBackground(.hidden)
        .background(SieloColors.obsidianBlack)
        .navigationTitle("Audio & EQ")
    }
}

private struct PlayerBehaviorSettingsView: View {
    @ObservedObject var settings: SettingsRepository

    var body: some View {
        Form {
            Toggle("Autoplay Recommendations", isOn: $settings.autoplayEnabled)
            Toggle("Remember Playback Position", isOn: $settings.rememberPosition)
            Toggle("Gapless Playback", isOn: $settings.gaplessPlayback)
            Stepper("Crossfade: \(settings.crossfadeSeconds)s", value: $settings.crossfadeSeconds, in: 0...12)
        }
        .scrollContentBackground(.hidden)
        .background(SieloColors.obsidianBlack)
        .navigationTitle("Player Behavior")
    }
}

// MARK: - UserPlaylistsScreen & PlaylistDetailScreen

public struct UserPlaylistsScreen: View {
    @EnvironmentObject private var container: SieloContainer
    @ObservedObject var router: SieloRouter

    @State private var showCreate = false
    @State private var newTitle = ""
    @State private var showImport = false
    @State private var importInput = ""
    @State private var importStatus = ""

    public init(router: SieloRouter) { self.router = router }

    public var body: some View {
        List {
            ForEach(container.playlistsRepository.playlists) { playlist in
                Button {
                    router.push(.playlistDetail(id: playlist.id, title: playlist.title), in: .profile)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(playlist.title).font(SieloTypography.titleMedium).foregroundColor(SieloColors.cream)
                        Text("\(playlist.tracks.count) tracks • \(playlist.description)")
                            .font(SieloTypography.bodySmall).foregroundColor(SieloColors.textSecondary).lineLimit(1)
                    }
                }
                .listRowBackground(SieloColors.oxfordBlue)
            }
        }
        .scrollContentBackground(.hidden)
        .background(SieloColors.obsidianBlack.ignoresSafeArea())
        .navigationTitle("Your Playlists")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showImport = true } label: { Image(systemName: "square.and.arrow.down") }
                Button { showCreate = true } label: { Image(systemName: "plus") }
            }
        }
        .alert("New Playlist", isPresented: $showCreate) {
            TextField("Playlist title", text: $newTitle)
            Button("Create") {
                if !newTitle.isEmpty {
                    _ = container.playlistsRepository.createPlaylist(title: newTitle)
                    newTitle = ""
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showImport) {
            NavigationStack {
                VStack(spacing: 16) {
                    Text("Paste Spotify / YouTube Playlist Link or Track List")
                        .font(SieloTypography.titleSmall)
                        .foregroundColor(SieloColors.cream)
                    TextEditor(text: $importInput)
                        .frame(height: 150)
                        .scrollContentBackground(.hidden)
                        .background(SieloColors.oxfordBlue)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    if !importStatus.isEmpty {
                        Text(importStatus).font(SieloTypography.bodySmall).foregroundColor(SieloColors.sand)
                    }
                    Button("Import Playlist") {
                        Task {
                            importStatus = "Importing..."
                            do {
                                let res = try await PlaylistImportRepository.shared.importFromInput(importInput)
                                _ = container.playlistsRepository.createPlaylist(
                                    title: res.playlistTitle,
                                    tracks: res.importedTracks,
                                    syncUrl: importInput.hasPrefix("http") ? importInput : nil,
                                    syncSource: importInput.lowercased().contains("youtu") ? "YouTube" : (importInput.lowercased().contains("spotify") ? "Spotify" : nil)
                                )
                                importStatus = "Imported \(res.importedTracks.count)/\(res.totalCandidates) tracks!"
                            } catch {
                                importStatus = error.localizedDescription
                            }
                        }
                    }
                    .padding()
                    .background(SieloColors.sand)
                    .foregroundColor(SieloColors.obsidianBlack)
                    .clipShape(Capsule())
                    Spacer()
                }
                .padding()
                .background(SieloColors.obsidianBlack)
                .navigationTitle("Universal Importer")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { showImport = false }
                    }
                }
            }
        }
        .onDisappear { router.isBottomBarHiddenForDetail = false }
    }
}

public struct PlaylistDetailScreen: View {
    @EnvironmentObject private var container: SieloContainer
    let playlistId: String
    let title: String

    @State private var selectedActionTrack: SieloTrack?

    public init(playlistId: String, title: String) {
        self.playlistId = playlistId
        self.title = title
    }

    public var body: some View {
        let playlist = container.playlistsRepository.playlists.first(where: { $0.id == playlistId })
        let tracks = playlist?.tracks ?? []
        let syncStatus = container.playlistSyncManager.syncStatuses[playlistId] ?? .idle

        List {
            if let syncUrl = playlist?.syncUrl, !syncUrl.isEmpty {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Synced with \(playlist?.syncSource ?? "Remote")")
                                .font(SieloTypography.labelMedium)
                                .foregroundColor(SieloColors.sand)
                            if case .added(let count) = syncStatus {
                                Text("Added \(count) new tracks")
                                    .font(SieloTypography.labelSmall)
                                    .foregroundColor(SieloColors.sageGreen)
                            } else if case .upToDate = syncStatus {
                                Text("Already up to date")
                                    .font(SieloTypography.labelSmall)
                                    .foregroundColor(SieloColors.textSecondary)
                            } else if case .failed(let msg) = syncStatus {
                                Text(msg)
                                    .font(SieloTypography.labelSmall)
                                    .foregroundColor(.red)
                            }
                        }
                        Spacer()
                        Button {
                            Task { await container.playlistSyncManager.syncPlaylistNow(playlistId) }
                        } label: {
                            if syncStatus == .syncing {
                                ProgressView().tint(SieloColors.sand)
                            } else {
                                Label("Sync Now", systemImage: "arrow.triangle.2.circlepath")
                                    .font(SieloTypography.labelMedium)
                                    .foregroundColor(SieloColors.sand)
                            }
                        }
                        .disabled(syncStatus == .syncing)
                    }
                    .listRowBackground(SieloColors.oxfordBlue)
                }
            }

            if !tracks.isEmpty {
                Section {
                    Button {
                        container.playerManager.playAlbum(tracks: tracks)
                    } label: {
                        Label("PLAY ALL (\(tracks.count))", systemImage: "play.fill")
                            .font(SieloTypography.titleSmall)
                            .foregroundColor(SieloColors.obsidianBlack)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(SieloColors.sand)
                            .clipShape(Capsule())
                    }
                    .listRowBackground(Color.clear)
                }
            }

            ForEach(tracks) { track in
                Button {
                    container.playerManager.playAlbum(tracks: tracks, startIndex: tracks.firstIndex(where: { $0.id == track.id }) ?? 0)
                } label: {
                    HStack(spacing: 12) {
                        TrackArtworkView(title: track.title, artist: track.artist, urlString: track.thumbnailUrl, size: 46, cornerRadius: 8)
                        VStack(alignment: .leading) {
                            Text(track.title).font(SieloTypography.titleSmall).foregroundColor(SieloColors.cream).lineLimit(1)
                            Text(track.artist).font(SieloTypography.bodySmall).foregroundColor(SieloColors.textSecondary).lineLimit(1)
                        }
                        Spacer()
                        Button { selectedActionTrack = track } label: {
                            Image(systemName: "ellipsis").foregroundColor(SieloColors.textSecondary).padding(6)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listRowBackground(SieloColors.oxfordBlue)
            }
            .onMove { from, to in
                container.playlistsRepository.reorderTracks(inPlaylistId: playlistId, fromOffsets: from, toOffset: to)
            }
        }
        .scrollContentBackground(.hidden)
        .background(SieloColors.obsidianBlack.ignoresSafeArea())
        .navigationTitle(title)
        .sheet(item: $selectedActionTrack) { track in
            SongActionsSheet(track: track) { _ in }
        }
    }
}
