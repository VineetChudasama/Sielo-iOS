import Foundation
import Combine
import CocoaMQTT
import CoreImage.CIFilterBuiltins
import UIKit
import SieloCoreModels
import SieloCoreAudio

/// Mirrors app/room/manager/ListenTogetherManager.kt:
/// MQTT E2EE rooms (sielo/v3/rooms/{ROOM_ID}), sub-150ms drift compensation, host failover, and QR invite generation.
@MainActor
public final class ListenTogetherManager: ObservableObject {
    @Published public private(set) var roomState: ActiveRoomState?
    @Published public private(set) var pendingRejoinSession: SavedRoomSession?
    @Published public var roomNotification: String?

    private let playerManager: PlayerManager
    private let prefs = UserDefaults(suiteName: "sielo_room_session_prefs") ?? .standard
    private let brokers = ["broker.emqx.io", "broker.hivemq.com"]

    private var mqtt: CocoaMQTT?
    private var currentTopic: String?
    private var brokerIndex: Int = 0
    private var hostHeartbeatTask: Task<Void, Never>?
    private var driftCheckTask: Task<Void, Never>?
    private var hostSequenceNumber: Int64 = 0
    private var lastAppliedSequence: Int64 = 0
    private var lastHostPacketAt: Date = Date()
    private var lastAuthPositionMs: Int64 = 0
    private var lastAuthTimestampMs: Int64 = 0
    private var lastAuthIsPlaying: Bool = false
    private var lastHardSyncAt: Date = .distantPast

    // Pre-room playback snapshot so leaving the room restores the user's song & queue
    private var preRoomTrack: SieloTrack?
    private var preRoomQueue: [SieloTrack] = []
    private var preRoomPositionMs: Int64 = 0
    private var preRoomWasPlaying: Bool = false
    private var hasPreRoomSnapshot: Bool = false

    public init(playerManager: PlayerManager) {
        self.playerManager = playerManager
        checkPendingRejoinSession()
    }

    private func capturePreRoomSnapshotIfNeeded() {
        guard !hasPreRoomSnapshot else { return }
        let ps = playerManager.playbackState
        preRoomTrack = ps.currentTrack
        preRoomQueue = ps.queue
        preRoomPositionMs = ps.currentPositionMs
        preRoomWasPlaying = ps.isPlaying
        hasPreRoomSnapshot = true
    }

    private func restorePreRoomSnapshot() {
        guard hasPreRoomSnapshot else {
            playerManager.pause()
            return
        }
        let savedTrack = preRoomTrack
        let savedQueue = preRoomQueue
        let savedPos = preRoomPositionMs
        let wasPlaying = preRoomWasPlaying

        preRoomTrack = nil
        preRoomQueue = []
        preRoomPositionMs = 0
        preRoomWasPlaying = false
        hasPreRoomSnapshot = false

        playerManager.clearListenTogetherScope()
        if let track = savedTrack {
            playerManager.playTrack(
                track,
                queue: savedQueue.isEmpty ? [track] : savedQueue,
                seekToMs: savedPos,
                autoPlay: wasPlaying,
                resetScope: true
            )
        } else {
            playerManager.pause()
        }
    }

    // MARK: - Room Creation & Joining

    public func createRoom(userName: String) {
        capturePreRoomSnapshotIfNeeded()
        let roomId = generateRoomId()
        let roomKey = RoomCrypto.deriveKey(roomId: roomId)
        let localId = UUID().uuidString
        let cleanName = userName.isEmpty ? "Host" : userName

        let host = RoomParticipant(id: localId, name: cleanName, isHost: true, joinedAt: nowMs())
        roomState = ActiveRoomState(
            roomId: roomId,
            roomKey: roomKey,
            localUserId: localId,
            localUserName: cleanName,
            isHost: true,
            participants: [host],
            queue: [],
            currentTrack: playerManager.playbackState.currentTrack,
            isPlaying: playerManager.playbackState.isPlaying,
            positionMs: playerManager.playbackState.currentPositionMs,
            messages: [],
            typingUsers: [:],
            connectionState: .connecting
        )
        saveSession(roomId: roomId, roomKey: roomKey, userName: cleanName, isHost: true)
        connectMQTT(roomId: roomId, roomKey: roomKey)
    }

