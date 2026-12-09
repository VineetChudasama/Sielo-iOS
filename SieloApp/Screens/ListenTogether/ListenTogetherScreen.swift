import SwiftUI
import AVFoundation
import SieloCoreModels
import SieloCoreNetwork

/// Mirrors Android ListenTogetherScreen.kt:
/// Lobby (Create Room, Join via Code/Link, Scan QR, Feature Cards) &
/// Active Room (Top Bar w/ Copy & QR, RoomPlayerCard, Participants, LiveChat w/ Swipe-to-Reply, Collaborative Queue).
public struct ListenTogetherScreen: View {
    @EnvironmentObject private var container: SieloContainer
    @EnvironmentObject private var manager: ListenTogetherManager
    @ObservedObject var router: SieloRouter

    @State private var roomCodeInput: String = ""
    @State private var chatInput: String = ""
    @State private var replyTarget: RoomChatMessage?
    @State private var selectedRoomTab: Int = 0 // 0 = Chat, 1 = Queue
    @State private var showQRModal: Bool = false
    @State private var showQRScanner: Bool = false
    @State private var showQuickJoinSheet: Bool = false
    @State private var showAddTrackSheet: Bool = false
    @State private var showAddPlaylistSheet: Bool = false
    @State private var roomSearchQuery: String = ""
    @State private var roomSearchResults: [SieloTrack] = []
    @State private var addedTrackIds: Set<String> = []
    @State private var showHostTransferDialog: Bool = false
    @State private var showLeaveConfirmation: Bool = false
    @State private var copiedFeedback: Bool = false

    public init(router: SieloRouter) {
        self.router = router
    }

    public var body: some View {
        Group {
            if let active = manager.roomState {
                activeRoomView(active)
                    .onAppear { router.isInsideRoomScreen = true }
                    .onDisappear { router.isInsideRoomScreen = false }
            } else {
                lobbyView
                    .onAppear { router.isInsideRoomScreen = false }
            }
        }
        .background(SieloColors.obsidianBlack.ignoresSafeArea())
    }

    // MARK: - Lobby View

