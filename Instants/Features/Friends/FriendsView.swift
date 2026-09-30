import SwiftUI
import InstantsKit

struct FriendsView: View {
    private enum Tab: String, CaseIterable {
        case instants = "Instants"
        case friends = "Friends"
        case groups = "Groups"
    }

    @State private var viewModel = FriendsViewModel()
    @State private var feedViewModel = FriendsFeedViewModel()
    @State private var tab: Tab = .instants
    @State private var friendPendingRemoval: Profile?
    @State private var viewingIndex: Int?
    /// Snapshot of `postedItems` taken when the viewer opens. The viewer
    /// used to get the live list, so a feed reload while it was open
    /// (e.g. right after blocking someone from it) could shrink the list
    /// under its current page and crash on `items[selection]`.
    @State private var viewerItems: [FriendInstant] = []
    @State private var seenIDs = AppGroupStore.seenInstantIDs()

    /// Only friends with a current visible instant show up in the grid —
    /// matches Locket, where the home grid never renders an empty tile.
    private var postedItems: [FriendInstant] {
        feedViewModel.items.filter { $0.instant != nil }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 4)

            switch tab {
            case .instants:
                instantsTab
            case .friends:
                manageTab
            case .groups:
                GroupsView(embedded: true)
            }
        }
        .background(Theme.carbon)
        .fullScreenCover(isPresented: Binding(
            get: { viewingIndex != nil },
            set: { if !$0 { viewingIndex = nil } }
        ), onDismiss: {
            seenIDs = AppGroupStore.seenInstantIDs()
        }) {
            if let index = viewingIndex, viewerItems.indices.contains(index) {
                InstantViewerView(items: viewerItems, startIndex: index) {
                    Task { await refreshAfterBlock() }
                }
            }
        }
        .onAppear { seenIDs = AppGroupStore.seenInstantIDs() }
        .navigationTitle("Social")
        .toolbar {
            // Now on every tab's toolbar, not just this one — see
            // `ProfileCornerButton`'s doc comment.
            ToolbarItem(placement: .topBarTrailing) { InboxButton() }
            ToolbarItem(placement: .topBarTrailing) { ProfileCornerButton() }
        }
        .task { await viewModel.loadAll() }
        .task(id: tab) {
            if tab == .instants { await feedViewModel.load() }
            // `.task { loadAll() }` above only runs once per session; the
            // Friends segment should show current requests when opened.
            if tab == .friends { await viewModel.loadAll() }
        }
        // Same staleness fix as CalendarView — see InstantsChangeSignal:
        // a friend's new instant otherwise wouldn't show here until this
        // tab was freshly re-selected after an app relaunch.
        .onChange(of: InstantsChangeSignal.shared.version) {
            guard tab == .instants else { return }
            Task { await feedViewModel.load() }
        }
        // Same staleness fix, for the friend graph: a friend-request/
        // accepted push arriving on this device (bumped from AppDelegate,
        // see FriendshipChangeSignal) otherwise wouldn't show here until
        // this tab was freshly re-selected after a relaunch.
        // Reloads regardless of which segment is showing — it used to
        // bail out unless Friends was already open, so a request arriving
        // while on Instants never appeared when switching over.
        .onChange(of: FriendshipChangeSignal.shared.version) {
            Task { await viewModel.loadAll() }
        }
        // A friend-request/accepted notification tap sets this so the
        // Manage/Requests segment is what's actually shown, not whichever
        // segment Social last had selected. Consumed once, then cleared.
        .onChange(of: AppTabRouter.shared.pendingSocialSubTab) {
            guard let pending = AppTabRouter.shared.pendingSocialSubTab else { return }
            if pending == .friends { tab = .friends }
            AppTabRouter.shared.pendingSocialSubTab = nil
        }
        .confirmationDialog(
            "Remove \(friendPendingRemoval?.username ?? "friend")?",
            isPresented: Binding(
                get: { friendPendingRemoval != nil },
                set: { if !$0 { friendPendingRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                guard let friend = friendPendingRemoval else { return }
                Task { await viewModel.removeFriend(friend) }
                friendPendingRemoval = nil
            }
            Button("Cancel", role: .cancel) { friendPendingRemoval = nil }
        } message: {
            Text("They'll stop seeing your instants and you'll stop seeing theirs.")
        }
    }

    // MARK: - Manage

    private var manageTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                searchSection

                if !viewModel.incomingRequests.isEmpty {
                    section(title: "Requests") {
                        ForEach(viewModel.incomingRequests) { request in
                            requestRow(request)
                        }
                    }
                }

                section(title: "\(viewModel.friends.count) \(viewModel.friends.count == 1 ? "Friend" : "Friends")") {
                    if viewModel.friends.isEmpty {
                        Text("No friends yet — search a username above to add one.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.fog)
                    } else {
                        ForEach(viewModel.friends) { friend in
                            friendRow(friend)
                        }
                    }
                }

                if let errorMessage = viewModel.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
            .padding(20)
        }
        .refreshable { await viewModel.loadAll() }
    }

    private var searchSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(
                "",
                text: Binding(get: { viewModel.searchQuery }, set: { viewModel.searchQuery = $0 }),
                prompt: Text("Search username").foregroundStyle(Theme.fog)
            )
            .foregroundStyle(Theme.bone)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(12)
            .background(Theme.slate)
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlRadius)
                    .stroke(Theme.line, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))

            if !viewModel.searchResults.isEmpty {
                VStack(spacing: 8) {
                    ForEach(viewModel.searchResults) { profile in
                        searchResultRow(profile)
                    }
                }
            }

            InviteFriendsButton()
        }
    }

    private func searchResultRow(_ profile: Profile) -> some View {
        row {
            AvatarView(profile: profile)
            UsernameWithMood(profile: profile)
                .foregroundStyle(Theme.bone)
            Spacer()
            if viewModel.friendIDs.contains(profile.id) {
                Text("Friends")
                    .font(.footnote)
                    .foregroundStyle(Theme.fog)
            } else if viewModel.incomingRequesterIDs.contains(profile.id) {
                // They already asked you — accept rather than send a
                // second request the other way.
                Button("Accept") {
                    Task { await viewModel.sendRequest(to: profile) }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.bone)
            } else if viewModel.pendingOutgoingIDs.contains(profile.id) {
                Text("Requested")
                    .font(.footnote)
                    .foregroundStyle(Theme.fog)
            } else {
                Button("Add") {
                    Task { await viewModel.sendRequest(to: profile) }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.bone)
            }
        }
    }

    private func requestRow(_ request: FriendshipWithProfiles) -> some View {
        row {
            AvatarView(profile: request.requester)
            UsernameWithMood(profile: request.requester)
                .foregroundStyle(Theme.bone)
            Spacer()
            UserModerationMenu(profile: request.requester) {
                Task { await refreshAfterBlock() }
            }

            Button("Decline") {
                Task { await viewModel.respond(to: request, accept: false) }
            }
            .font(.footnote)
            .foregroundStyle(Theme.fog)

            Button("Accept") {
                Task { await viewModel.respond(to: request, accept: true) }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.bone)
        }
    }

    private func friendRow(_ friend: Profile) -> some View {
        row {
            AvatarView(profile: friend)
            UsernameWithMood(profile: friend)
                .foregroundStyle(Theme.bone)
            Spacer()
            Button("Remove") {
                friendPendingRemoval = friend
            }
            .font(.footnote)
            .foregroundStyle(Theme.fog)

            UserModerationMenu(profile: friend) {
                Task { await refreshAfterBlock() }
            }
        }
    }

    // MARK: - Instants feed

    /// Locket-style mosaic: one tile per friend with a current visible
    /// instant (friends waiting on their first photo don't get an empty
    /// tile — that state still exists, just in the Friends/Manage tab).
    private let gridColumns = [GridItem(.flexible(), spacing: 3), GridItem(.flexible(), spacing: 3), GridItem(.flexible(), spacing: 3)]

    private var instantsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if feedViewModel.isLoading && feedViewModel.items.isEmpty {
                    Text("Loading…")
                        .font(.subheadline)
                        .foregroundStyle(Theme.fog)
                        .padding(.top, 20)
                        .padding(.horizontal, 20)
                } else if postedItems.isEmpty {
                    // Was "the Friends section" — stale since the tab
                    // holding this segment was renamed "Social" and this
                    // one is now specifically the "Friends" segment
                    // within it (see the Tab enum above), not a
                    // screen-level section named "Friends" anymore.
                    Text("Add a friend in the Friends tab above to see their instants here.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.fog)
                        .padding(.top, 20)
                        .padding(.horizontal, 20)
                } else {
                    LazyVGrid(columns: gridColumns, spacing: 3) {
                        ForEach(Array(postedItems.enumerated()), id: \.element.id) { index, item in
                            feedTile(item) {
                                viewerItems = postedItems
                                viewingIndex = index
                            }
                        }
                    }
                }

                if let errorMessage = feedViewModel.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 20)
                }
            }
            .padding(.top, 4)
        }
        .refreshable { await feedViewModel.load() }
    }

    private func feedTile(_ item: FriendInstant, onTap: @escaping () -> Void) -> some View {
        let isUnseen = item.instant.map { !seenIDs.contains($0.id) } ?? false
        return Button(action: onTap) {
            GeometryReader { proxy in
                feedThumbnail(item)
                    .frame(width: proxy.size.width, height: proxy.size.width)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                    .overlay(alignment: .bottomLeading) {
                        Text(item.friend.username)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.bone)
                            .lineLimit(1)
                            .padding(6)
                            .background(
                                LinearGradient(colors: [.black.opacity(0.55), .black.opacity(0)], startPoint: .bottom, endPoint: .top)
                            )
                    }
                    .overlay(alignment: .topTrailing) {
                        if isUnseen {
                            Circle()
                                .fill(Theme.flash)
                                .frame(width: 10, height: 10)
                                .padding(6)
                                .accessibilityLabel("New")
                        }
                    }
            }
            .aspectRatio(1, contentMode: .fit)
        }
        .buttonStyle(.plain)
        .contextMenu {
            UserModerationMenu(profile: item.friend, instantID: item.instant?.id) {
                Task { await refreshAfterBlock() }
            }
        }
    }

    private func refreshAfterBlock() async {
        await viewModel.loadAll()
        await feedViewModel.load()
    }

    /// Downsampled, off-main-thread decode (see `CachedPhotoView`) — a
    /// 3-column tile is ~130pt wide, so ~450px is plenty at 3x.
    private func feedThumbnail(_ item: FriendInstant) -> some View {
        CachedPhotoView(fileName: item.cachedImageFileName, maxPixel: 450)
    }

    // MARK: - Shared row shell

    /// Consistent card shape (avatar + content, Slate background, rounded
    /// corners) behind every row type — search results, requests, and
    /// friends all compose from this one shell.
    private func row<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            content()
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(Theme.slate)
        .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
    }

    private func section<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.fog)
            VStack(spacing: 8) {
                content()
            }
        }
    }
}

#Preview {
    NavigationStack {
        FriendsView()
    }
}
