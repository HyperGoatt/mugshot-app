import SwiftUI

/// A tap confirms the exact owner, cover and audience the picker displayed.
enum SipCollageCoverCheck {
    static func matches(_ selected: JournalSip, current: JournalSip?, owner: UUID) -> Bool {
        guard let current, selected.id == current.id, selected.context == current.context,
              selected.drink == current.drink, selected.context != .cafe || selected.place == current.place
        else { return false }

        switch (selected, current) {
        case let (.local(previous, _), .local(latest, _)):
            return previous.userId == owner && latest.userId == owner
                && previous.visibility == latest.visibility
                && previous.posterImagePath != nil && previous.posterImagePath == latest.posterImagePath
        case let (.account(previous), .account(latest)):
            let before = previous.summary, after = latest.summary
            guard let audience = VisitVisibility(v3DatabaseValue: before.visit.visibility) else { return false }
            return before.visit.userId == owner && after.visit.userId == owner
                && after.visit.uploadState == VisitUploadState.complete.rawValue
                && VisitVisibility(v3DatabaseValue: after.visit.visibility) == audience
                && before.photoURLs.first != nil && before.photoURLs.first == after.photoURLs.first
        default: return false
        }
    }
}

/// Other covers enter the export only after an explicit selection from the
/// current owner's Journal. Resolve selected covers again before applying.
struct SipCollageSips: View {
    @Binding var draft: SipCollageDraft
    @EnvironmentObject private var auth: AppAuthModel
    @EnvironmentObject private var data: DataManager
    @Environment(\.dismiss) private var dismiss
    @State private var choices: [JournalSip] = []
    @State private var picks: [UUID] = []
    @State private var loading = true
    @State private var error: String?
    @State private var loadID = 0
    @State private var applyID: UUID?
    @State private var confirm = false

    private var owner: UUID? { auth.authenticatedUser?.id ?? data.appData.currentUser?.id }

    var body: some View {
        CollagePanel("Choose sips") {
            Text("Choose up to four posts. Your Story uses your selected cover and one cover from each additional sip.")
                .font(.subheadline).foregroundStyle(Color.roastBrown)
            VStack(spacing: 0) {
                row(draft.source.drink, draft.source.cafe, draft.source.visibility, 1) {
                    if let cover = draft.items.first, let image = cover.image {
                        GeometryReader { proxy in
                            let box = CGRect(origin: .zero, size: proxy.size)
                            let rect = cover.crop.imageRect(size: image.size, in: box)
                            Image(uiImage: image).resizable()
                                .frame(width: rect.width, height: rect.height)
                                .offset(x: rect.minX, y: rect.minY)
                        }
                    }
                }
                .background(Color.mugshotMint.opacity(0.22))
                ForEach(choices) { sip in
                    Divider()
                    let index = picks.firstIndex(of: sip.id)
                    Button {
                        if let index { picks.remove(at: index) }
                        else if picks.count < 3 { picks.append(sip.id) }
                    } label: {
                        row(sip.drink, sip.context == .cafe ? sip.place : sip.context.rawValue,
                            audience(sip), index.map { $0 + 2 }) {
                            JournalThumbnail(sip: sip)
                        }
                    }
                    .disabled(index == nil && picks.count >= 3)
                    .accessibilityAddTraits(index != nil ? .isSelected : [])
                }
            }
            .background(Color.white, in: RoundedRectangle(cornerRadius: 19))
            .clipShape(RoundedRectangle(cornerRadius: 19))
            if loading || applyID != nil {
                ProgressView().frame(maxWidth: .infinity)
            } else if let error {
                Text(error).font(.subheadline)
                Button("Try again") { loadID += 1 }
            } else if choices.isEmpty {
                Text("Other sips with photos will appear here.").font(.subheadline)
            }
            Text("This image can be shared beyond the original audience. Journal notes stay in Mugshot.")
                .font(.subheadline).foregroundStyle(Color.roastBrown)
        }
        .safeAreaInset(edge: .bottom) {
            CollageApply(title: picks.isEmpty ? "Use 1 sip" : "Use \(picks.count + 1) sips",
                         enabled: !loading && applyID == nil) {
                if choices.contains(where: { picks.contains($0.id) && audience($0) != .everyone }) {
                    confirm = true
                } else {
                    applyID = UUID()
                }
            }
        }
        .disabled(applyID != nil)
        .interactiveDismissDisabled(applyID != nil)
        .presentationDetents([.fraction(0.79), .large])
        .task(id: loadID) { await load() }
        .task(id: applyID) {
            if let id = applyID { await apply(id) }
        }
        .alert("Include restricted sips?", isPresented: $confirm) {
            Button("Cancel", role: .cancel) {}
            Button("Include sips") { applyID = UUID() }
        } message: {
            Text("Anyone receiving the image can keep it or reshare it outside Mugshot. Your posts keep their original audience.")
        }
    }