    private var lobbyView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                // Header matching Android: "Listen Together" + subtitle + Shield circle
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Echo")
                            .font(SieloFont.sora(size: 28, weight: .bold))
                            .foregroundColor(SieloColors.cream)
                        Text("Synchronized audio streaming with friends")
                            .font(SieloTypography.bodyMedium)
                            .foregroundColor(SieloColors.textSecondary)
                    }
                    Spacer()
                    ZStack {
                        Circle()
                            .fill(SieloColors.oxfordBlue)
                            .frame(width: 42, height: 42)
                            .overlay(Circle().stroke(SieloColors.borderGlass, lineWidth: 1))
                        Image(systemName: "shield.fill")
                            .font(.system(size: 17))
                            .foregroundColor(SieloColors.sand)
                    }
                }

                // Pending Rejoin Session
                if let saved = manager.pendingRejoinSession {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.uturn.left.circle.fill")
                            .font(.title2)
                            .foregroundColor(SieloColors.sand)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Rejoin Room \(saved.roomId)?")
                                .font(SieloTypography.titleSmall)
                                .foregroundColor(SieloColors.cream)
                            Text("Your previous session is still active")
                                .font(SieloTypography.bodySmall)
                                .foregroundColor(SieloColors.textSecondary)
                        }
                        Spacer()
                        Button("Rejoin") { manager.rejoinPreviousRoom() }
                            .font(SieloTypography.labelMedium)
                            .foregroundColor(SieloColors.obsidianBlack)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(SieloColors.sand)
                            .clipShape(Capsule())
                        Button { manager.dismissRejoinPrompt() } label: {
                            Image(systemName: "xmark").foregroundColor(SieloColors.textSecondary)
                        }
                    }
                    .padding(14)
                    .background(SieloColors.oxfordBlue)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(SieloColors.sand.opacity(0.4), lineWidth: 1))
                }

                // Start a Live Session Hero Card matching Android
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(SieloColors.surfaceElevated)
                                .frame(width: 54, height: 54)
                                .overlay(Circle().stroke(SieloColors.borderGlass, lineWidth: 1))
                            if let echoImg = UIImage(named: "ic_echo_active") {
                                Image(uiImage: echoImg)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 30, height: 30)
                            } else {
                                Image(systemName: "headphones")
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundColor(SieloColors.cream)
                            }
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Start a Live Session")
                                .font(SieloFont.sora(size: 18, weight: .bold))
                                .foregroundColor(SieloColors.cream)
                            Text("Private Listening Room")
                                .font(SieloTypography.bodySmall)
                                .foregroundColor(SieloColors.textSecondary)
                        }
                    }

                    Text("Create a private room. Share via dynamic QR code or link to listen simultaneously with live chat and collaborative queue.")
                        .font(SieloTypography.bodySmall)
                        .foregroundColor(SieloColors.textSecondary)
                        .lineSpacing(3)

                    Button {
                        let name = container.userManager.currentUser?.name ?? "Host"
                        manager.createRoom(userName: name)
                    } label: {
                        Text("Create Private Room")
                            .font(SieloFont.urbanist(size: 15, weight: .bold))
                            .foregroundColor(SieloColors.obsidianBlack)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(SieloColors.sand)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                }
                .padding(20)
                .background(SieloColors.oxfordBlue)
                .clipShape(RoundedRectangle(cornerRadius: 22))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(SieloColors.borderGlass, lineWidth: 1))

                // Join a Session 2-column cards matching Android
                VStack(alignment: .leading, spacing: 12) {
                    Text("Join a Session")
                        .font(SieloFont.sora(size: 18, weight: .bold))
                        .foregroundColor(SieloColors.cream)

                    HStack(spacing: 12) {
                        Button {
                            showQRScanner = true
                        } label: {
                            VStack(alignment: .leading, spacing: 12) {
                                Image(systemName: "qrcode.viewfinder")
                                    .font(.system(size: 22))
                                    .foregroundColor(SieloColors.textSecondary)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Scan QR Code")
                                        .font(SieloTypography.titleSmall)
                                        .foregroundColor(SieloColors.cream)
                                    Text("Camera & Gallery")
                                        .font(SieloTypography.bodySmall)
                                        .foregroundColor(SieloColors.textSecondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .background(SieloColors.oxfordBlue)
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                            .overlay(RoundedRectangle(cornerRadius: 18).stroke(SieloColors.borderGlass, lineWidth: 1))
                        }
                        .buttonStyle(.plain)

                        Button {
                            showQuickJoinSheet = true
                        } label: {
                            VStack(alignment: .leading, spacing: 12) {
                                Image(systemName: "rectangle.portrait.and.arrow.right")
                                    .font(.system(size: 22))
                                    .foregroundColor(SieloColors.textSecondary)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Quick Join")
                                        .font(SieloTypography.titleSmall)
                                        .foregroundColor(SieloColors.cream)
                                    Text("Join with Room ID")
                                        .font(SieloTypography.bodySmall)
                                        .foregroundColor(SieloColors.textSecondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .background(SieloColors.oxfordBlue)
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                            .overlay(RoundedRectangle(cornerRadius: 18).stroke(SieloColors.borderGlass, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }

                // ROOM FEATURES bullet card matching Android
                VStack(alignment: .leading, spacing: 14) {
                    Text("ROOM FEATURES")
                        .font(SieloFont.urbanist(size: 11, weight: .bold))
                        .foregroundColor(SieloColors.textSecondary)
                        .tracking(1.2)

                    roomFeatureBullet("Private Room (Zero Server Data Retention)")
                    roomFeatureBullet("Sub-150ms Synchronized Audio Drift Correction")
                    roomFeatureBullet("AES-256-GCM Encrypted Live Chat & Co-Queue")
                    roomFeatureBullet("Cross-Platform Sync (iOS ↔ Android)")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(SieloColors.oxfordBlue)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(SieloColors.borderGlass, lineWidth: 1))
            }
            .padding(18)
            .padding(.bottom, 160)
        }
        .sheet(isPresented: $showQRScanner) {
            QRScannerSheet { scanned in
                showQRScanner = false
                let name = container.userManager.currentUser?.name ?? "Listener"
                _ = manager.joinRoom(rawInput: scanned, userName: name)
            }
        }
        .alert("Quick Join Room", isPresented: $showQuickJoinSheet) {
            TextField("Room Code (e.g. A1B2C3) or Link", text: $roomCodeInput)
                .textInputAutocapitalization(.characters)
            Button("Join") {
                let name = container.userManager.currentUser?.name ?? "Listener"
                _ = manager.joinRoom(rawInput: roomCodeInput, userName: name)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter the 6-character Room ID or paste the invite link.")
        }
    }

    private func roomFeatureBullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(SieloColors.sand)
                .frame(width: 6, height: 6)
                .padding(.top, 6)
            Text(text)
                .font(SieloTypography.bodyMedium)
                .foregroundColor(SieloColors.cream.opacity(0.92))
        }
    }

    // MARK: - Active Room View

    private func activeRoomView(_ room: ActiveRoomState) -> some View {
        VStack(spacing: 12) {
            // Top Bar
            HStack(spacing: 10) {
                Button {
                    if room.isHost && room.participants.count > 1 {
                        showHostTransferDialog = true
                    } else {
                        showLeaveConfirmation = true
                    }
                } label: {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .foregroundColor(SieloColors.cream)
                        .padding(9)
                        .background(SieloColors.oxfordBlue)
                        .clipShape(Circle())
                }
                .confirmationDialog("Leave Echo Room?", isPresented: $showHostTransferDialog) {
                    ForEach(room.participants.filter { $0.id != room.localUserId }) { other in
                        Button("Make \(other.name) Host & Leave") {
                            manager.transferHostAndLeave(to: other.id)
                        }
                    }
                    Button("Leave Without Transfer", role: .destructive) {
                        manager.leaveRoom(intentional: true)
                    }
                    Button("Stay in Room", role: .cancel) {}
                }
                .alert("Leave Echo Room?", isPresented: $showLeaveConfirmation) {
                    Button("Leave Room", role: .destructive) {
                        manager.leaveRoom(intentional: true)
                    }
                    Button("Stay", role: .cancel) {}
                } message: {
                    Text("Are you sure you want to leave this listening session? Your previous song and queue will be restored.")
                }

                Button {
                    UIPasteboard.general.string = room.roomId
                    copiedFeedback = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedFeedback = false }
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(room.connectionState == .connected ? SieloColors.sageGreen : SieloColors.sand)
                            .frame(width: 8, height: 8)
                        Text("Room \(room.roomId)")
                            .font(SieloTypography.titleSmall)
                            .foregroundColor(SieloColors.cream)
                        Image(systemName: copiedFeedback ? "checkmark" : "doc.on.doc")
                            .font(.caption)
                            .foregroundColor(SieloColors.sand)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(SieloColors.oxfordBlue)
                    .clipShape(Capsule())
                }

                Spacer()

                Text("\(room.participants.count) in room")
                    .font(SieloTypography.labelSmall)
                    .foregroundColor(SieloColors.textSecondary)

                Button { showQRModal = true } label: {
                    Image(systemName: "qrcode")
                        .foregroundColor(SieloColors.sand)
                        .padding(9)
                        .background(SieloColors.oxfordBlue)
                        .clipShape(Circle())
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            // Room Player Card
            HStack(spacing: 12) {
                if let track = room.currentTrack {
                    TrackArtworkView(title: track.title, artist: track.artist, urlString: track.thumbnailUrl, size: 54, cornerRadius: 10)
                } else {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(SieloColors.surfaceElevated)
                        .frame(width: 54, height: 54)
                        .overlay(Image(systemName: "music.note").foregroundColor(SieloColors.sand))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(room.currentTrack?.title ?? "Waiting for tracks")
                        .font(SieloTypography.titleSmall)
                        .foregroundColor(SieloColors.cream)
                        .lineLimit(1)
                    Text(room.currentTrack?.artist ?? "Add songs to play together")
                        .font(SieloTypography.bodySmall)
                        .foregroundColor(SieloColors.textSecondary)
                        .lineLimit(1)
                }

                Spacer()

                Button { manager.togglePlayPause() } label: {
                    Image(systemName: room.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 36))
                        .foregroundColor(SieloColors.sand)
                }

                Button { manager.skipNext() } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.title3)
                        .foregroundColor(SieloColors.cream)
                }
            }
            .padding(14)
            .background(SieloColors.oxfordBlue)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(SieloColors.borderGlass, lineWidth: 1))
            .padding(.horizontal, 16)

            // Participants Strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(room.participants) { p in
                        HStack(spacing: 5) {
                            if p.isHost {
                                Image(systemName: "crown.fill")
                                    .font(.caption2)
                                    .foregroundColor(SieloColors.sand)
                            }
                            Text(p.name)
                                .font(SieloTypography.labelSmall)
                                .foregroundColor(SieloColors.cream)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(SieloColors.oxfordBlue)
                        .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 16)
            }

            // Segmented Tabs: Live Chat | Collaborative Queue
            Picker("Room View", selection: $selectedRoomTab) {
                Text("Live Chat").tag(0)
                Text("Queue (\(room.queue.count))").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)

            if selectedRoomTab == 0 {
                liveChatView(room)
            } else {
                collaborativeQueueView(room)
            }
        }
        .sheet(isPresented: $showQRModal) {
            VStack(spacing: 18) {
                Text("Invite to Room \(room.roomId)")
                    .font(SieloTypography.headlineMedium)
                    .foregroundColor(SieloColors.cream)
                if let qr = ListenTogetherManager.generateQRCode(for: room.inviteURL) {
                    Image(uiImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 220, height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                }
                ShareLink(item: room.inviteURL) {
                    Label("Share Encrypted Invite", systemImage: "square.and.arrow.up")
                        .font(SieloTypography.titleSmall)
                        .foregroundColor(SieloColors.obsidianBlack)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(SieloColors.sand)
                        .clipShape(Capsule())
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(SieloColors.obsidianBlack)
        }
        .sheet(isPresented: $showAddTrackSheet) {
            NavigationStack {
                VStack {
                    TextField("Search song to add...", text: $roomSearchQuery)
                        .foregroundColor(SieloColors.cream)
                        .padding(12)
                        .background(SieloColors.oxfordBlue)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .padding()
                        .onSubmit {
                            Task {
                                roomSearchResults = await InnerTubeClient.shared.search(query: roomSearchQuery).tracks
                            }
                        }
                    List(roomSearchResults) { track in
                        let isAdded = addedTrackIds.contains(track.id)
                        Button {
                            manager.addToQueue(track)
                            addedTrackIds.insert(track.id)
                        } label: {
                            HStack(spacing: 12) {
                                TrackArtworkView(title: track.title, artist: track.artist, urlString: track.thumbnailUrl, size: 46, cornerRadius: 8)
                                VStack(alignment: .leading) {
                                    Text(track.title).foregroundColor(SieloColors.cream).lineLimit(1)
                                    Text(track.artist).font(.caption).foregroundColor(SieloColors.textSecondary).lineLimit(1)
                                }
                                Spacer()
                                if isAdded {
                                    Text("Added ✓")
                                        .font(SieloTypography.labelSmall)
                                        .foregroundColor(SieloColors.sageGreen)
                                } else {
                                    Image(systemName: "plus.circle.fill").foregroundColor(SieloColors.sand)
                                }
                            }
                        }
                        .listRowBackground(SieloColors.oxfordBlue)
                    }
                    .scrollContentBackground(.hidden)
                }
                .background(SieloColors.obsidianBlack)
                .navigationTitle("Add Track to Room")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { Button("Done") { showAddTrackSheet = false } }
                }
            }
        }
        .sheet(isPresented: $showAddPlaylistSheet) {
            NavigationStack {
                List(container.playlistsRepository.playlists) { pl in
                    Button {
                        manager.addPlaylistToRoom(pl.tracks)
                        showAddPlaylistSheet = false
                    } label: {
                        VStack(alignment: .leading) {
                            Text(pl.title).foregroundColor(SieloColors.cream)
                            Text("\(pl.tracks.count) tracks").font(.caption).foregroundColor(SieloColors.textSecondary)
                        }
                    }
                    .listRowBackground(SieloColors.oxfordBlue)
                }
                .scrollContentBackground(.hidden)
                .background(SieloColors.obsidianBlack)
                .navigationTitle("Add Playlist to Room")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { Button("Done") { showAddPlaylistSheet = false } }
                }
            }
        }
    }

    private func liveChatView(_ room: ActiveRoomState) -> some View {
        VStack(spacing: 8) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(room.messages) { msg in
                        if msg.isSystemEvent {
                            Text(msg.text)
                                .font(SieloTypography.labelSmall)
                                .foregroundColor(SieloColors.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 4)
                        } else {
                            let isMine = msg.senderId == room.localUserId
                            HStack {
                                if isMine { Spacer(minLength: 40) }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(msg.isHost ? "\(msg.senderName) • Host" : msg.senderName)
                                        .font(SieloTypography.labelSmall)
                                        .foregroundColor(SieloColors.sand)
                                    if let rText = msg.replyToText, let rSender = msg.replyToSender {
                                        Text("Replying to \(rSender): \(rText)")
                                            .font(.caption2)
                                            .foregroundColor(SieloColors.textSecondary)
                                            .lineLimit(1)
                                            .padding(6)
                                            .background(SieloColors.obsidianBlack.opacity(0.4))
                                            .clipShape(RoundedRectangle(cornerRadius: 6))
                                    }
                                    Text(msg.text)
                                        .font(SieloTypography.bodyMedium)
                                        .foregroundColor(SieloColors.cream)
                                }
                                .padding(10)
                                .background(isMine ? SieloColors.slateBlue.opacity(0.45) : SieloColors.oxfordBlue)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                .contextMenu {
                                    Button { replyTarget = msg } label: { Label("Reply", systemImage: "arrowshape.turn.up.left") }
                                }
                                .gesture(
                                    DragGesture(minimumDistance: 24)
                                        .onEnded { value in
                                            if value.translation.width > 40 {
                                                replyTarget = msg
                                            }
                                        }
                                )
                                if !isMine { Spacer(minLength: 40) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }

            if !room.typingUsers.isEmpty {
                let names = room.typingUsers.values.joined(separator: ", ")
                Text("\(names) typing...")
                    .font(SieloTypography.labelSmall)
                    .foregroundColor(SieloColors.sageGreen)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
            }

            if let reply = replyTarget {
                HStack {
                    Text("Replying to \(reply.senderName): \(reply.text)")
                        .font(SieloTypography.labelSmall)
                        .foregroundColor(SieloColors.sand)
                        .lineLimit(1)
                    Spacer()
                    Button { replyTarget = nil } label: {
                        Image(systemName: "xmark.circle.fill").foregroundColor(SieloColors.textSecondary)
                    }
                }
                .padding(.horizontal, 16)
            }

            HStack(spacing: 8) {
                TextField("Encrypted message...", text: $chatInput)
                    .foregroundColor(SieloColors.cream)
                    .padding(11)
                    .background(SieloColors.oxfordBlue)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .onChange(of: chatInput) { val in
                        manager.sendTyping(!val.isEmpty)
                    }
                Button {
                    manager.sendChatMessage(chatInput, replyTo: replyTarget)
                    chatInput = ""
                    replyTarget = nil
                } label: {
                    Image(systemName: "paperplane.fill")
                        .foregroundColor(SieloColors.obsidianBlack)
                        .padding(11)
                        .background(SieloColors.sand)
                        .clipShape(Circle())
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
    }

    private func collaborativeQueueView(_ room: ActiveRoomState) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Button { showAddTrackSheet = true } label: {
                    Label("Add Track", systemImage: "plus.circle.fill")
                        .font(SieloTypography.labelMedium)
                        .foregroundColor(SieloColors.obsidianBlack)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(SieloColors.sand)
                        .clipShape(Capsule())
                }
                Button { showAddPlaylistSheet = true } label: {
                    Label("Add Playlist", systemImage: "music.note.list")
                        .font(SieloTypography.labelMedium)
                        .foregroundColor(SieloColors.cream)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(SieloColors.oxfordBlue)
                        .clipShape(Capsule())
                }
                if room.queue.count > 1 {
                    Button { manager.shuffleRoomQueue() } label: {
                        Image(systemName: "shuffle")
                            .font(SieloTypography.labelMedium)
                            .foregroundColor(SieloColors.sand)
                            .padding(9)
                            .background(SieloColors.oxfordBlue)
                            .clipShape(Circle())
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 16)

            List {
                ForEach(room.queue) { item in
                    Button {
                        if room.isHost {
                            manager.playRoomTrack(item.track)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            TrackArtworkView(title: item.track.title, artist: item.track.artist, urlString: item.track.thumbnailUrl, size: 46, cornerRadius: 8)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.track.title).font(SieloTypography.titleSmall).foregroundColor(SieloColors.cream).lineLimit(1)
                                Text("\(item.track.artist) • Added by \(item.addedBy)")
                                    .font(SieloTypography.bodySmall).foregroundColor(SieloColors.textSecondary).lineLimit(1)
                            }
                            Spacer()
                        }
                    }
                    .listRowBackground(SieloColors.oxfordBlue)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            manager.removeFromQueue(itemId: item.id)
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
    }
}

// MARK: - Camera QR Scanner Sheet

private struct QRScannerSheet: UIViewControllerRepresentable {
    let onScanned: (String) -> Void

    func makeUIViewController(context: Context) -> QRScannerViewController {
        let vc = QRScannerViewController()
        vc.onScanned = onScanned
        return vc
    }

    func updateUIViewController(_ uiViewController: QRScannerViewController, context: Context) {}
}

private final class QRScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onScanned: ((String) -> Void)?
    private let session = AVCaptureSession()
    private var hasScanned = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
        }

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.frame = view.bounds
        preview.videoGravity = .resizeAspectFill
        view.layer.addSublayer(preview)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.session.startRunning()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if session.isRunning { session.stopRunning() }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard !hasScanned,
              let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let val = obj.stringValue else { return }
        hasScanned = true
        session.stopRunning()
        onScanned?(val)
    }
}
