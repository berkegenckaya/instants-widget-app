import SwiftUI
import InstantsKit

/// The Calendar tab — the signed-in user's own instant history as a
/// monthly grid (default) with group streak badges, plus an "Activity"
/// segment for the current-photo card + "Seen by"/reactions + flat
/// History list. Promoted from a Profile sub-screen to its own main tab
/// — see the 2026-09-27 changelog entry.
struct CalendarView: View {
    private enum Segment: String, CaseIterable {
        case calendar = "Calendar"
        case activity = "Activity"
    }

    @State private var viewModel = CalendarViewModel()
    @State private var instantPendingDeletion: Instant?
    @State private var activityInstant: Instant?
    @State private var selectedDaySelection: DaySelection?
    @State private var segment: Segment = .calendar
    @State private var visibleMonth = Calendar.current.startOfDay(for: .now)

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private static let monthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "LLLL yyyy"
        return formatter
    }()

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Picker("", selection: $segment) {
                        ForEach(Segment.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    switch segment {
                    case .calendar:
                        calendarContent
                    case .activity:
                        activityContent(minHeight: proxy.size.height - 80)
                    }

                    if let errorMessage = viewModel.errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .padding(20)
                .frame(minHeight: proxy.size.height, alignment: .top)
            }
        }
        .background(Theme.carbon)
        .navigationTitle("Calendar")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { InboxButton() }
            ToolbarItem(placement: .topBarTrailing) { ProfileCornerButton() }
        }
        // The "someone's streak just went up" celebration — see
        // `streakIncreaseTrigger`'s doc comment. A haptic alone (no
        // extra animation state) keeps this simple; the streak numbers
        // themselves already animate via `.contentTransition(
        // .numericText())` in `streakRow`.
        .sensoryFeedback(.success, trigger: viewModel.streakIncreaseTrigger)
        // onAppear (not .task) so switching away and back refreshes this
        // (e.g. streaks after the daily cron) — throttled, since every
        // tab switch used to fire the full set of requests. Posting and
        // pull-to-refresh still force a reload (see below).
        .onAppear { Task { await viewModel.loadIfStale() } }
        .sheet(item: $activityInstant) { instant in
            InstantActivitySheet(instant: instant)
        }
        .sheet(item: $selectedDaySelection) { selection in
            DayInstantDetailView(instants: selection.instants, viewModel: viewModel) {
                selectedDaySelection = nil
            }
        }
        .confirmationDialog(
            "Delete this instant?",
            isPresented: Binding(
                get: { instantPendingDeletion != nil },
                set: { if !$0 { instantPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                guard let instant = instantPendingDeletion else { return }
                instantPendingDeletion = nil
                Task { await viewModel.delete(instant) }
            }
            Button("Cancel", role: .cancel) { instantPendingDeletion = nil }
        } message: {
            Text("It will be removed for you and your friends.")
        }
        .refreshable { await viewModel.load() }
        // TabView keeps each tab's view alive after its first visit, so
        // this screen's `.task` above doesn't re-fire just from
        // switching back to this tab — without this, posting a new
        // instant from Capture left this "current" card showing the
        // previous photo until the app was fully relaunched. See
        // InstantsChangeSignal.
        .onChange(of: InstantsChangeSignal.shared.version) {
            Task { await viewModel.load() }
        }
    }

    // MARK: - Calendar segment

    private var calendarContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !streakBadges.isEmpty {
                streakRow
            }
            monthHeader
            calendarGrid
        }
    }

    private var streakBadges: [GroupWithMembers] {
        viewModel.groupStreaks.filter { $0.streak.currentStreak > 0 }
    }

    private var streakRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(streakBadges) { group in
                    HStack(spacing: 4) {
                        Text("🔥")
                        Text(group.group.name + " ·")
                        Text("\(group.streak.currentStreak)")
                            .contentTransition(.numericText(value: Double(group.streak.currentStreak)))
                        Text("d")
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.bone)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Theme.slate)
                    .clipShape(Capsule())
                    .animation(.bouncy, value: group.streak.currentStreak)
                }
            }
        }
    }

    private var monthHeader: some View {
        HStack {
            Button {
                shiftMonth(by: -1)
            } label: {
                Image(systemName: "chevron.left")
            }
            Spacer()
            Text(Self.monthFormatter.string(from: visibleMonth))
                .font(.headline)
                .foregroundStyle(Theme.bone)
            Spacer()
            Button {
                shiftMonth(by: 1)
            } label: {
                Image(systemName: "chevron.right")
            }
        }
        .foregroundStyle(Theme.fog)
    }

    private func shiftMonth(by delta: Int) {
        guard let next = Calendar.current.date(byAdding: .month, value: delta, to: visibleMonth) else { return }
        visibleMonth = next
    }

    private var calendarGrid: some View {
        let days = daysInVisibleMonth()
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(days, id: \.self) { day in
                if let day {
                    dayCell(day)
                } else {
                    Color.clear.frame(height: 44)
                }
            }
        }
    }

    private func dayCell(_ day: Date) -> some View {
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: day)
        let dayInstants = viewModel.instantsByDay[dayStart] ?? []
        let instant = dayInstants.first
        let isToday = calendar.isDateInToday(day)
        let content = ZStack {
            if let instant {
                SignedPhoto(instant: instant, viewModel: viewModel, maxPixel: 160)
            } else {
                Theme.slate.opacity(0.5)
            }
            Text("\(calendar.component(.day, from: day))")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(instant != nil ? Theme.bone : Theme.fog)
                .padding(3)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // Multiple posts the same day (expected now that a ~2h post
            // cadence is encouraged — see the expiry reminder) would
            // otherwise be silently hidden behind the newest thumbnail;
            // this badge is the only hint there's more to page through.
            if dayInstants.count > 1 {
                Text("+\(dayInstants.count - 1)")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.carbon)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(Theme.flash)
                    .clipShape(Capsule())
                    .padding(3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
        .frame(height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isToday ? Theme.flash : .clear, lineWidth: 1.5)
        )

        return Group {
            if !dayInstants.isEmpty {
                Button {
                    selectedDaySelection = DaySelection(id: dayStart, instants: dayInstants)
                } label: {
                    content
                }
                .buttonStyle(.plain)
            } else {
                content
            }
        }
    }

    /// Leading `nil`s pad the grid so day 1 lands in the correct weekday
    /// column; trailing days simply stop at month end.
    private func daysInVisibleMonth() -> [Date?] {
        let calendar = Calendar.current
        guard let range = calendar.range(of: .day, in: .month, for: visibleMonth),
              let firstOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: visibleMonth))
        else { return [] }

        let firstWeekday = calendar.component(.weekday, from: firstOfMonth) - calendar.firstWeekday
        let leadingBlanks = (firstWeekday + 7) % 7

        var days: [Date?] = Array(repeating: nil, count: leadingBlanks)
        for offset in range {
            if let date = calendar.date(byAdding: .day, value: offset - 1, to: firstOfMonth) {
                days.append(date)
            }
        }
        return days
    }

    // MARK: - Activity segment (the pre-existing current photo + History)

    /// "Friends can see this for Xh Ym more" — the current instant is
    /// the only one this applies to (older History rows have already
    /// dropped out of friends' visibility long before you'd scroll to
    /// them), surfacing `FriendInstantsSyncService.visibilityWindow` so
    /// the poster isn't guessing when their "moment" stops being live on
    /// friends' widgets/feed. Updates every minute via `TimelineView`
    /// rather than only on load, since sitting on this screen for a
    /// while shouldn't show a stale countdown.
    @ViewBuilder
    private func visibilityCountdown(_ instant: Instant) -> some View {
        let expiresAt = instant.createdAt.addingTimeInterval(FriendInstantsSyncService.visibilityWindow)
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let remaining = expiresAt.timeIntervalSince(context.date)
            if remaining > 0 {
                let minutes = Int(remaining / 60) + 1 // round up, so it never reads "0m" while still visible
                Text("Friends can see this for \(minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m") more")
                    .font(.caption2)
                    .foregroundStyle(Theme.fog)
            } else {
                Text("No longer visible to friends")
                    .font(.caption2)
                    .foregroundStyle(Theme.fog)
            }
        }
    }

    /// "Seen by N" plus a tally of reactions — tap for the full list.
    private func activityLine(_ instant: Instant) -> some View {
        let views = viewModel.viewCounts[instant.id] ?? 0
        let reactions = (viewModel.reactionSummaries[instant.id] ?? [:]).sorted { $0.value > $1.value }
        return Button {
            activityInstant = instant
        } label: {
            HStack(spacing: 10) {
                Label(views == 1 ? "Seen by 1" : "Seen by \(views)", systemImage: "eye")
                    .labelStyle(.titleAndIcon)
                ForEach(reactions, id: \.key) { emoji, count in
                    Text("\(emoji) \(count)")
                }
                Spacer()
            }
            .font(.footnote)
            .foregroundStyle(Theme.fog)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func activityContent(minHeight: CGFloat) -> some View {
        if let current = viewModel.current {
            VStack(alignment: .leading, spacing: 24) {
                currentCard(current)

                if !viewModel.history.isEmpty {
                    section(title: "History") {
                        // Lazy so a long history doesn't load every row's
                        // photo up front.
                        LazyVStack(spacing: 8) {
                            ForEach(viewModel.history) { instant in
                                historyRow(instant)
                            }
                        }
                    }
                }
            }
        } else if !viewModel.isLoading {
            emptyState
                .frame(maxWidth: .infinity)
                .frame(minHeight: minHeight)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "bolt.circle")
                .font(.system(size: 40))
            Text("No instants yet")
                .font(.headline)
                .foregroundStyle(Theme.bone)
            Text("Take your first photo in the Capture tab —\nit'll show up here, and on your friends' widgets.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(Theme.fog)
    }

    private func currentCard(_ instant: Instant) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SignedPhoto(instant: instant, viewModel: viewModel)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .bottom) { captionPill(instant) }
                .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                .contextMenu { deleteButton(instant) }

            HStack {
                Spacer()
                Text(Self.dateFormatter.string(from: instant.createdAt))
                    .font(.caption)
                    .foregroundStyle(Theme.fog)
            }

            visibilityCountdown(instant)
            activityLine(instant)
        }
    }

    private func historyRow(_ instant: Instant) -> some View {
        HStack(spacing: 12) {
            SignedPhoto(instant: instant, viewModel: viewModel, maxPixel: 180)
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 2) {
                Text(Self.dateFormatter.string(from: instant.createdAt))
                    .font(.subheadline)
                    .foregroundStyle(Theme.bone)
                if let caption = instant.caption, !caption.isEmpty {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(Theme.fog)
                        .lineLimit(1)
                }
                activityLine(instant)
            }
            Spacer()
        }
        .padding(10)
        .background(Theme.slate)
        .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
        .contextMenu { deleteButton(instant) }
    }

    private func deleteButton(_ instant: Instant) -> some View {
        Button(role: .destructive) {
            instantPendingDeletion = instant
        } label: {
            Label("Delete", systemImage: "trash")
        }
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

/// One of the user's own instant photos. Served from `OwnPhotoCache`
/// (disk) + `ThumbnailCache` (memory), downsampled to `maxPixel` and
/// decoded off the main thread; only a cache miss goes to the network
/// (signed URL, cached by `CalendarViewModel.signedURLs`, then a single
/// download written to disk). Was `AsyncImage` over a signed URL — full-
/// size downloads for 44pt day cells, repeated every session.
private struct SignedPhoto: View {
    let instant: Instant
    let viewModel: CalendarViewModel
    /// Longest side to decode at, in pixels.
    var maxPixel: CGFloat = InstantImageSpec.maxDimension

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Theme.slate
            }
        }
        .task(id: instant.id) {
            await load()
        }
    }

    private var memoryKey: String { "own/\(instant.id.uuidString)" }

    private func load() async {
        if let cached = ThumbnailCache.shared.image(fileName: memoryKey, maxPixel: maxPixel) {
            image = cached
            return
        }
        if !OwnPhotoCache.contains(instant.id) {
            guard let url = await viewModel.signedURL(for: instant),
                  let response = try? await URLSession.shared.data(from: url),
                  (response.1 as? HTTPURLResponse)?.statusCode == 200 else { return }
            // Never cache an error body as if it were the photo.
            OwnPhotoCache.store(response.0, for: instant.id)
        }
        guard let decoded = await OwnPhotoCache.thumbnail(for: instant.id, maxPixel: maxPixel) else { return }
        ThumbnailCache.shared.store(decoded, fileName: memoryKey, maxPixel: maxPixel)
        image = decoded
    }
}