    public func joinRoom(rawInput: String, keyOverride: String = "", userName: String) -> Bool {
        guard let roomId = extractRoomId(from: rawInput) else { return false }
        capturePreRoomSnapshotIfNeeded()
        playerManager.pause()
        let roomKey = keyOverride.isEmpty ? RoomCrypto.deriveKey(roomId: roomId) : keyOverride
        let localId = UUID().uuidString
        let cleanName = userName.isEmpty ? "Listener" : userName

        let me = RoomParticipant(id: localId, name: cleanName, isHost: false, joinedAt: nowMs())
        roomState = ActiveRoomState(
            roomId: roomId,
            roomKey: roomKey,
            localUserId: localId,
            localUserName: cleanName,
            isHost: false,
            participants: [me],
            queue: [],
            currentTrack: nil,
            isPlaying: false,
            positionMs: 0,
            messages: [],
            typingUsers: [:],
            connectionState: .connecting
        )
        saveSession(roomId: roomId, roomKey: roomKey, userName: cleanName, isHost: false)
        connectMQTT(roomId: roomId, roomKey: roomKey)
        return true
    }

    public func leaveRoom(intentional: Bool = true) {
        if let state = roomState {
            publishEvent(RoomEvent(
                type: "leave",
                participantId: state.localUserId,
                participantName: state.localUserName
            ), qos: .qos1)
        }
        hostHeartbeatTask?.cancel()
        driftCheckTask?.cancel()
        mqtt?.disconnect()
        mqtt = nil
        roomState = nil
        restorePreRoomSnapshot()
        if intentional {
            prefs.removeObject(forKey: "saved_room_session")
            pendingRejoinSession = nil
        }
    }

    // MARK: - Room Actions (Chat, Queue, Playback)

    public func sendChatMessage(_ text: String, replyTo: RoomChatMessage? = nil) {
        guard var state = roomState, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let msg = RoomChatMessage(
            id: UUID().uuidString,
            senderId: state.localUserId,
            senderName: state.localUserName,
            text: text,
            timestamp: nowMs(),
            isHost: state.isHost,
            isSystemEvent: false,
            replyToText: replyTo?.text,
            replyToSender: replyTo?.senderName
        )
        state.messages.append(msg)
        roomState = state
        publishEvent(RoomEvent(type: "chat", message: msg), qos: .qos0)
    }

    public func sendTyping(_ isTyping: Bool) {
        guard let state = roomState else { return }
        publishEvent(RoomEvent(
            type: "typing",
            userId: state.localUserId,
            userName: state.localUserName,
            isTyping: isTyping
        ), qos: .qos0)
    }

    public func transferHostAndLeave(to targetUserId: String) {
        guard let state = roomState else { return }
        let targetName = state.participants.first(where: { $0.id == targetUserId })?.name ?? "Host"
        publishEvent(RoomEvent(
            type: "transfer_host",
            newHostId: targetUserId,
            newHostName: targetName,
            previousHostName: state.localUserName
        ), qos: .qos1)
        leaveRoom(intentional: true)
    }

    public func addToQueue(_ track: SieloTrack) {
        guard var state = roomState else { return }
        let ts = nowMs()
        let item = RoomQueueItem(id: "\(track.id)_\(ts)", track: track, addedBy: state.localUserName, addedAt: ts)
        state.queue.append(item)
        roomState = state
        playerManager.updateListenTogetherQueue(state.queue.map(\.track))
        publishEvent(RoomEvent(type: "queue_add", item: item), qos: .qos1)
        if state.isHost && state.currentTrack == nil {
            playRoomTrack(track)
        }
    }

    public func addPlaylistToRoom(_ tracks: [SieloTrack]) {
        guard var state = roomState, !tracks.isEmpty else { return }
        let ts = nowMs()
        let items = tracks.enumerated().map { idx, t in
            RoomQueueItem(id: "\(t.id)_\(ts + Int64(idx))", track: t, addedBy: state.localUserName, addedAt: ts + Int64(idx))
        }
        state.queue.append(contentsOf: items)
        roomState = state
        playerManager.updateListenTogetherQueue(state.queue.map(\.track))
        publishEvent(RoomEvent(
            type: "queue_add_batch",
            items: items,
            playlistTitle: "Playlist",
            addedBy: state.localUserName
        ), qos: .qos1)
        if state.isHost && state.currentTrack == nil, let first = tracks.first {
            playRoomTrack(first)
        }
    }

