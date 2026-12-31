import SwiftUI

struct SharedPostsView: View {
    let accountID: UUID
    let dataManager: DataManager

    @EnvironmentObject private var authModel: AppAuthModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var folder: SharedPost.Folder = .received
    @State private var list = SharedPostList()
    @State private var selectedVisit: UUID?

    private var current: Bool {
#if DEBUG
        if MugshotLaunchEnvironment.isUITesting { return true }
#endif
        return authModel.authenticatedUser?.id == accountID
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Shared posts", selection: $folder) {
                ForEach(SharedPost.Folder.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            if current {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(list.rows) { row in
                            if row.folder == folder, row.accountID == accountID {
                                Button { if current { selectedVisit = row.visitID } } label: {
                                    shareRow(row)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("shared.post.\(folder.rawValue)")
                                Divider()
                            }
                        }
                        footer
                    }
                    .padding(.horizontal, 18)
                }
                .id(folder)
                .refreshable { await load() }
            }
        }
        .background(Color.creamWhite)
        .navigationTitle("Shared")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $selectedVisit) { id in
            if current {
#if DEBUG
                if MugshotLaunchEnvironment.isUITesting {
                    Text(id.uuidString).accessibilityIdentifier("shared.preview.destination")
                } else {
                    destination(id)
                }
#else
                destination(id)
#endif
            }
        }
        .task(id: folder) { await load() }
        .onChange(of: current) { _, valid in
            if !valid { list = SharedPostList(); selectedVisit = nil }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && selectedVisit == nil { Task { await load() } }
        }
    }

    private func destination(_ id: UUID) -> some View {
        ActivityVisitDestination(visitID: id, currentUserID: accountID, routeSource: .activityBell, dataManager: dataManager)
    }

    private func shareRow(_ post: SharedPost) -> some View {
        let person = post.peerUsername.map { "@\($0)" } ?? "a friend"
        let title = post.drink ?? "Post unavailable"
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(post.folder == .received ? "From \(person)" : "To \(person)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
                Text(title).font(.system(.title3, design: .serif))
                if let author = post.authorUsername {
                    Text("By @\(author)").font(.subheadline).foregroundStyle(Color.roastBrown)
                }
                if let note = post.note?.remoteTrimmedNonEmpty {
                    Text(note).font(.body).padding(.vertical, 2)
                }
                if let date = post.date {
                    Text(date, style: .relative).font(.caption).foregroundStyle(Color.roastBrown)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Color.roastBrown)
        }
        .foregroundStyle(Color.espressoBrown)
        .padding(.vertical, 16)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var footer: some View {
        if list.loading {
            ProgressView("Loading shared posts…").padding(.top, 32)
        } else if list.failed {
            Text("Couldn’t load shared posts.").padding(.top, 30)
            Button("Try Again") { Task { await load(append: !list.rows.isEmpty) } }
                .frame(minHeight: 44)
        } else if list.rows.isEmpty {
            ContentUnavailableView(
                folder == .received ? "No posts received yet" : "No posts sent yet",
                systemImage: "paperplane",
                description: Text(folder == .received
                    ? "Posts friends send you in Mugshot will appear here."
                    : "Tap the paper plane on a friend’s post to send it to another friend who can see it.")
            )
            .padding(.top, 32)
        } else if list.hasMore {
            Button("Show older posts") { Task { await load(append: true) } }
                .frame(minHeight: 48)
        }
    }

    @MainActor
    private func load(append: Bool = false) async {
        guard current, !Task.isCancelled, !append || !list.loading else { return }
        let request = list.begin(account: accountID, folder: folder, append: append)
#if DEBUG
        if MugshotLaunchEnvironment.isUITesting {
            list.finish(request, page: fixture(request))
            return
        }
#endif
        do {
            let rows = try await ActivityService(client: SupabaseClientProvider.shared.client()).sharedPosts(request)
            guard !Task.isCancelled, current, request.folder == folder else { return }
            list.finish(request, page: rows)
        } catch {
            guard !Task.isCancelled, current, request.folder == folder else { return }
            list.finish(request, page: nil)
        }
    }

#if DEBUG
    private func fixture(_ request: SharedPostList.Request) -> [SharedPost] {
        let peer = UUID()
        let received = request.folder == .received
        let row = TrustedRecommendation(id: UUID(), senderID: received ? peer : accountID,
            recipientID: received ? accountID : peer, targetKind: .visit, targetCafeID: nil,
            targetVisitID: UUID(uuidString: "00000000-0000-4000-8000-00000000F065"),
            targetRecipeVersionID: nil, note: "Next Saturday?", status: "sent",
            createdAt: Date().ISO8601Format(), updatedAt: "")
        guard var share = SharedPost(row, account: accountID, folder: request.folder) else { return [] }
        share.peerUsername = received ? "jules" : "luis"
        share.authorUsername = "maya"
        share.drink = "Orange iced latte"
        return [share]
    }
#endif
}
