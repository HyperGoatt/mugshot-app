import SwiftUI

/// Resolve the visible sender's post through the canonical detail service.
/// An invitation alone never authorizes even a name, photo or cafe.
struct LinkedOrderActivity: View {
    let invitation: LinkedOrderInvitation
    let viewerID: UUID
    let open: (RemoteVisitSummary) -> Void
    @EnvironmentObject private var auth: AppAuthModel
    @ObservedObject private var links = LinkedOrderStore.shared
    @State private var source: RemoteVisitSummary?
    @State private var retry = 0
    @State private var unavailable = false

    private var current: Bool {
        auth.authenticatedUser?.id == viewerID &&
        links.invitations(for: viewerID).contains(invitation) &&
        invitation.recipientID == viewerID
    }

    var body: some View {
        if current {
            Group {
                if let source {
                    Button { if current { open(source) } } label: {
                        HStack(spacing: 12) {
                            MugshotAvatar(name: source.authorDisplayName, size: 42, imageURL: source.author?.avatarURL)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(source.authorDisplayName) invited you to link orders at \(source.locationTitle).")
                                    .font(.body).foregroundStyle(Color.espressoBrown)
                                Label("View invitation", systemImage: "link")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Color.roastBrown)
                        }
                        .padding(.vertical, 14)
                        .multilineTextAlignment(.leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("activity.linkedOrder")
                } else if unavailable {
                    Button("Couldn’t load invitation. Try again") { retry += 1 }
                        .frame(minHeight: 44)
                } else {
                    ProgressView("Loading invitation").padding()
                }
            }
            .task(id: retry) {
                unavailable = false
                do {
                    let service = VisitService(client: try SupabaseClientProvider.shared.client())
                    let detail = try await service.fetchVisitDetail(visitId: invitation.sourceVisitID, currentUserId: viewerID)
                    guard !Task.isCancelled, current else { return }
                    guard detail.summary.id == invitation.sourceVisitID,
                          detail.summary.visit.userId == invitation.senderID,
                          LinkedOrderEligibility.isShareable(detail.summary.visit)
                    else { unavailable = true; return }
                    source = detail.summary
                } catch {
                    if !Task.isCancelled { unavailable = true }
                }
            }
            Divider()
        }
    }
}