    public func playRoomTrack(_ track: SieloTrack) {
        guard var state = roomState else { return }
        state.currentTrack = track
        state.isPlaying = true
        roomState = state
        let q = state.queue.map(\.track)
        playerManager.playListenTogether(track: track, queue: q.isEmpty ? [track] : q, seekToMs: 0, autoPlay: true)
        hostSequenceNumber += 1
        publishEvent(RoomEvent(
            type: "playback",
            positionMs: 0,
            timestampEpochMs: nowMs(),
            sequenceNumber: hostSequenceNumber,
            action: "PLAY",
            track: track,
            triggeredBy: state.localUserName
        ), qos: .qos1)
    }

    public func removeFromQueue(itemId: String) {
        guard var state = roomState else { return }
        state.queue.removeAll { $0.id == itemId }
        roomState = state
        playerManager.updateListenTogetherQueue(state.queue.map(\.track))
        hostSequenceNumber += 1
        publishEvent(RoomEvent(
            type: "queue_reorder",
            sequenceNumber: hostSequenceNumber,
            triggeredBy: state.localUserName,
            fromIndex: 0,
            toIndex: 0,
            reorderedQueue: state.queue
        ), qos: .qos1)
    }

    public func shuffleRoomQueue() {
        guard var state = roomState, state.queue.count > 1 else { return }
        state.queue.shuffle()
        roomState = state
        playerManager.updateListenTogetherQueue(state.queue.map(\.track))
        hostSequenceNumber += 1
        publishEvent(RoomEvent(
            type: "queue_shuffle",
            timestampEpochMs: nowMs(),
            sequenceNumber: hostSequenceNumber,
            triggeredBy: state.localUserName,
            senderId: state.localUserId,
            shuffledQueue: state.queue
        ), qos: .qos1)
    }

    public func skipNext() {
        guard let state = roomState, !state.queue.isEmpty else { return }
        let tracks = state.queue.map(\.track)
        if let cur = state.currentTrack, let idx = tracks.firstIndex(where: { $0.id == cur.id }), idx + 1 < tracks.count {
            playRoomTrack(tracks[idx + 1])
        } else if let first = tracks.first {
            playRoomTrack(first)
        }
    }

    public func rejoinPreviousRoom() {
        guard let saved = pendingRejoinSession else { return }
        _ = joinRoom(rawInput: saved.roomId, keyOverride: saved.roomKey, userName: saved.userName)
        pendingRejoinSession = nil
    }

    public func dismissRejoinPrompt() {
        pendingRejoinSession = nil
        prefs.removeObject(forKey: "saved_room_session")
    }

    public func togglePlayPause() {
        guard var state = roomState else { return }
        let nextPlaying = !state.isPlaying
        let action = nextPlaying ? "PLAY" : "PAUSE"
        state.isPlaying = nextPlaying
        roomState = state
        nextPlaying ? playerManager.play() : playerManager.pause()

        hostSequenceNumber += 1
        publishEvent(RoomEvent(
            type: "playback",
            positionMs: playerManager.playbackState.currentPositionMs,
            timestampEpochMs: nowMs(),
            sequenceNumber: hostSequenceNumber,
            action: action,
            track: state.currentTrack,
            triggeredBy: state.localUserName
        ), qos: .qos1)
    }

    // MARK: - QR Code Generation (Matches Android QrCodeGenerator.kt w/ centered Sielo logo)