    private func row<Thumbnail: View>(_ drink: String, _ cafe: String, _ visibility: VisitVisibility,
                                      _ index: Int?, @ViewBuilder image: () -> Thumbnail) -> some View {
        HStack(spacing: 12) {
            Color.sandBeige.frame(width: 48, height: 53).overlay { image() }
                .clipShape(RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 2) {
                Text(drink).font(.body.weight(.semibold)).lineLimit(1)
                Text([cafe, visibility.rawValue].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(Color.roastBrown).lineLimit(1)
            }
            Spacer()
            Text(index.map { String($0) } ?? "").font(.caption.bold()).foregroundStyle(.white)
                .frame(width: 25, height: 25)
                .background(index == nil ? Color.white : Color.mugshotSageText, in: Circle())
                .overlay { Circle().stroke(Color.mugshotLine, lineWidth: 1) }
        }
        .padding(.horizontal, 15).padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func audience(_ sip: JournalSip) -> VisitVisibility {
        switch sip {
        case .account(let entry): VisitVisibility(v3DatabaseValue: entry.summary.visit.visibility) ?? .private
        case .local(let visit, _): visit.visibility
        }
    }

    private func load() async {
        loading = true
        error = nil
        defer { loading = false }
        guard let owner else { return }
        do {
            let entries: [JournalSip]
            if auth.authenticatedUser?.id == owner {
                let client = try SupabaseClientProvider.shared.client()
                let recents = try await VisitService(client: client).fetchRecentVisits(userId: owner, limit: 30)
                entries = recents.filter { $0.visit.userId == owner && !$0.photoURLs.isEmpty }
                    .map { .account(JournalEntryProjection(summary: $0, privateNote: nil, isBookmarked: false)) }
            } else {
                entries = data.appData.visits
                    .filter { $0.userId == owner && !$0.photos.isEmpty }
                    .sorted { $0.createdAt > $1.createdAt }
                    .prefix(30)
                    .map { .local($0, data.getCafe(id: $0.cafeId)) }
            }
            guard self.owner == owner, !Task.isCancelled else { return }
            choices = entries.filter { $0.id != draft.source.id }
            picks = draft.additional.map(\.id).filter { selected in choices.contains(where: { $0.id == selected }) }
        } catch {
            if !Task.isCancelled { self.error = "Couldn’t load your recent sips." }
        }
    }

    private func currentLocalSip(_ id: UUID) -> JournalSip? {
        guard auth.authenticatedUser == nil, let visit = data.getVisit(id: id) else { return nil }
        return .local(visit, data.getCafe(id: visit.cafeId))
    }

    private func refreshed(_ sip: JournalSip, owner: UUID) async -> JournalSip? {
        switch sip {
        case .local:
            return currentLocalSip(sip.id)
        case .account:
            guard auth.authenticatedUser?.id == owner,
                  let client = try? SupabaseClientProvider.shared.client(),
                  let summary = try? await VisitService(client: client)
                    .fetchOwnedVisitSummary(visitId: sip.id, userId: owner)
            else { return nil }
            return .account(JournalEntryProjection(summary: summary, privateNote: nil, isBookmarked: false))
        }
    }

    private func requireNewSelection(_ id: UUID) {
        // Closing the picker must not restore an older copy of a changed cover.
        draft.additional.removeAll { $0.id == id }
        picks = []
        choices = []
        error = "A sip changed or couldn’t be verified. Refresh the list and choose again."
    }

    private func apply(_ id: UUID) async {
        guard let owner else { applyID = nil; return }
        error = nil
        defer { applyID = nil }
        do {
            var result: [SipCollageSource] = []
            for picked in picks {
                guard let selected = choices.first(where: { $0.id == picked }), self.owner == owner else { return }
                let current = await refreshed(selected, owner: owner)
                guard self.owner == owner, !Task.isCancelled, id == applyID else { return }
                guard let sip = current, SipCollageCoverCheck.matches(selected, current: sip, owner: owner) else {
                    requireNewSelection(picked)
                    return
                }
                let image: UIImage
                let ratings: SipCardRatings
                switch sip {
                case .local(let visit, _):
                    guard auth.authenticatedUser == nil, visit.userId == owner,
                          let key = visit.posterImagePath ?? visit.photos.first,
                          let loaded = await PhotoCache.shared.image(forKey: key) else { throw URLError(.fileDoesNotExist) }
                    image = loaded
                    ratings = SipCardRatings(visit: visit, social: true)
                case .account(let entry):
                    guard auth.authenticatedUser?.id == owner, entry.summary.visit.userId == owner,
                          let path = entry.summary.photoURLs.first else { throw URLError(.noPermissionsToReadFile) }
                    image = try await ProtectedImageStore.shared.load(path, account: owner.uuidString, renew: true).image
                    // Only an actual legacy projection needs a second read. A
                    // failed projection must not expose the owner's private score.
                    var legacyScore: Double?
                    if sip.context == .cafe, let projection = entry.summary.v3FeedProjection,
                       projection.visitID == picked, projection.sipScore == nil,
                       let client = try? SupabaseClientProvider.shared.client(),
                       let detail = try? await V3VisitReflectionService(client: client).fetchVisible(visitID: picked),
                       detail.shareContextRating != false {
                        legacyScore = detail.contextScore
                    }
                    ratings = SipCardRatings(summary: entry.summary, cafeScore: legacyScore)
                }
                try Task.checkCancellation()
                result.append(SipCollageSource(
                    id: picked, visibility: audience(sip), context: sip.context, drink: sip.drink,
                    place: sip.place, sip: ratings.sip, cafe: ratings.cafe, photos: [image]
                ))
            }
            guard self.owner == owner, !Task.isCancelled, id == applyID else { return }
            // Local visits may have changed while a later photo was loading.
            if auth.authenticatedUser == nil {
                for selected in choices where picks.contains(selected.id) {
                    guard SipCollageCoverCheck.matches(selected, current: currentLocalSip(selected.id), owner: owner) else {
                        requireNewSelection(selected.id)
                        return
                    }
                }
            }
            draft.additional = result
            dismiss()
        } catch {
            if !Task.isCancelled { self.error = "Couldn’t load a selected photo. Try again or choose another sip." }
        }
    }
}
