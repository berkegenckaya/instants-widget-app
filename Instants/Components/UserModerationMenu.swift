import SwiftUI
import InstantsKit

/// "…" menu offering Report and Block for another user (and, when given,
/// the specific instant) — required for user-generated content by App
/// Review Guideline 1.2.
struct UserModerationMenu: View {
    let profile: Profile
    var instantID: UUID?
    var onBlocked: () -> Void = {}

    @State private var confirmingBlock = false
    @State private var notice: String?

    var body: some View {
        Menu {
            Menu {
                ForEach(ReportReason.allCases, id: \.self) { reason in
                    Button(reason.title) { report(reason) }
                }
            } label: {
                Label("Report", systemImage: "flag")
            }
            Button(role: .destructive) {
                confirmingBlock = true
            } label: {
                Label("Block \(profile.username)", systemImage: "nosign")
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(Theme.fog)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("More actions for \(profile.username)")
        .confirmationDialog(
            "Block \(profile.username)?",
            isPresented: $confirmingBlock,
            titleVisibility: .visible
        ) {
            Button("Block", role: .destructive) { block() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You'll stop seeing each other's instants and they won't be able to add you again. You can unblock them in Settings.")
        }
        .alert(
            notice ?? "",
            isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })
        ) {
            Button("OK", role: .cancel) {}
        }
    }

    private func report(_ reason: ReportReason) {
        Task {
            do {
                try await ModerationRepository.shared.report(userID: profile.id, instantID: instantID, reason: reason)
                notice = "Thanks — we'll review this report."
            } catch {
                notice = "Couldn't send the report. Try again."
            }
        }
    }

    private func block() {
        Task {
            do {
                try await ModerationRepository.shared.block(userID: profile.id)
                // Their photo must leave the widget now, not after the
                // next unrelated sync (up to 30 min).
                FriendInstantsSyncService.shared.syncInBackground()
                onBlocked()
            } catch {
                notice = "Couldn't block this user. Try again."
            }
        }
    }
}
