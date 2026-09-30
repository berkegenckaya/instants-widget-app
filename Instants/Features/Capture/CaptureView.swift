import SwiftUI
import InstantsKit

struct CaptureView: View {
    @State private var camera = CameraController()
    @State private var recents = RecentPhotosProvider()
    @State private var capturedImage: UIImage?
    /// The caption's text (typed, or generated — see `CaptionSheet`).
    @State private var caption = ""
    /// Which caption pill is on the photo; nil = no caption. See
    /// `CaptionStyle` — captions are stored structured and drawn natively
    /// everywhere, not baked into the photo like the emoji stickers.
    @State private var captionKind: CaptionKind?
    @State private var captionColor: CaptionColor = .dark
    @State private var captionRating: Int?
    @FocusState private var captionFocused: Bool
    @State private var focusCaptionAfterDismiss = false
    @State private var snap = StickerSnap()
    /// Instagram-Story-style emoji stickers — drag, pinch, twist (see
    /// `EmojiStickerView`), baked into the photo at send time by
    /// `StickerCompositor`. Separate from the caption, which is stored
    /// structured and drawn natively.
    @State private var placedStickers: [PlacedSticker] = []
    /// Non-nil while a sticker is actively being dragged — drives
    /// showing the delete ("X") target. See `EmojiStickerView`.
    @State private var draggingStickerID: UUID?
    @State private var showingCaptionSheet = false
    @State private var showingEmojiSheet = false
    /// Bridges "Emoji" being tapped inside `CaptionSheet` to opening
    /// `emojiSheet` right after — presenting a second `.sheet` while the
    /// first is still animating away is unreliable, so this defers it to
    /// the caption sheet's `onDismiss`.
    @State private var openEmojiSheetAfterDismiss = false
    @State private var isSending = false
    @State private var errorMessage: String?
    @State private var showSentConfirmation = false
    @State private var lastSent: Instant?
    @State private var undoTask: Task<Void, Never>?
    @State private var undoFailed = false

    // Audience control (see CLAUDE.md's Friend Groups changelog entry):
    // which group(s) this instant is shared to. Defaults to the "All
    // Friends" default group once groups load, so the common case (share
    // with everyone, today's old behavior) is zero extra taps.
    @State private var groups: [GroupWithMembers] = []
    @State private var selectedGroupIDs: Set<UUID> = []

    /// Count of friends with a current (last-2h) instant, shown as a
    /// small chip under the shutter (Locket-style "History" pill,
    /// repurposed) — tapping it jumps to the Friends/Instants grid,
    /// which is where that activity actually lives. Deliberately the
    /// same "friend has a non-nil instant" set as `FriendsView.
    /// postedItems`/`FriendInstantsSyncService.visibilityWindow` (2h) —
    /// this chip and the grid always agree on what counts as "active."
    @State private var activeFriendCount = 0

    @Environment(AppTabRouter.self) private var router

