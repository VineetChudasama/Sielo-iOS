import Foundation
import SieloCoreModels

public enum RoomConnectionState: String, Sendable {
    case disconnected = "DISCONNECTED"
    case connecting = "CONNECTING"
    case connected = "CONNECTED"
    case reconnecting = "RECONNECTING"
    case error = "ERROR"
}

public struct RoomParticipant: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public var name: String
    public var isHost: Bool
    public let joinedAt: Int64
    public var songsAddedCount: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, isHost, joinedAt
    }

    public init(id: String, name: String, isHost: Bool, joinedAt: Int64, songsAddedCount: Int? = nil) {
        self.id = id
        self.name = name
        self.isHost = isHost
        self.joinedAt = joinedAt
        self.songsAddedCount = songsAddedCount
    }
}

public struct RoomChatMessage: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let senderId: String
    public let senderName: String
    public let text: String
    public let timestamp: Int64
    public let isHost: Bool
    public let isSystemEvent: Bool
    public var replyToText: String?
    public var replyToSender: String?
}

public struct RoomQueueItem: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let track: SieloTrack
    public let addedBy: String
    public let addedAt: Int64
}

public struct ActiveRoomState: Sendable {
    public let roomId: String
    public let roomKey: String
    public let localUserId: String
    public let localUserName: String
    public var isHost: Bool
    public var participants: [RoomParticipant]
    public var queue: [RoomQueueItem]
    public var currentTrack: SieloTrack?
    public var isPlaying: Bool
    public var positionMs: Int64
    public var messages: [RoomChatMessage]
    public var typingUsers: [String: String]
    public var connectionState: RoomConnectionState

    public var inviteURL: String {
        "https://sielo.site/listen/\(roomId)?key=\(roomKey)"
    }
}

public struct SavedRoomSession: Codable, Sendable {
    public let roomId: String
    public let roomKey: String
    public let userName: String
    public let isHost: Bool
    public let timestamp: Int64
}

public struct RoomEvent: Codable, Sendable {
    public let type: String

    // Join
    public var participant: RoomParticipant?

    // Leave
    public var participantId: String?
    public var participantName: String?

    // SyncState
    public var hostId: String?
    public var currentTrack: SieloTrack?
    public var isPlaying: Bool?
    public var positionMs: Int64?
    public var timestampEpochMs: Int64?
    public var queue: [RoomQueueItem]?
    public var participants: [RoomParticipant]?
    public var sequenceNumber: Int64?

    // RequestSync
    public var requesterId: String?

    // PlaybackAction
    public var action: String?
    public var track: SieloTrack?
    public var triggeredBy: String?

    // AddToQueue / AddBatchToQueue
    public var item: RoomQueueItem?
    public var items: [RoomQueueItem]?
    public var playlistTitle: String?
    public var addedBy: String?

    // ReorderQueue / ShuffleQueue
    public var fromIndex: Int?
    public var toIndex: Int?
    public var reorderedQueue: [RoomQueueItem]?
    public var senderId: String?
    public var shuffledQueue: [RoomQueueItem]?

    // Chat
    public var message: RoomChatMessage?

    // Typing
    public var userId: String?
    public var userName: String?
    public var isTyping: Bool?

    // TransferHost
    public var newHostId: String?
    public var newHostName: String?
    public var previousHostName: String?

    public init(
        type: String,
        participant: RoomParticipant? = nil,
        participantId: String? = nil,
        participantName: String? = nil,
        hostId: String? = nil,
        currentTrack: SieloTrack? = nil,
        isPlaying: Bool? = nil,
        positionMs: Int64? = nil,
        timestampEpochMs: Int64? = nil,
        queue: [RoomQueueItem]? = nil,
        participants: [RoomParticipant]? = nil,
        sequenceNumber: Int64? = nil,
        requesterId: String? = nil,
        action: String? = nil,
        track: SieloTrack? = nil,
        triggeredBy: String? = nil,
        item: RoomQueueItem? = nil,
        items: [RoomQueueItem]? = nil,
        playlistTitle: String? = nil,
        addedBy: String? = nil,
        fromIndex: Int? = nil,
        toIndex: Int? = nil,
        reorderedQueue: [RoomQueueItem]? = nil,
        senderId: String? = nil,
        shuffledQueue: [RoomQueueItem]? = nil,
        message: RoomChatMessage? = nil,
        userId: String? = nil,
        userName: String? = nil,
        isTyping: Bool? = nil,
        newHostId: String? = nil,
        newHostName: String? = nil,
        previousHostName: String? = nil
    ) {
        self.type = type
        self.participant = participant
        self.participantId = participantId
        self.participantName = participantName
        self.hostId = hostId
        self.currentTrack = currentTrack
        self.isPlaying = isPlaying
        self.positionMs = positionMs
        self.timestampEpochMs = timestampEpochMs
        self.queue = queue
        self.participants = participants
        self.sequenceNumber = sequenceNumber
        self.requesterId = requesterId
        self.action = action
        self.track = track
        self.triggeredBy = triggeredBy
        self.item = item
        self.items = items
        self.playlistTitle = playlistTitle
        self.addedBy = addedBy
        self.fromIndex = fromIndex
        self.toIndex = toIndex
        self.reorderedQueue = reorderedQueue
        self.senderId = senderId
        self.shuffledQueue = shuffledQueue
        self.message = message
        self.userId = userId
        self.userName = userName
        self.isTyping = isTyping
        self.newHostId = newHostId
        self.newHostName = newHostName
        self.previousHostName = previousHostName
    }
}
