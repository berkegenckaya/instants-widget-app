import Foundation
import InstantsKit
import Observation

@MainActor
@Observable
final class FriendsViewModel {
    private(set) var friends: [Profile] = []
    private(set) var incomingRequests: [FriendshipWithProfiles] = []
    private(set) var searchResults: [Profile] = []
    private(set) var pendingOutgoingIDs: Set<UUID> = []
    /// People who sent *you* a pending request — search shows "Accept"
    /// for them instead of "Add" (which used to create a second,
    /// reverse-direction friendship row).
    var incomingRequesterIDs: Set<UUID> {
        guard let myID else { return [] }
        return Set(incomingRequests.map { $0.otherProfile(currentUserID: myID).id })
    }
    private(set) var friendIDs: Set<UUID> = []
    private var blockedIDs: Set<UUID> = []

    var searchQuery = "" {
        didSet { scheduleSearch() }
    }
    var isLoading = false
    var errorMessage: String?

    private var searchTask: Task<Void, Never>?
    private var myID: UUID? { AuthService.shared.currentUserID }

    func loadAll() async {
        guard let myID else { return }
        errorMessage = nil
        isLoading = true
        defer { isLoading = false }
        do {
            async let friendRows = FriendshipRepository.shared.fetchFriends()
            async let incoming = FriendshipRepository.shared.fetchIncomingRequests()
            async let outgoing = FriendshipRepository.shared.fetchOutgoingPendingAddresseeIDs()

            let (friendRowsResult, incomingResult, outgoingResult) = try await (friendRows, incoming, outgoing)
            // Deduplicated by friend id: two accepted rows for the same
            // pair (possible before migration 00018) used to list the
            // friend twice and crash `Dictionary(uniqueKeysWithValues:)`.
            var seen = Set<UUID>()
            friends = friendRowsResult
                .map { $0.otherProfile(currentUserID: myID) }
                .filter { seen.insert($0.id).inserted }
            friendIDs = Set(friends.map(\.id))
            friendshipIDsByFriendID = Dictionary(
                friendRowsResult.map { ($0.otherProfile(currentUserID: myID).id, $0.id) },
                uniquingKeysWith: { first, _ in first }
            )
            incomingRequests = incomingResult
            pendingOutgoingIDs = outgoingResult
            blockedIDs = Set(((try? await ModerationRepository.shared.fetchBlocked()) ?? []).map(\.id))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        let query = searchQuery.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else {
            searchResults = []
            return
        }
        searchTask = Task {
            // Light debounce so every keystroke doesn't fire a request.
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            do {
                let results = try await ProfileRepository.shared.searchUsernames(matching: query)
                guard !Task.isCancelled else { return }
                searchResults = results.filter { $0.id != myID && !blockedIDs.contains($0.id) }
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    func sendRequest(to profile: Profile) async {
        do {
            let becameFriends = try await FriendshipRepository.shared.sendRequest(to: profile.id)
            if becameFriends {
                // They had already requested you — accepted instead.
                await loadAll()
                FriendInstantsSyncService.shared.syncInBackground()
            } else {
                pendingOutgoingIDs.insert(profile.id)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// The accepted `friendships` row per friend id — kept so
    /// `removeFriend` has the friendship id to delete without a second
    /// fetch (the row itself isn't otherwise shown in the UI).
    private var friendshipIDsByFriendID: [UUID: UUID] = [:]

    func removeFriend(_ friend: Profile) async {
        guard let friendshipID = friendshipIDsByFriendID[friend.id] else { return }
        do {
            try await FriendshipRepository.shared.removeFriend(friendshipID: friendshipID, otherUserID: friend.id)
            friends.removeAll { $0.id == friend.id }
            friendIDs.remove(friend.id)
            friendshipIDsByFriendID.removeValue(forKey: friend.id)
            // Their photo shouldn't stay on the widget/feed until some
            // unrelated sync happens to run.
            FriendInstantsSyncService.shared.syncInBackground()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func respond(to request: FriendshipWithProfiles, accept: Bool) async {
        guard let myID else { return }
        let otherUserID = request.otherProfile(currentUserID: myID).id
        do {
            try await FriendshipRepository.shared.respond(to: request.id, accept: accept, otherUserID: otherUserID)
            incomingRequests.removeAll { $0.id == request.id }
            if accept {
                let friend = request.otherProfile(currentUserID: myID)
                if !friendIDs.contains(friend.id) { friends.append(friend) }
                friendIDs.insert(friend.id)
                friendshipIDsByFriendID[friend.id] = request.id
                FriendInstantsSyncService.shared.syncInBackground()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