    var body: some View {
        ZStack {
            Theme.carbon.ignoresSafeArea()

            if let capturedImage {
                reviewOverlay(capturedImage)
            } else {
                captureLayout
            }

            if showSentConfirmation {
                sentConfirmation
            }

            if lastSent != nil, capturedImage == nil {
                undoPill
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { InboxButton() }
            ToolbarItem(placement: .topBarTrailing) { ProfileCornerButton() }
        }
        // No more hiding the nav bar/tab bar during review, and no
        // `.navigationBarBackButtonHidden` — both existed only because
        // the old review layout was full-bleed/immersive. Now that the
        // photo is a contained square like the live camera preview (see
        // `reviewOverlay`'s doc comment), review is just a normal screen
        // state, chrome included, same as every other screen in the app.
        // This also removes the exact mechanism suspected of causing the
        // 2026-09-28 bottom-edge overflow bug — simpler and (if that
        // suspicion was right) a real fix, not a workaround.
        .task {
            await camera.configureIfNeeded()
            camera.start()
            await recents.requestAccessAndLoad()
            await loadGroups()
            await loadActiveFriendCount()
        }
        .onDisappear { camera.stop() }
        .alert("Couldn't undo", isPresented: $undoFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your instant is still shared. Check your connection and tap Undo again, or delete it from Calendar.")
        }
        // This screen's own send (below) bumps InstantsChangeSignal, same
        // as ProfileView/FriendsView already watch — mostly relevant if
        // undo-send changes what counts as "active" locally. A *friend's*
        // new post only shows up here on the next `.task` (re-entering
        // this tab) or the widget's periodic sync — there's no live
        // push into this chip today, same limitation as everywhere else
        // pre-Phase-6.
        .onChange(of: InstantsChangeSignal.shared.version) {
            Task { await loadActiveFriendCount() }
        }
    }

    private func loadGroups() async {
        guard let fetched = try? await GroupRepository.shared.fetchMyGroupsWithMembers() else { return }
        groups = fetched
        if let defaultGroup = fetched.first(where: { $0.group.isDefault }) {
            selectedGroupIDs = [defaultGroup.id]
        }
    }

    /// Toggles `group` in/out of `selectedGroupIDs`, enforcing that "All
    /// Friends" and any custom group are never selected at the same
    /// time — see `groupPicker`'s doc comment for the bug this fixes.
    /// Deselecting the last-remaining selection is allowed here (`send()`
    /// already guards against sending with none selected); several
    /// *custom* groups can still be combined with each other freely.
    private func selectGroup(_ group: GroupWithMembers, isCurrentlySelected: Bool) {
        if isCurrentlySelected {
            selectedGroupIDs.remove(group.id)
            return
        }
        if group.group.isDefault {
            // Selecting "All Friends" supersedes any narrower choice —
            // combining it with a custom group would be redundant (it
            // already includes everyone) and is exactly the confusing
            // state this fix removes.
            selectedGroupIDs = [group.id]
        } else {
            // Selecting a custom group must never leave "All Friends"
            // silently still active underneath it.
            if let defaultGroup = groups.first(where: { $0.group.isDefault }) {
                selectedGroupIDs.remove(defaultGroup.id)
            }
            selectedGroupIDs.insert(group.id)
        }
    }

    private func loadActiveFriendCount() async {
        do {
            let items = try await FriendInstantsSyncService.shared.sync()
            activeFriendCount = items.filter { $0.instant != nil }.count
        } catch is CancellationError {
            // See FriendsFeedViewModel.load() — expected, not a real error.
        } catch {
            // Best-effort chip — leave the previous count rather than
            // surfacing a network error over the capture screen.
        }
    }

    /// Viewfinder + recents stack + shutter + active-friends badge as one
    /// group, vertically centered in the available space (equal `Spacer`s
    /// above and below) — was previously pinned to the top (viewfinder
    /// right under the nav bar) with a single `Spacer()` shoving
    /// everything else all the way to the bottom, which read as
    /// lopsided/unbalanced on a real device.
    private var captureLayout: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            VStack(spacing: 20) {
                Group {
                    if camera.isAvailable {
                        CameraPreviewView(session: camera.session)
                            .overlay(alignment: .topTrailing) { cameraControls }
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "camera.fill")
                                .font(.largeTitle)
                            Text("No camera here — the Simulator has none.\nPick a recent photo below instead.")
                                .font(.footnote)
                                .multilineTextAlignment(.center)
                        }
                        .foregroundStyle(Theme.fog)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.slate)
                    }
                }
                // Square, matching the review screen's photo and what the
                // widget actually renders — was previously whatever
                // rectangular space the VStack gave it, so what you framed
                // while shooting didn't match the square you got after
                // `.squareCropped()` ran on the result. Since
                // `CameraPreviewView`'s `AVCaptureVideoPreviewLayer` already
                // uses `.resizeAspectFill`, constraining this container to a
                // square is enough to make the live viewfinder itself
                // visually crop to square — no AVFoundation changes needed.
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                .padding(.horizontal, 20)

                if !recents.thumbnails.isEmpty {
                    RecentPhotosStack(photos: recents.thumbnails) { photo in
                        Task {
                            if let image = await recents.fullImage(for: photo.asset) {
                                capturedImage = await image.preparedForInstant()
                            }
                        }
                    }
                }

                if camera.isAvailable {
                    Button {
                        Task {
                            if let image = await camera.capturePhoto() {
                                capturedImage = await image.preparedForInstant()
                            }
                        }
                    } label: {
                        Circle()
                            .strokeBorder(Theme.flash, lineWidth: 4)
                            .frame(width: 76, height: 76)
                    }
                }

                if activeFriendCount > 0 {
                    activeFriendsBadge
                }
            }

            Spacer(minLength: 0)
        }
    }

    private var activeFriendsBadge: some View {
        Button {
            router.selection = .social
        } label: {
            HStack(spacing: 6) {
                Text("\(activeFriendCount)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.carbon)
                    .frame(minWidth: 18)
                    .padding(.vertical, 2)
                    .padding(.horizontal, 6)
                    .background(Theme.flash)
                    .clipShape(Capsule())
                Text(activeFriendCount == 1 ? "friend posted" : "friends posted")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.bone)
                Image(systemName: "chevron.up")
                    .font(.caption2)
                    .foregroundStyle(Theme.fog)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.slate)
            .clipShape(Capsule())
        }
    }

    /// Flash and front/back flip, overlaid on the live preview.
    private var cameraControls: some View {
        VStack(spacing: 10) {
            if camera.hasFlash {
                cameraControlButton(systemName: flashIcon, active: camera.flashMode != .off, label: "Flash") {
                    camera.cycleFlash()
                }
            }
            if camera.canFlip {
                cameraControlButton(systemName: "arrow.triangle.2.circlepath.camera", active: false, label: "Flip camera") {
                    camera.flip()
                }
            }
        }
        .padding(12)
    }

    private var flashIcon: String {
        switch camera.flashMode {
        case .off: "bolt.slash.fill"
        case .auto: "bolt.badge.automatic.fill"
        default: "bolt.fill"
        }
    }

    private func cameraControlButton(systemName: String, active: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17))
                .foregroundStyle(active ? Theme.flash : Theme.bone)
                .frame(width: 44, height: 44)
                .background(Theme.carbon.opacity(0.6))
                .clipShape(Circle())
        }
        .accessibilityLabel(label)
    }

    /// A few seconds to take back a just-sent instant. It's already live
    /// for friends who sync in that window — undo deletes it.
    private var undoPill: some View {
        HStack(spacing: 14) {
            Text("Sent")
                .foregroundStyle(Theme.bone)
            Button("Undo") { undoLastSend() }
                .fontWeight(.semibold)
                .foregroundStyle(Theme.flash)
        }
        .font(.subheadline)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Theme.slate)
        .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
        .clipShape(Capsule())
    }

    /// A failed undo used to be swallowed (`try?`) — the pill vanished,
    /// so the user believed the photo was taken back while friends could
    /// still see it. Now it says so and offers the pill again.
    private func undoLastSend() {
        guard let instant = lastSent else { return }
        undoTask?.cancel()
        withAnimation { lastSent = nil }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        Task {
            do {
                try await InstantRepository.shared.deleteInstant(instant)
                OwnPhotoCache.remove(instant.id)
            } catch {
                undoFailed = true
                withAnimation { lastSent = instant }
                undoTask = Task {
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    guard !Task.isCancelled else { return }
                    withAnimation { lastSent = nil }
                }
            }
        }
    }

    private var sentConfirmation: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 64))
            .foregroundStyle(Theme.flash)
            .transition(.scale.combined(with: .opacity))
    }

    /// Contained/centered, not full-bleed — deliberately mirrors
    /// `captureLayout`'s live-preview square (same aspect ratio the
    /// widget renders at) instead of the old full-screen photo +
    /// `.safeAreaInset` bottom bar. That full-bleed version is what
    /// caused a real, reproducible bottom-edge overflow bug (see the
    /// 2026-09-28 changelog entry — two blind attempts at patching the
    /// safe-area layering didn't fix it); a plain `VStack` that never
    /// opts out of the safe area in the first place has no such layering
    /// to get wrong, and `captureLayout` proves the pattern already
    /// works correctly on this exact screen.
    ///
    /// Wrapped in a `ScrollView`, not a bare `VStack` — a real bug found
    /// the same day this screen was rebuilt: with no scroll container,
    /// nothing pushed the caption `TextField` above the keyboard when it
    /// appeared, leaving it hidden behind it. A `ScrollView` gets
    /// SwiftUI's standard "focused text field scrolls into view" behavior
    /// for free.
    ///
    /// `image` arrives already square (`.squareCropped()`, applied at
    /// both capture entry points in `captureLayout`, which itself now
    /// shows a square live viewfinder — see that view's doc comment) —
    /// the `GeometryReader` here exists solely so `placedStickers`'
    /// normalized (0...1) positions can be converted to/from real point
    /// coordinates for dragging, and so those same normalized positions
    /// map correctly onto the actual image pixels in `StickerCompositor`.
    private func reviewOverlay(_ image: UIImage) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                GeometryReader { proxy in
                    let side = proxy.size.width
                    ZStack {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: side, height: side)

                        ForEach($placedStickers) { $sticker in
                            EmojiStickerView(
                                sticker: $sticker,
                                side: side,
                                deleteTargetCenter: deleteTargetCenter(side: side),
                                onBegin: { bringToFront(sticker.id) },
                                onDraggingChanged: { isDragging in
                                    draggingStickerID = isDragging ? sticker.id : nil
                                },
                                onSnapChanged: { snap = $0 },
                                onDelete: {
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    withAnimation(.snappy) {
                                        placedStickers.removeAll { $0.id == sticker.id }
                                    }
                                }
                            )
                        }

                        snapGuides(side: side)

                        captionOverlay(side: side)
                            .position(x: side / 2, y: side - 40)

                        if draggingStickerID != nil {
                            deleteTargetView
                                .position(deleteTargetCenter(side: side))
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                    .animation(.snappy, value: draggingStickerID)
                }
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.top, 12)

                reviewControls(image)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: $showingCaptionSheet, onDismiss: {
            if openEmojiSheetAfterDismiss {
                openEmojiSheetAfterDismiss = false
                showingEmojiSheet = true
            }
            if focusCaptionAfterDismiss {
                focusCaptionAfterDismiss = false
                captionFocused = true
            }
        }) {
            CaptionSheet(
                currentKind: captionKind,
                currentColor: captionColor,
                streak: bestActiveStreak,
                onPick: applyCaption,
                onEmoji: {
                    showingCaptionSheet = false
                    openEmojiSheetAfterDismiss = true
                },
                onRemove: {
                    clearCaption()
                    showingCaptionSheet = false
                }
            )
        }
        .sheet(isPresented: $showingEmojiSheet) { emojiSheet }
    }

    /// Fixed spot near the bottom-center of the (square) photo — shown
    /// only while a sticker is actively being dragged. Same coordinate
    /// space (`0...side`) `EmojiStickerView` uses for its own
    /// position math, so hit-testing "is the sticker close enough to
    /// delete" is a plain distance check with no conversion needed.
    private func deleteTargetCenter(side: CGFloat) -> CGPoint {
        CGPoint(x: side / 2, y: side - 100)
    }

    private var deleteTargetView: some View {
        Image(systemName: "xmark")
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(Theme.bone)
            .frame(width: 52, height: 52)
            .background(Color.red.opacity(0.85))
            .clipShape(Circle())
    }

    private func reviewControls(_ image: UIImage) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if !groups.isEmpty {
                groupPicker
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            HStack {
                iconButton(systemName: "arrow.counterclockwise", label: "Retake") {
                    capturedImage = nil
                    clearCaption()
                    placedStickers = []
                    errorMessage = nil
                }

                iconButton(systemName: "textformat", label: "Captions") {
                    captionFocused = false
                    showingCaptionSheet = true
                }

                iconButton(systemName: "face.smiling", label: "Add emoji") {
                    captionFocused = false
                    showingEmojiSheet = true
                }

                Spacer()

                Button {
                    Task { await send(image) }
                } label: {
                    Group {
                        if isSending {
                            ProgressView().tint(Theme.carbon)
                        } else {
                            Image(systemName: "paperplane.fill")
                        }
                    }
                    .frame(width: 52, height: 52)
                }
                .foregroundStyle(Theme.carbon)
                .background(Theme.flash)
                .clipShape(Circle())
                .disabled(isSending || selectedGroupIDs.isEmpty)
                .accessibilityLabel("Send")
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    private func iconButton(systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18))
                .foregroundStyle(Theme.bone)
                .frame(width: 52, height: 52)
                .background(Theme.slate)
                .clipShape(Circle())
        }
        .accessibilityLabel(label)
    }

    // MARK: - Caption & stickers

    private static let emojiOptions = [
        "😂", "❤️", "🔥", "😍", "👀", "🎉", "💯", "😭", "🥳", "✨",
        "🙌", "😅", "🫶", "🥲", "👍", "🎊", "🤝", "👑", "🌟", "😮"
    ]

    /// The highest current streak among the *selected* groups, if any is
    /// actually active — reuses `groups` (already loaded by
    /// `loadGroups()` for the picker below) rather than a separate fetch.
    private var bestActiveStreak: Int {
        groups
            .filter { selectedGroupIDs.contains($0.id) }
            .map { $0.streak.currentStreak }
            .max() ?? 0
    }

    /// What gets posted, or nil for no caption.
    private var composedCaptionStyle: CaptionStyle? {
        guard let captionKind else { return nil }
        return CaptionStyle(
            kindRaw: captionKind.rawValue,
            colorRaw: captionColor.rawValue,
            rating: captionRating,
            text: caption
        )
    }

    /// The caption pill sitting on the photo, Locket-style. Text and
    /// review captions are edited right there (the pill is the text
    /// field); generated ones reopen the sheet on tap; with no caption, a
    /// faint "Add a message" pill starts a text caption.
    @ViewBuilder
    private func captionOverlay(side: CGFloat) -> some View {
        if let captionKind {
            let style = CaptionStyle(kind: captionKind, color: captionColor, rating: captionRating, text: caption)
            if style.isEditableText {
                CaptionPill(
                    editing: style,
                    text: $caption,
                    prompt: captionKind == .review ? "Add a review" : "Add a message",
                    focus: $captionFocused,
                    onRate: { captionRating = $0 }
                )
                .frame(maxWidth: side - 40)
                .onChange(of: caption) { _, newValue in
                    // Limited in Unicode scalars (what the server counts),
                    // not characters — see `Instant.clampedCaption`.
                    let clamped = Instant.clampedCaption(newValue)
                    if clamped != newValue { caption = clamped }
                }
            } else {
                Button { showingCaptionSheet = true } label: {
                    CaptionPill(style: style)
                }
                .buttonStyle(.plain)
            }
        } else {
            Button {
                captionKind = .text
                captionFocused = true
            } label: {
                Text("Add a message")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.bone.opacity(0.8))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Theme.carbon.opacity(0.55), in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    /// Instagram-style center guides while a sticker sits on them.
    @ViewBuilder
    private func snapGuides(side: CGFloat) -> some View {
        if draggingStickerID != nil {
            if snap.vertical {
                Rectangle().fill(Theme.bone.opacity(0.7)).frame(width: 1, height: side)
                    .position(x: side / 2, y: side / 2)
            }
            if snap.horizontal {
                Rectangle().fill(Theme.bone.opacity(0.7)).frame(width: side, height: 1)
                    .position(x: side / 2, y: side / 2)
            }
        }
    }

    private func applyCaption(_ pick: CaptionPick) {
        let wasTyped = captionKind.map { CaptionStyle(kind: $0, text: "").isEditableText } ?? false
        let isTyped = CaptionStyle(kind: pick.kind, text: "").isEditableText
        if isTyped {
            // Switching between Text/Review/colors keeps what was typed;
            // coming from a generated caption starts empty.
            if !wasTyped { caption = "" }
            if let color = pick.color { captionColor = color }
            if pick.kind != .review { captionRating = nil }
            focusCaptionAfterDismiss = true
        } else {
            caption = pick.text ?? pick.kind.presetText ?? ""
            captionRating = nil
        }
        captionKind = pick.kind
        showingCaptionSheet = false
    }

    private func clearCaption() {
        captionKind = nil
        caption = ""
        captionRating = nil
        captionColor = .dark
        captionFocused = false
    }

    private func bringToFront(_ id: UUID) {
        guard let index = placedStickers.firstIndex(where: { $0.id == id }), index != placedStickers.count - 1 else { return }
        placedStickers.append(placedStickers.remove(at: index))
    }

    private var emojiSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add an emoji")
                .font(.headline)
                .foregroundStyle(Theme.bone)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                ForEach(Self.emojiOptions, id: \.self) { emoji in
                    Button {
                        addEmoji(emoji)
                        showingEmojiSheet = false
                    } label: {
                        Text(emoji)
                            .font(.system(size: 28))
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(Theme.slate)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                    }
                    .buttonStyle(.plain)
                }
            }

            Text("Drag to move · pinch to resize · twist to rotate · drag onto ✕ to remove")
                .font(.footnote)
                .foregroundStyle(Theme.fog)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .presentationDetents([.height(360)])
        .presentationBackground(Theme.carbon)
    }

    /// New emoji land near the center, slightly staggered so several added
    /// in a row don't stack into one blob.
    private func addEmoji(_ emoji: String) {
        let offset = CGFloat(placedStickers.count % 4) * 0.06
        let position = CGPoint(x: 0.42 + offset, y: 0.38 + offset)
        withAnimation(.snappy) {
            placedStickers.append(PlacedSticker(emoji: emoji, position: position))
        }
    }

    /// Which group(s) receive this instant — this is the audience-
    /// control step (see CLAUDE.md's Friend Groups changelog entry).
    /// Defaults to the "All Friends" default group pre-selected in
    /// `loadGroups()`, so sharing with everyone (the old behavior) is
    /// zero extra taps; picking a specific group instead is what enables
    /// the new per-send audience control.
    ///
    /// **Selecting is mutually exclusive between "All Friends" and any
    /// custom group** — see `selectGroup(_:)`. Real bug found via user
    /// testing: chips used to be plain independent toggles, and "All
    /// Friends" stayed pre-selected/highlighted when a custom group was
    /// also tapped, so a post meant for just that narrower group quietly
    /// went to everyone too — the UI never made it obvious "All Friends"
    /// was still active underneath. Tapping a custom group now always
    /// clears the default group (and vice versa); several custom groups
    /// can still be combined with each other.
    ///
    /// Each chip shows a small member-avatar stack (same visual language
    /// as `ProfileView`'s widget cards) instead of plain text — closer
    /// to the circular-avatar audience picker in the reference
    /// screenshots, without actually switching the underlying model from
    /// group-based to per-friend sharing (a real architecture change
    /// this round deliberately didn't take on).
    private var groupPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(groups) { group in
                    let isSelected = selectedGroupIDs.contains(group.id)
                    Button {
                        selectGroup(group, isCurrentlySelected: isSelected)
                    } label: {
                        HStack(spacing: 6) {
                            HStack(spacing: -6) {
                                ForEach(group.members.prefix(2)) { member in
                                    AvatarView(profile: member, size: 20)
                                        .overlay(Circle().stroke(isSelected ? Theme.bone : Theme.slate, lineWidth: 1.5))
                                }
                                if group.members.isEmpty {
                                    Image(systemName: "person.2.fill")
                                        .font(.caption2)
                                }
                            }
                            Text(group.group.name)
                                .font(.footnote.weight(.semibold))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                    }
                    .foregroundStyle(isSelected ? Theme.carbon : Theme.bone)
                    .background(isSelected ? Theme.bone : Theme.slate.opacity(0.9))
                    .overlay(
                        Capsule().stroke(Theme.line, lineWidth: isSelected ? 0 : 1)
                    )
                    .clipShape(Capsule())
                }
            }
        }
    }

    private func send(_ image: UIImage) async {
        errorMessage = nil
        isSending = true
        defer { isSending = false }
        let stickered = StickerCompositor.composite(placedStickers, onto: image)
        let captionStyle = composedCaptionStyle
        // The camera captures at the device's full sensor resolution
        // (AVCapturePhotoSettings() with no override) — on a modern
        // iPhone that's a 15-25MB JPEG even at 0.85 quality, for a photo
        // that only ever renders in a small widget tile or a Profile
        // history thumbnail. Uploading that over a slow connection looks
        // exactly like a hang (no error, no progress, just a spinner
        // that never finishes) — downscale before compressing so a send
        // actually completes in a reasonable time.
        // `image` already arrives capped at `InstantImageSpec.maxDimension`
        // (see `preparedForInstant()`); `resized` here is a no-op safety
        // net for any future entry point that skips that step.
        guard let data = stickered.resized(maxDimension: InstantImageSpec.maxDimension).jpegData(compressionQuality: 0.8) else {
            errorMessage = "Couldn't prepare that photo — try again."
            return
        }
        guard !selectedGroupIDs.isEmpty else {
            errorMessage = "Pick at least one group to share with."
            return
        }
        do {
            let sent = try await InstantRepository.shared.postInstant(
                imageData: data,
                caption: captionStyle?.text,
                captionStyle: captionStyle,
                groupIDs: Array(selectedGroupIDs)
            )
            // The Calendar tab shows this exact photo next — seed its disk
            // cache with the bytes just uploaded instead of downloading
            // them back.
            OwnPhotoCache.store(data, for: sent.id)
            // One small, deliberately minimal moment of delight — see
            // CLAUDE.md's "Design" principle of spending boldness in one
            // place: a single icon, one haptic, no multi-stage animation.
            // Flash is normally reserved for the capture/record moment;
            // sending *is* that moment, so it's the one other place it
            // belongs.
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            withAnimation(.easeOut(duration: 0.2)) { showSentConfirmation = true }
            try? await Task.sleep(nanoseconds: 450_000_000)
            withAnimation(.easeIn(duration: 0.2)) { showSentConfirmation = false }
            // CaptureView is a tab root (its own NavigationStack's root,
            // not pushed or presented) — `dismiss()` is a no-op there,
            // which used to leave this screen sitting on the just-sent
            // photo with no visible sign anything happened. Resetting
            // state directly is what actually returns to the live
            // camera/recents layout on success.
            capturedImage = nil
            clearCaption()
            placedStickers = []
            if let defaultGroup = groups.first(where: { $0.group.isDefault }) {
                selectedGroupIDs = [defaultGroup.id]
            }
            undoTask?.cancel()
            withAnimation { lastSent = sent }
            undoTask = Task {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled else { return }
                withAnimation { lastSent = nil }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    NavigationStack {
        CaptureView()
    }
}
