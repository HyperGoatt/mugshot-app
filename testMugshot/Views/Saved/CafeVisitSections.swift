import SwiftUI

/// The catalog query can include multiple IDs for the same storefront. A
/// synced visit retains its UUID, even if the local cafe ID differs.
struct CafeVisitHistory {
    let local: [Visit]
    let remote: [RemoteVisitSummary]

    init(local: [Visit], remote: [RemoteVisitSummary], viewerID: UUID?) {
        var seen = Set<UUID>()
        self.remote = remote.filter {
            $0.visit.userId == viewerID && $0.visit.isCompleteCafeSip && seen.insert($0.id).inserted
        }
        self.local = local.filter {
            $0.userId == viewerID && $0.context == .cafe && seen.insert($0.id).inserted
        }
    }

    var timeline: [FeedPostRoute] {
        // Decode each remote timestamp once when interleaving unsynced sips.
        let saved = local.map { ($0.createdAt, FeedPostRoute.local($0)) }
        let synced = remote.map { ($0.visit.createdAtDate, FeedPostRoute.remote($0)) }
        return (synced + saved).sorted { $0.0 > $1.0 }.map { $0.1 }
    }
}

/// Preserve the visible-visits query's most recent first ordering. These
/// categories only narrow rows the server already authorized for this viewer.
struct CafeSharedSips {
    private(set) var friends: [RemoteVisitSummary] = []
    private(set) var publicSips: [RemoteVisitSummary] = []

    init(remote: [RemoteVisitSummary], viewerID: UUID?, friendIDs: Set<UUID>) {
        guard let viewerID else { return }
        var seen = Set<UUID>()
        for summary in remote {
            let visit = summary.visit
            guard seen.insert(visit.id).inserted, visit.userId != viewerID, visit.isCompleteCafeSip,
                  let audience = VisitVisibility(v3DatabaseValue: visit.visibility),
                  audience != .private else { continue }
            if friendIDs.contains(visit.userId) {
                friends.append(summary)
            } else if audience == .everyone {
                publicSips.append(summary)
            }
        }
    }
}

private extension SupabaseVisitRow {
    var isCompleteCafeSip: Bool {
        uploadState == VisitUploadState.complete.rawValue && cafeId != nil &&
            (contextType == nil || contextType?.lowercased() == "cafe")
    }
}

struct CafeVisitSections: View {
    let local: [Visit]
    let remote: [RemoteVisitSummary]
    let viewerID: UUID?
    let friendIDs: Set<UUID>
    let dataManager: DataManager
    let openRemote: (RemoteVisitSummary) -> Void

    var body: some View {
        let history = CafeVisitHistory(local: local, remote: remote, viewerID: viewerID)
        let shared = CafeSharedSips(remote: remote, viewerID: viewerID, friendIDs: friendIDs)
        VStack(alignment: .leading, spacing: 22) {
            section("Your journal", rows: history.timeline)
            section("Friends here", rows: shared.friends.map(FeedPostRoute.remote))
            section("Public sips", rows: shared.publicSips.map(FeedPostRoute.remote))
        }
        .id(viewerID)
    }

    @ViewBuilder
    private func section(_ title: String, rows: [FeedPostRoute]) -> some View {
        if !rows.isEmpty {
            CafeSipGroup(title: title, rows: rows, dataManager: dataManager, openRemote: openRemote)
        }
    }
}

private struct CafeSipGroup: View {
    let title: String
    let rows: [FeedPostRoute]
    let dataManager: DataManager
    let openRemote: (RemoteVisitSummary) -> Void
    @State private var expanded = false
    private let previewCount = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            MugshotSectionTitle(title: title)
            ForEach(rows.prefix(expanded ? rows.count : previewCount)) { row in
                switch row {
                case .local(let visit):
                    VisitRow(visit: visit, dataManager: dataManager)
                case .remote(let visit):
                    RemoteCafeVisitRow(visit: visit) { openRemote(visit) }
                }
            }

            if rows.count > previewCount {
                Button {
                    expanded.toggle()
                } label: {
                    Label(
                        expanded ? "Show fewer" : "Show \(rows.count - previewCount) more",
                        systemImage: expanded ? "chevron.up" : "chevron.down"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color.mugshotMint.opacity(0.28), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityValue(title)
            }
        }
    }
}