/// The instant's caption as its styled pill, sitting on the photo the
/// same way it does on friends' widgets.
@ViewBuilder
private func captionPill(_ instant: Instant) -> some View {
    if let style = instant.captionStyle {
        CaptionPill(style: style)
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
    }
}

/// One tapped calendar day's full instant list — wraps the array so
/// `.sheet(item:)` has a stable `Identifiable` even though a day can now
/// hold more than one instant (see `DayInstantDetailView`).
private struct DaySelection: Identifiable {
    let id: Date
    let instants: [Instant]
}

/// Opened by tapping a photo in the Calendar grid — the full photo plus
/// caption/date, "Seen by"/reactions, and delete, self-contained so it
/// works as a sheet stacked over `CalendarView`'s own sheet/dialog state
/// without sharing it. A day can hold more than one instant now that
/// posting every ~2h is expected (see the expiry reminder) — this pages
/// through all of that day's instants, newest first, rather than only
/// ever showing the newest and hiding the rest (the bug this replaced).
private struct DayInstantDetailView: View {
    let viewModel: CalendarViewModel
    var onDeleted: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var instants: [Instant]
    @State private var selectedIndex = 0
    @State private var showingActivity = false
    @State private var confirmingDelete = false

    init(instants: [Instant], viewModel: CalendarViewModel, onDeleted: @escaping () -> Void) {
        self._instants = State(initialValue: instants)
        self.viewModel = viewModel
        self.onDeleted = onDeleted
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private var current: Instant? {
        guard instants.indices.contains(selectedIndex) else { return nil }
        return instants[selectedIndex]
    }

    var body: some View {
        NavigationStack {
            Group {
                if let current {
                    content(for: current)
                } else {
                    // Last instant of the day was just deleted — nothing
                    // left to page to, close the sheet.
                    Color.clear.onAppear {
                        dismiss()
                        onDeleted()
                    }
                }
            }
            .background(Theme.carbon)
            .navigationTitle(instants.count > 1 ? "\(selectedIndex + 1) of \(instants.count)" : "Instant")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                        .foregroundStyle(Theme.bone)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        confirmingDelete = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .disabled(current == nil)
                }
            }
            .sheet(isPresented: $showingActivity) {
                if let current { InstantActivitySheet(instant: current) }
            }
            .confirmationDialog(
                "Delete this instant?",
                isPresented: $confirmingDelete,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    guard let current else { return }
                    Task {
                        await viewModel.delete(current)
                        instants.remove(at: selectedIndex)
                        if selectedIndex >= instants.count {
                            selectedIndex = max(0, instants.count - 1)
                        }
                        if instants.isEmpty {
                            dismiss()
                            onDeleted()
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("It will be removed for you and your friends.")
            }
        }
    }

    @ViewBuilder
    private func content(for instant: Instant) -> some View {
        if instants.count > 1 {
            TabView(selection: $selectedIndex) {
                ForEach(Array(instants.enumerated()), id: \.element.id) { index, instant in
                    ScrollView {
                        detailBody(instant)
                            .padding(20)
                    }
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
        } else {
            ScrollView {
                detailBody(instant)
                    .padding(20)
            }
        }
    }

    private func detailBody(_ instant: Instant) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            SignedPhoto(instant: instant, viewModel: viewModel)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .bottom) { captionPill(instant) }
                .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))

            HStack {
                Spacer()
                Text(Self.dateFormatter.string(from: instant.createdAt))
                    .font(.caption)
                    .foregroundStyle(Theme.fog)
            }

            activityLine(instant)
        }
    }

    /// "Seen by N" plus a tally of reactions — tap for the full list.
    private func activityLine(_ instant: Instant) -> some View {
        let views = viewModel.viewCounts[instant.id] ?? 0
        let reactions = (viewModel.reactionSummaries[instant.id] ?? [:]).sorted { $0.value > $1.value }
        return Button {
            showingActivity = true
        } label: {
            HStack(spacing: 10) {
                Label(views == 1 ? "Seen by 1" : "Seen by \(views)", systemImage: "eye")
                    .labelStyle(.titleAndIcon)
                ForEach(reactions, id: \.key) { emoji, count in
                    Text("\(emoji) \(count)")
                }
                Spacer()
            }
            .font(.footnote)
            .foregroundStyle(Theme.fog)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    NavigationStack {
        CalendarView()
    }
}