    public static func generateQRCode(for string: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "H"
        guard let outputImage = filter.outputImage else { return nil }

        // Render raw black/white CIImage into crisp UIImage with zero interpolation blur
        let qrExtent = outputImage.extent
        let scale: CGFloat = 12
        let qrWidth = qrExtent.width * scale
        let qrHeight = qrExtent.height * scale
        let quietZone: CGFloat = 24
        let totalSize = CGSize(width: qrWidth + quietZone * 2, height: qrHeight + quietZone * 2)

        // Cream (#FAF0CA) modules on Dark Navy (#0D1321) background matching Android QrCodeGenerator.kt
        let colorFilter = CIFilter.falseColor()
        colorFilter.inputImage = outputImage
        colorFilter.color0 = CIColor(red: 250/255, green: 240/255, blue: 202/255) // Cream foreground
        colorFilter.color1 = CIColor(red: 13/255, green: 19/255, blue: 33/255)    // Dark Navy background
        guard let colored = colorFilter.outputImage else { return nil }

        let context = CIContext()
        guard let cgQR = context.createCGImage(colored, from: colored.extent) else { return nil }

        let renderer = UIGraphicsImageRenderer(size: totalSize)
        return renderer.image { ctx in
            let cgCtx = ctx.cgContext
            // Fill Dark Navy quiet zone
            UIColor(red: 13/255, green: 19/255, blue: 33/255, alpha: 1).setFill()
            cgCtx.fill(CGRect(origin: .zero, size: totalSize))

            // Draw crisp unblurred QR modules
            cgCtx.interpolationQuality = .none
            let qrRect = CGRect(x: quietZone, y: quietZone, width: qrWidth, height: qrHeight)
            UIImage(cgImage: cgQR).draw(in: qrRect)

            // Draw centered circular Sielo logo badge matching Android QrCodeGenerator.kt
            if let logo = UIImage(named: "app_logo") {
                let logoSize = totalSize.width * 0.22
                let badgeSize = logoSize * 1.16
                let center = CGPoint(x: totalSize.width / 2, y: totalSize.height / 2)

                let badgeRect = CGRect(
                    x: center.x - badgeSize / 2,
                    y: center.y - badgeSize / 2,
                    width: badgeSize,
                    height: badgeSize
                )
                UIColor(red: 13/255, green: 19/255, blue: 33/255, alpha: 1).setFill()
                cgCtx.fillEllipse(in: badgeRect)

                UIColor(red: 250/255, green: 240/255, blue: 202/255, alpha: 1).setStroke()
                cgCtx.setLineWidth(max(2.5, totalSize.width * 0.008))
                cgCtx.strokeEllipse(in: badgeRect)

                let logoRect = CGRect(
                    x: center.x - logoSize / 2,
                    y: center.y - logoSize / 2,
                    width: logoSize,
                    height: logoSize
                )
                cgCtx.saveGState()
                UIBezierPath(ovalIn: logoRect).addClip()
                cgCtx.interpolationQuality = .high
                logo.draw(in: logoRect)
                cgCtx.restoreGState()
            }
        }
    }

    // MARK: - MQTT & Drift Compensation

