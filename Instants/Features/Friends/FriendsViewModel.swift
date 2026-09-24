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
    private(set) var friendIDs: Set<UUID> = []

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
            friends = friendRowsResult.map { $0.otherProfile(currentUserID: myID) }
            friendIDs = Set(friends.map(\.id))
            incomingRequests = incomingResult
            pendingOutgoingIDs = outgoingResult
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
                searchResults = results.filter { $0.id != myID }
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    func sendRequest(to profile: Profile) async {
        do {
            try await FriendshipRepository.shared.sendRequest(to: profile.id)
            pendingOutgoingIDs.insert(profile.id)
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
                friends.append(friend)
                friendIDs.insert(friend.id)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
