import Foundation

/// A recommendation names a visit. It never grants access to the visit.
struct SharedPost: Identifiable, Equatable {
    enum Folder: String, CaseIterable {
        case received = "Received"
        case sent = "Sent"
    }

    let id: UUID
    let accountID: UUID
    let folder: Folder
    let peerID: UUID
    let visitID: UUID
    let note: String?
    let date: Date?
    var peerUsername: String?
    var authorUsername: String?
    var drink: String?

    init?(_ row: TrustedRecommendation, account: UUID, folder: Folder) {
        guard row.targetKind == .visit, let visit = row.targetVisitID,
              row.senderID != row.recipientID else { return nil }
        switch folder {
        case .received:
            guard row.recipientID == account, row.status != "dismissed" else { return nil }
            peerID = row.senderID
        case .sent:
            guard row.senderID == account else { return nil }
            peerID = row.recipientID
        }
        id = row.id
        accountID = account
        self.folder = folder
        visitID = visit
        note = row.note
        date = (try? Date(row.createdAt, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(row.createdAt, strategy: .iso8601))
    }

    static func confirms(_ row: TrustedRecommendation, sender: UUID, recipient: UUID, visit: UUID) -> Bool {
        guard let receipt = SharedPost(row, account: sender, folder: .sent) else { return false }
        return receipt.peerID == recipient && receipt.visitID == visit
    }
}

/// Keep one transient page stack for the active account and folder. An older
/// response cannot repopulate the list after a switch or pull to refresh.
struct SharedPostList {
    static let pageSize = 24
    struct Request: Equatable {
        let id = UUID()
        let account: UUID
        let folder: SharedPost.Folder
        let offset: Int
    }

    private var request: Request?
    private var offset = 0
    private(set) var rows: [SharedPost] = []
    private(set) var loading = false
    private(set) var failed = false
    private(set) var hasMore = false

    mutating func begin(account: UUID, folder: SharedPost.Folder, append: Bool = false) -> Request {
        if !append || request?.account != account || request?.folder != folder {
            rows = []
            offset = 0
            hasMore = false
        }
        let next = Request(account: account, folder: folder, offset: offset)
        request = next
        loading = true
        failed = false
        return next
    }

    mutating func finish(_ incoming: Request, page: [SharedPost]?) {
        guard request == incoming, loading else { return }
        loading = false
        guard let page else { failed = true; return }
        var seen = Set(rows.map(\.id))
        let batch = page.prefix(Self.pageSize)
        for share in batch where share.accountID == incoming.account && share.folder == incoming.folder {
            if seen.insert(share.id).inserted { rows.append(share) }
        }
        hasMore = page.count > Self.pageSize
        offset += batch.count
    }
}
