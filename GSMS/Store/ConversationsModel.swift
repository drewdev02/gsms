import Foundation
import GSMSDomain
import Observation

@MainActor
@Observable
final class ConversationsModel {
    private(set) var all: [Conversation] = []
    var searchQuery = ""
    var selectedFolder: ConversationFolder = .inbox
    private(set) var pinnedIDs: Set<ConversationID> = []
    private(set) var unreadOverlayIDs: Set<ConversationID> = []

    /// The conversations in the selected folder. While there is a search query, archived conversations
    /// are included too (rows mark them as archived), so the search covers everything.
    var filtered: [Conversation] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            return sortConversations(all.filter { conv in
                selectedFolder == .archived ? conv.isArchived : !conv.isArchived
            })
        }
        let normalizedQuery = PhoneNormalization.matchingKey(query)
        let searched = all.filter { conv in
            if conv.title.localizedCaseInsensitiveContains(query)
                || conv.snippet.localizedCaseInsensitiveContains(query) {
                return true
            }
            return conv.participants.contains { participant in
                participant.name.localizedCaseInsensitiveContains(query)
                    || participant.formattedNumber.localizedCaseInsensitiveContains(query)
                    || (!normalizedQuery.isEmpty
                        && PhoneNormalization.matchingKey(participant.normalizedNumber).contains(normalizedQuery))
            }
        }
        return sortConversations(searched)
    }

    var totalUnreadCount: Int {
        all.reduce(into: 0) { count, conv in
            guard !conv.isArchived, !conv.isMuted else { return }
            if conv.unreadCount > 0 {
                count += conv.unreadCount
            } else if unreadOverlayIDs.contains(conv.id) {
                count += 1
            }
        }
    }

    func isPinned(_ id: ConversationID) -> Bool {
        pinnedIDs.contains(id)
    }

    func isEffectiveUnread(_ conv: Conversation) -> Bool {
        conv.unreadCount > 0 || unreadOverlayIDs.contains(conv.id)
    }

    func setPinned(_ pinned: Bool, for id: ConversationID) {
        if pinned {
            pinnedIDs.insert(id)
        } else {
            pinnedIDs.remove(id)
        }
    }

    func setLocalUnread(_ unread: Bool, for id: ConversationID) {
        if unread {
            unreadOverlayIDs.insert(id)
        } else {
            unreadOverlayIDs.remove(id)
        }
    }

    func hydrateOverlays(pinned: Set<ConversationID>, unreadOverlay: Set<ConversationID>) {
        pinnedIDs = pinned
        unreadOverlayIDs = unreadOverlay
    }

    func merge(_ incoming: [Conversation]) {
        var byID = Dictionary(
            uniqueKeysWithValues: all.filter { !$0.id.rawValue.isEmpty }.map { ($0.id, $0) }
        )
        for conv in incoming where !conv.id.rawValue.isEmpty {
            let existing = byID[conv.id]
            let mergedMuted = conv.isMuted || (existing?.isMuted ?? false)
            byID[conv.id] = Conversation(
                id: conv.id,
                stableID: conv.stableID,
                title: conv.title,
                snippet: conv.snippet,
                lastMessageAt: conv.lastMessageAt,
                unreadCount: conv.unreadCount,
                isMuted: mergedMuted,
                isArchived: conv.isArchived,
                isRCS: conv.isRCS,
                isGroup: conv.isGroup,
                avatarHexColor: conv.avatarHexColor,
                defaultOutgoingParticipantID: conv.defaultOutgoingParticipantID,
                latestMessageID: conv.latestMessageID ?? existing?.latestMessageID,
                participants: conv.participants.isEmpty ? (existing?.participants ?? []) : conv.participants,
                simNumber: conv.simNumber ?? existing?.simNumber
            )
            if conv.unreadCount > 0 {
                unreadOverlayIDs.remove(conv.id)
            }
        }
        all = sortConversations(Array(byID.values))
    }

    func updateMute(_ isMuted: Bool, for id: ConversationID) {
        guard let idx = all.firstIndex(where: { $0.id == id }) else { return }
        let conv = all[idx]
        all[idx] = Conversation(
            id: conv.id,
            stableID: conv.stableID,
            title: conv.title,
            snippet: conv.snippet,
            lastMessageAt: conv.lastMessageAt,
            unreadCount: conv.unreadCount,
            isMuted: isMuted,
            isArchived: conv.isArchived,
            isRCS: conv.isRCS,
            isGroup: conv.isGroup,
            avatarHexColor: conv.avatarHexColor,
            defaultOutgoingParticipantID: conv.defaultOutgoingParticipantID,
            latestMessageID: conv.latestMessageID,
            participants: conv.participants,
            simNumber: conv.simNumber
        )
    }

    func updateArchived(_ isArchived: Bool, for id: ConversationID) {
        guard let idx = all.firstIndex(where: { $0.id == id }) else { return }
        let conv = all[idx]
        all[idx] = Conversation(
            id: conv.id,
            stableID: conv.stableID,
            title: conv.title,
            snippet: conv.snippet,
            lastMessageAt: conv.lastMessageAt,
            unreadCount: conv.unreadCount,
            isMuted: conv.isMuted,
            isArchived: isArchived,
            isRCS: conv.isRCS,
            isGroup: conv.isGroup,
            avatarHexColor: conv.avatarHexColor,
            defaultOutgoingParticipantID: conv.defaultOutgoingParticipantID,
            latestMessageID: conv.latestMessageID,
            participants: conv.participants,
            simNumber: conv.simNumber
        )
        all = sortConversations(all)
    }

    func clearUnread(for id: ConversationID) {
        unreadOverlayIDs.remove(id)
        guard let idx = all.firstIndex(where: { $0.id == id }), all[idx].unreadCount > 0 else { return }
        let conv = all[idx]
        all[idx] = Conversation(
            id: conv.id,
            stableID: conv.stableID,
            title: conv.title,
            snippet: conv.snippet,
            lastMessageAt: conv.lastMessageAt,
            unreadCount: 0,
            isMuted: conv.isMuted,
            isArchived: conv.isArchived,
            isRCS: conv.isRCS,
            isGroup: conv.isGroup,
            avatarHexColor: conv.avatarHexColor,
            defaultOutgoingParticipantID: conv.defaultOutgoingParticipantID,
            latestMessageID: conv.latestMessageID,
            participants: conv.participants,
            simNumber: conv.simNumber
        )
    }

    func remove(id: ConversationID) {
        all.removeAll { $0.id == id }
        pinnedIDs.remove(id)
        unreadOverlayIDs.remove(id)
    }

    func reset() {
        all = []
        searchQuery = ""
        selectedFolder = .inbox
        pinnedIDs = []
        unreadOverlayIDs = []
    }

    private func sortConversations(_ items: [Conversation]) -> [Conversation] {
        items.sorted { lhs, rhs in
            let leftPinned = !lhs.isArchived && pinnedIDs.contains(lhs.id)
            let rightPinned = !rhs.isArchived && pinnedIDs.contains(rhs.id)
            if leftPinned != rightPinned {
                return leftPinned
            }
            return lhs.lastMessageAt > rhs.lastMessageAt
        }
    }
}