    private func connectMQTT(roomId: String, roomKey: String) {
        let clientId = "Sielo_iOS_\(UUID().uuidString.prefix(8))"
        let topic = "sielo/v3/rooms/\(roomId)"
        self.currentTopic = topic
        let host = brokers[brokerIndex % brokers.count]

        let client = CocoaMQTT(clientID: clientId, host: host, port: 1883)
        client.keepAlive = 30
        client.cleanSession = true
        client.autoReconnect = true

        if let state = roomState {
            let lwtEvent = RoomEvent(type: "leave", participantId: state.localUserId, participantName: state.localUserName)
            if let encoded = try? JSONEncoder().encode(lwtEvent),
               let jsonStr = String(data: encoded, encoding: .utf8),
               let encrypted = RoomCrypto.encrypt(plaintext: jsonStr, base64Key: roomKey) {
                client.willMessage = CocoaMQTTMessage(topic: topic, string: encrypted, qos: .qos1)
            }
        }

        client.didConnectAck = { [weak self] mqttClient, ack in
            guard ack == .accept, let self else { return }
            mqttClient.subscribe(topic, qos: .qos1)
            Task { @MainActor in
                self.roomState?.connectionState = .connected
                if let s = self.roomState {
                    let me = RoomParticipant(id: s.localUserId, name: s.localUserName, isHost: s.isHost, joinedAt: self.nowMs())
                    self.publishEvent(RoomEvent(type: "join", participant: me), qos: .qos1)
                    if s.isHost {
                        self.broadcastSyncState()
                        self.startHostHeartbeat()
                    } else {
                        self.publishEvent(RoomEvent(type: "request_sync", requesterId: s.localUserId), qos: .qos1)
                        self.startGuestDriftMonitor()
                        // Secondary request_sync after 1.5s in case host subscribed concurrently
                        Task { @MainActor [weak self] in
                            try? await Task.sleep(nanoseconds: 1_500_000_000)
                            guard let self, let cur = self.roomState, !cur.isHost, cur.currentTrack == nil else { return }
                            self.publishEvent(RoomEvent(type: "request_sync", requesterId: cur.localUserId), qos: .qos1)
                        }
                    }
                }
            }
        }

        client.didDisconnect = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self, self.roomState != nil else { return }
                self.roomState?.connectionState = .reconnecting
                self.brokerIndex += 1
                if self.brokerIndex < self.brokers.count {
                    self.connectMQTT(roomId: roomId, roomKey: roomKey)
                }
            }
        }

        client.didReceiveMessage = { [weak self] _, message, _ in
            guard let payload = message.string, let self else { return }
            Task { @MainActor in
                self.handleIncomingPayload(payload)
            }
        }

        _ = client.connect()
        self.mqtt = client
    }

    private func publishEvent(_ event: RoomEvent, qos: CocoaMQTTQoS) {
        guard let state = roomState,
              let topic = currentTopic,
              let data = try? JSONEncoder().encode(event),
              let jsonStr = String(data: data, encoding: .utf8),
              let encrypted = RoomCrypto.encrypt(plaintext: jsonStr, base64Key: state.roomKey) else { return }
        mqtt?.publish(topic, withString: encrypted, qos: qos, retained: false)
    }

    private func broadcastSyncState() {
        guard let s = roomState, s.isHost else { return }
        hostSequenceNumber += 1
        publishEvent(RoomEvent(
            type: "sync_state",
            hostId: s.localUserId,
            currentTrack: s.currentTrack ?? playerManager.playbackState.currentTrack,
            isPlaying: playerManager.playbackState.isPlaying,
            positionMs: playerManager.playbackState.currentPositionMs,
            timestampEpochMs: nowMs(),
            queue: s.queue,
            participants: s.participants,
            sequenceNumber: hostSequenceNumber
        ), qos: .qos0)
    }

    private func handleIncomingPayload(_ payload: String) {
        guard let state = roomState,
              let jsonStr = RoomCrypto.decrypt(payload: payload, base64Key: state.roomKey),
              let data = jsonStr.data(using: .utf8),
              let event = try? JSONDecoder().decode(RoomEvent.self, from: data) else { return }

        lastHostPacketAt = Date()

        switch event.type {
        case "join":
            guard let p = event.participant, p.id != state.localUserId else { return }
            var updated = state.participants.filter {
                $0.id != p.id && $0.name.caseInsensitiveCompare(p.name) != .orderedSame
            }
            updated.append(p)
            roomState?.participants = updated
            let joinMsg = RoomChatMessage(
                id: UUID().uuidString,
                senderId: "system",
                senderName: "System",
                text: "👋 \(p.name) joined the room",
                timestamp: nowMs(),
                isHost: false,
                isSystemEvent: true
            )
            if !(roomState?.messages.contains(where: { $0.text == joinMsg.text && nowMs() - $0.timestamp < 3000 }) ?? false) {
                roomState?.messages.append(joinMsg)
            }
            if state.isHost {
                broadcastSyncState()
            }

        case "leave":
            guard let leftId = event.participantId, leftId != state.localUserId else { return }
            let leftName = event.participantName ?? "Listener"
            roomState?.participants.removeAll { $0.id == leftId }
            let leaveMsg = RoomChatMessage(
                id: UUID().uuidString,
                senderId: "system",
                senderName: "System",
                text: "🚪 \(leftName) left the room",
                timestamp: nowMs(),
                isHost: false,
                isSystemEvent: true
            )
            roomState?.messages.append(leaveMsg)
            checkHostFailoverIfNeeded(leftUserId: leftId)

        case "request_sync":
            if state.isHost, event.requesterId != state.localUserId {
                broadcastSyncState()
            }

        case "chat":
            if let msg = event.message,
               msg.senderId != state.localUserId,
               !state.messages.contains(where: { $0.id == msg.id }) {
                roomState?.messages.append(msg)
                roomState?.typingUsers.removeValue(forKey: msg.senderId)
            }

        case "typing":
            guard let uid = event.userId, uid != state.localUserId else { return }
            if event.isTyping == true {
                roomState?.typingUsers[uid] = event.userName ?? "Listener"
            } else {
                roomState?.typingUsers.removeValue(forKey: uid)
            }

        case "transfer_host":
            if let newHostId = event.newHostId {
                for i in 0..<(roomState?.participants.count ?? 0) {
                    roomState?.participants[i].isHost = (roomState?.participants[i].id == newHostId)
                }
                if newHostId == state.localUserId {
                    roomState?.isHost = true
                    startHostHeartbeat()
                    broadcastSyncState()
                } else {
                    roomState?.isHost = false
                    hostHeartbeatTask?.cancel()
                }
            }

        case "queue_add":
            if let added = event.item,
               !(roomState?.queue.contains(where: { $0.id == added.id }) ?? false) {
                roomState?.queue.append(added)
                if let q = roomState?.queue {
                    playerManager.updateListenTogetherQueue(q.map(\.track))
                }
            }

        case "queue_add_batch":
            if let addedItems = event.items {
                let existingIds = Set(roomState?.queue.map(\.id) ?? [])
                let newOnes = addedItems.filter { !existingIds.contains($0.id) }
                roomState?.queue.append(contentsOf: newOnes)
                if let q = roomState?.queue {
                    playerManager.updateListenTogetherQueue(q.map(\.track))
                }
            }

        case "queue_reorder":
            if let reordered = event.reorderedQueue {
                roomState?.queue = reordered
                playerManager.updateListenTogetherQueue(reordered.map(\.track))
            }

        case "queue_shuffle":
            if let shuffled = event.shuffledQueue {
                roomState?.queue = shuffled
                playerManager.updateListenTogetherQueue(shuffled.map(\.track))
            }

        case "queue_skip":
            if state.isHost {
                skipNext()
            }

        case "sync_state":
            guard !state.isHost else { return }
            // Merge participants while ensuring local user stays present
            if let remoteParticipants = event.participants {
                let hostId = event.hostId
                let me = RoomParticipant(
                    id: state.localUserId,
                    name: state.localUserName,
                    isHost: state.localUserId == hostId,
                    joinedAt: state.participants.first(where: { $0.id == state.localUserId })?.joinedAt ?? nowMs()
                )
                var merged = remoteParticipants.filter {
                    $0.id != state.localUserId && $0.name.caseInsensitiveCompare(state.localUserName) != .orderedSame
                }
                merged.insert(me, at: 0)
                roomState?.participants = merged
            }
            if let remoteQueue = event.queue {
                roomState?.queue = remoteQueue
                playerManager.updateListenTogetherQueue(remoteQueue.map(\.track))
            }
            let seq = event.sequenceNumber ?? 0
            if seq >= lastAppliedSequence || lastAppliedSequence == 0 {
                lastAppliedSequence = seq
                let pos = event.positionMs ?? 0
                let ts = event.timestampEpochMs ?? nowMs()
                let playing = event.isPlaying ?? false
                lastAuthPositionMs = pos
                lastAuthTimestampMs = ts
                lastAuthIsPlaying = playing
                roomState?.isPlaying = playing

                let elapsed = playing ? max(0, nowMs() - ts) : 0
                let targetPos = pos + elapsed

                if let track = event.currentTrack {
                    if playerManager.playbackState.currentTrack?.id != track.id {
                        roomState?.currentTrack = track
                        let q = roomState?.queue.map(\.track) ?? []
                        playerManager.playListenTogether(track: track, queue: q.isEmpty ? [track] : q, seekToMs: targetPos, autoPlay: playing)
                    } else if playerManager.playbackState.isPlaying != playing {
                        playing ? playerManager.play() : playerManager.pause()
                    }
                }
            }

        case "playback":
            let seq = event.sequenceNumber ?? 0
            if seq == 0 || seq >= lastAppliedSequence {
                if seq > 0 { lastAppliedSequence = seq }
                let action = event.action ?? ""
                let playing = (action == "PLAY") || (action == "SEEK" && lastAuthIsPlaying)
                let pos = event.positionMs ?? lastAuthPositionMs
                let ts = event.timestampEpochMs ?? nowMs()
                lastAuthPositionMs = pos
                lastAuthTimestampMs = ts
                lastAuthIsPlaying = playing
                roomState?.isPlaying = playing

                if let track = event.track, playerManager.playbackState.currentTrack?.id != track.id {
                    roomState?.currentTrack = track
                    let q = roomState?.queue.map(\.track) ?? []
                    playerManager.playListenTogether(track: track, queue: q.isEmpty ? [track] : q, seekToMs: pos, autoPlay: playing)
                } else {
                    if action == "SEEK" {
                        playerManager.seekTo(pos)
                    }
                    if playing != playerManager.playbackState.isPlaying {
                        playing ? playerManager.play() : playerManager.pause()
                    }
                }
            }

        default:
            break
        }
    }

    private func startHostHeartbeat() {
        hostHeartbeatTask?.cancel()
        hostHeartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, let s = self.roomState, s.isHost else { return }
                self.broadcastSyncState()
            }
        }
    }

    private func startGuestDriftMonitor() {
        driftCheckTask?.cancel()
        driftCheckTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self, let s = self.roomState, !s.isHost else { return }

                // 18s host silence failover
                if Date().timeIntervalSince(self.lastHostPacketAt) > 18 {
                    if let hostId = s.participants.first(where: \.isHost)?.id {
                        self.checkHostFailoverIfNeeded(leftUserId: hostId)
                    }
                }

                guard self.lastAuthIsPlaying else { continue }
                let elapsed = self.nowMs() - self.lastAuthTimestampMs
                let expectedPos = self.lastAuthPositionMs + elapsed
                let drift = abs(expectedPos - self.playerManager.playbackState.currentPositionMs)

                if drift > 750 && Date().timeIntervalSince(self.lastHardSyncAt) > 1.5 {
                    self.lastHardSyncAt = Date()
                    self.playerManager.seekTo(expectedPos)
                }
            }
        }
    }

    private func checkHostFailoverIfNeeded(leftUserId: String) {
        guard var state = roomState else { return }
        guard let oldHostIdx = state.participants.firstIndex(where: { $0.id == leftUserId && $0.isHost }) else { return }
        state.participants[oldHostIdx].isHost = false
        if let nextHost = state.participants.min(by: { $0.joinedAt < $1.joinedAt }) {
            if let idx = state.participants.firstIndex(where: { $0.id == nextHost.id }) {
                state.participants[idx].isHost = true
            }
            if nextHost.id == state.localUserId {
                state.isHost = true
                startHostHeartbeat()
            }
        }
        roomState = state
    }

    // MARK: - Helpers & Session Persistence

    private func generateRoomId() -> String {
        let letters = Array("ABCDEFGHJKLMNPQRSTUVWXYZ")
        let digits = Array("23456789")
        return String([
            letters.randomElement()!, digits.randomElement()!,
            letters.randomElement()!, digits.randomElement()!,
            letters.randomElement()!, digits.randomElement()!
        ])
    }

    private func extractRoomId(from raw: String) -> String? {
        let pattern = "[A-Z][0-9][A-Z][0-9][A-Z][0-9]"
        let upper = raw.uppercased()
        guard let range = upper.range(of: pattern, options: .regularExpression) else { return nil }
        return String(upper[range])
    }

    private func saveSession(roomId: String, roomKey: String, userName: String, isHost: Bool) {
        let session = SavedRoomSession(roomId: roomId, roomKey: roomKey, userName: userName, isHost: isHost, timestamp: nowMs())
        if let data = try? JSONEncoder().encode(session) {
            prefs.set(data, forKey: "saved_room_session")
        }
    }

    public func checkPendingRejoinSession() {
        guard let data = prefs.data(forKey: "saved_room_session"),
              let session = try? JSONDecoder().decode(SavedRoomSession.self, from: data) else { return }
        let ageMs = nowMs() - session.timestamp
        if ageMs < 12 * 3600 * 1000 {
            pendingRejoinSession = session
        } else {
            prefs.removeObject(forKey: "saved_room_session")
        }
    }

    private func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }
}
