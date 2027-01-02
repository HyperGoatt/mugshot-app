import SwiftUI
import UIKit

struct SavedCafeComfortableCard: View {
    let cafe: Cafe
    @ObservedObject var dataManager: DataManager
    let communityImageURL: String?
    let isSyncing: Bool
    let onOpen: () -> Void
    let onFavorite: () -> Void
    let onWantToTry: () -> Void
    let onLogSip: () -> Void
    let onLists: () -> Void
    let onShowMap: () -> Void
    var fullWidthActions = false

    @State private var showingCover = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var visits: [Visit] { dataManager.getVisitsForCafe(cafe.id).filter { $0.context == .cafe } }
    private var visitCount: Int { max(cafe.visitCount, visits.count) }
    private var personalScore: Double? {
        let score = SavedCafeEntry.personalScore(cafe, visits: visits)
        return score > 0 ? score : nil
    }

    var body: some View {
        Group {
            if fullWidthActions || dynamicTypeSize >= .xLarge {
                VStack(alignment: .leading, spacing: 8) {
                    openDetails(includingPhoto: true)
                    actions
                }
            } else {
                HStack(spacing: 12) {
                    Button(action: onOpen) { photo }
                        .buttonStyle(.plain)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        openDetails(includingPhoto: false)
                        actions
                    }
                }
            }
        }
        .padding(10)
        .sipReviewCard(radius: 20)
        .sheet(isPresented: $showingCover) {
            PrivateCoverPicker(cafe: cafe, photo: CafePhotoSelection.mostRecentLocalPosterPath(
                in: dataManager.getVisitsForCafe(cafe.id)) ?? communityImageURL)
        }
    }

    private var photo: some View {
        SavedCafeImage(
            cafe: cafe,
            dataManager: dataManager,
            communityImageURL: communityImageURL,
            size: 92, height: 112
        )
    }

    private func openDetails(includingPhoto: Bool) -> some View {
        Button(action: onOpen) {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                if includingPhoto { photo }
                identity.frame(maxWidth: .infinity, alignment: .leading)
            }
            .multilineTextAlignment(.leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("saved.cafe.card.\(cafe.id.uuidString)")
        .accessibilityLabel(cafeAccessibilityLabel)
        .accessibilityHint("Opens cafe details")
    }

    private var actions: some View {
        let stacked = dynamicTypeSize >= .xxLarge
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            Button(action: onLogSip) {
                Label("Log a Sip", systemImage: "plus.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("saved.cafe.logSip.\(cafe.id.uuidString)")
            .accessibilityHint("Starts a sip with this cafe selected")

            if stacked {
                fullWidthStateButton(
                    label: cafe.isFavorite ? "Favorited" : "Favorite",
                    systemImage: cafe.isFavorite ? "heart.fill" : "heart",
                    isSelected: cafe.isFavorite,
                    action: onFavorite
                )
                .accessibilityIdentifier("saved.cafe.favorite.\(cafe.id.uuidString)")
                fullWidthStateButton(
                    label: cafe.wantToTry ? "Want to Try selected" : "Want to Try",
                    systemImage: cafe.wantToTry ? "bookmark.fill" : "bookmark",
                    isSelected: cafe.wantToTry,
                    action: onWantToTry
                )
                .accessibilityIdentifier("saved.cafe.wantToTry.\(cafe.id.uuidString)")
            } else {
                Spacer(minLength: 0)
                savedStateButton(
                    label: cafe.isFavorite ? "Favorited" : "Favorite",
                    systemImage: cafe.isFavorite ? "heart.fill" : "heart",
                    isSelected: cafe.isFavorite,
                    action: onFavorite
                )
                .accessibilityIdentifier("saved.cafe.favorite.\(cafe.id.uuidString)")
                savedStateButton(
                    label: cafe.wantToTry ? "Saved to try" : "Want to Try",
                    systemImage: cafe.wantToTry ? "bookmark.fill" : "bookmark",
                    isSelected: cafe.wantToTry,
                    action: onWantToTry
                )
                .accessibilityIdentifier("saved.cafe.wantToTry.\(cafe.id.uuidString)")
            }
            cafeOverflowMenu(
                cafe: cafe,
                onLogSip: onLogSip,
                onLists: onLists,
                onShowMap: onShowMap,
                onCover: { showingCover = true }, showsLabel: stacked
            )
        }
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(cafe.consumerDisplayName)
                .mugshotDisplay(size: 21)
                .foregroundColor(.espressoBrown)
                .fixedSize(horizontal: false, vertical: true)

            if let locationLabel {
                Text(locationLabel)
                    .font(.subheadline)
                    .foregroundColor(.secondaryText)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(personalSignal)
                .font(.footnote.weight(.semibold))
                .foregroundColor(.mugshotSageText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var locationLabel: String? {
        cafe.address.remoteTrimmedNonEmpty ?? cafe.consumerPlaceCategory
    }

    private var personalSignal: String {
        if let personalScore {
            return "Sip average \(String(format: "%.1f", personalScore)) · \(visitCount) \(visitCount == 1 ? "sip" : "sips")"
        }
        return visitCount > 0
            ? "\(visitCount) \(visitCount == 1 ? "sip" : "sips")"
            : "No sips yet"
    }

    private var membershipReasons: [String] {
        var values: [String] = []
        if cafe.isFavorite { values.append("Favorite") }
        if cafe.wantToTry { values.append("Want to Try") }
        if visitCount > 0 { values.append("Visited") }
        return values
    }

    private var cafeAccessibilityLabel: String {
        [cafe.consumerDisplayName, locationLabel, personalSignal, membershipReasons.joined(separator: ", ")]
            .compactMap { $0?.remoteTrimmedNonEmpty }
            .joined(separator: ", ")
    }

    private func savedStateButton(
        label: String,
        systemImage: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(isSelected ? .mugshotSageText : .espressoBrown)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isSyncing)
        .accessibilityLabel(label)
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func fullWidthStateButton(
        label: String,
        systemImage: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(label, systemImage: systemImage)
                .font(.body.weight(.semibold))
                .foregroundColor(isSelected ? .mugshotSageText : .espressoBrown)
                .frame(maxWidth: .infinity, minHeight: dynamicTypeSize.isAccessibilitySize ? 72 : 48, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isSyncing)
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct SavedCafeCompactRow: View {
    @State private var showingCover = false
    let cafe: Cafe
    @ObservedObject var dataManager: DataManager
    let communityImageURL: String?
    let isSyncing: Bool
    let onOpen: () -> Void
    let onFavorite: () -> Void
    let onWantToTry: () -> Void
    let onLogSip: () -> Void
    let onLists: () -> Void
    let onShowMap: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Button(action: onOpen) {
                HStack(spacing: 10) {
                    SavedCafeImage(
                        cafe: cafe,
                        dataManager: dataManager,
                        communityImageURL: communityImageURL,
                        size: 52
                    )
                    VStack(alignment: .leading, spacing: 4) {
                        Text(cafe.consumerDisplayName)
                            .mugshotDisplay(size: 18)
                            .foregroundColor(.espressoBrown)
                            .fixedSize(horizontal: false, vertical: true)
                        if let place = cafe.address.remoteTrimmedNonEmpty ?? cafe.consumerPlaceCategory {
                            Text(place)
                                .font(.caption)
                                .foregroundColor(.secondaryText)
                                .lineLimit(1)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(compactAccessibilityLabel)
            .accessibilityHint("Opens cafe details")

            Spacer(minLength: 2)
            compactStateButton(
                systemImage: cafe.isFavorite ? "heart.fill" : "heart",
                selected: cafe.isFavorite,
                label: cafe.isFavorite ? "Favorited" : "Favorite",
                action: onFavorite
            )
            .accessibilityIdentifier("saved.cafe.favorite.\(cafe.id.uuidString)")
            compactStateButton(
                systemImage: cafe.wantToTry ? "bookmark.fill" : "bookmark",
                selected: cafe.wantToTry,
                label: cafe.wantToTry ? "Saved to try" : "Want to Try",
                action: onWantToTry
            )
            .accessibilityIdentifier("saved.cafe.wantToTry.\(cafe.id.uuidString)")
            cafeOverflowMenu(cafe: cafe, onLogSip: onLogSip, onLists: onLists, onShowMap: onShowMap, onCover: { showingCover = true })
        }
        .padding(8)
        .sipReviewCard(radius: 17)
        .sheet(isPresented: $showingCover) {
            PrivateCoverPicker(cafe: cafe, photo: CafePhotoSelection.mostRecentLocalPosterPath(
                in: dataManager.getVisitsForCafe(cafe.id)) ?? communityImageURL)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("saved.cafe.row.\(cafe.id.uuidString)")
    }

    private var compactMetadata: String {
        let count = max(cafe.visitCount, dataManager.getVisitsForCafe(cafe.id).count(where: { $0.context == .cafe }))
        let state = [cafe.isFavorite ? "Favorite" : nil, cafe.wantToTry ? "Want to Try" : nil, count > 0 ? "Visited" : nil]
            .compactMap { $0 }
            .joined(separator: " · ")
        return [cafe.address.remoteTrimmedNonEmpty, state.remoteTrimmedNonEmpty]
            .compactMap { $0 }
            .joined(separator: "\n")
    }

    private var compactAccessibilityLabel: String {
        [cafe.consumerDisplayName, compactMetadata.remoteTrimmedNonEmpty]
            .compactMap { $0 }
            .joined(separator: ", ")
    }

    private func compactStateButton(systemImage: String, selected: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(selected ? .mugshotSageText : .espressoBrown)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
        .disabled(isSyncing)
        .accessibilityLabel(label)
        .accessibilityValue(selected ? "Selected" : "Not selected")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SavedCafeImage: View {
    let cafe: Cafe
    @ObservedObject var dataManager: DataManager
    let communityImageURL: String?
    let size: CGFloat
    var height: CGFloat? = nil

    private var imagePath: String? {
        CafePhotoSelection.mostRecentLocalPosterPath(
            in: dataManager.getVisitsForCafe(cafe.id)
        )
    }

    private var resolvedCommunityImageURL: String? {
        communityImageURL?.remoteTrimmedNonEmpty
    }

    private var scene: MugsyScene {
        MugsySceneResolver.cafePhoto(
            stableID: cafe.id.uuidString,
            origin: .library,
            isFavorite: cafe.isFavorite,
            wantToTry: cafe.wantToTry,
            hasVisited: max(cafe.visitCount, dataManager.getVisitsForCafe(cafe.id).count(where: { $0.context == .cafe })) > 0
        )
    }

    var body: some View {
        PrivateCoverFace(store: .shared, target: .cafe(cafe.id),
                         hasPhoto: imagePath != nil || resolvedCommunityImageURL != nil) {
            if let imagePath {
                PhotoImageView(photoPath: imagePath)
                    .environment(\.mugshotImageSizeReporter, nil)
            } else if let communityImageURL = resolvedCommunityImageURL {
                RemotePhotoImageView(
                    urlString: communityImageURL,
                    placeholderSystemName: "photo",
                    contentMode: .fill
                )
            }
        } empty: {
            MugsyPhotoPlaceholderView(
                scene: scene,
                style: size >= 90 ? .card : .thumbnail,
                photoDescription: "No cafe photo yet"
            )
        }
        .frame(width: size, height: height ?? size)
        .background(Color.sandBeige.opacity(0.72))
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: size >= 90 ? 16 : 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: size >= 90 ? 16 : 12).stroke(Color.mugshotLine))
        .accessibilityLabel("Cafe cover")
    }
}

struct SavedCafeCardPlaceholder: View {
    let density: SavedCafeDensity
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let card = density == .cards || textSize.isAccessibilitySize
        let size: CGFloat = card ? 92 : 52
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        layout {
            RoundedRectangle(cornerRadius: card ? 16 : 12)
                .frame(width: size, height: card ? 112 : size)
            VStack(alignment: .leading, spacing: 9) {
                Capsule().frame(maxWidth: 176).frame(height: 18)
                Capsule().frame(maxWidth: 132).frame(height: 13)
                if card {
                    Capsule().frame(maxWidth: 96).frame(height: 13)
                    Capsule().frame(width: 84, height: 14).frame(height: 40)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(card ? 10 : 8)
        .sipReviewCard(radius: card ? 20 : 17)
        .foregroundStyle(Color.sandBeige)
        .redacted(reason: .placeholder)
    }
}

@ViewBuilder
private func cafeOverflowMenu(
    cafe: Cafe,
    onLogSip: @escaping () -> Void,
    onLists: @escaping () -> Void,
    onShowMap: @escaping () -> Void,
    onCover: @escaping () -> Void,
    showsLabel: Bool = false
) -> some View {
    Menu {
        Button(action: onLogSip) {
            Label("Log a Sip", systemImage: "plus.circle")
        }
        Button(action: onCover) {
            Label("Cover photo", systemImage: "photo")
        }
        Button(action: onLists) {
            Label("Lists", systemImage: "rectangle.stack")
        }
        Button(action: onShowMap) {
            Label("Show on Map", systemImage: "map")
        }
        Button {
            openCafeDirections(cafe)
        } label: {
            Label("Directions", systemImage: "location.north")
        }
        .disabled(cafe.location == nil)
        ShareLink(item: shareText(for: cafe)) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
    } label: {
        Group {
            if showsLabel {
                Label("More actions", systemImage: "ellipsis")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                    .contentShape(Rectangle())
            } else {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .bold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
        }
        .foregroundColor(.roastBrown)
    }
    .accessibilityLabel("More actions for \(cafe.consumerDisplayName)")
}

private func openCafeDirections(_ cafe: Cafe) {
    guard let location = cafe.location else { return }
    if let mapItemURL = cafe.mapItemURL, let url = URL(string: mapItemURL) {
        UIApplication.shared.open(url)
        return
    }
    let name = cafe.consumerDisplayName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "Cafe"
    if let url = URL(string: "https://maps.apple.com/?ll=\(location.latitude),\(location.longitude)&q=\(name)") {
        UIApplication.shared.open(url)
    }
}

private func shareText(for cafe: Cafe) -> String {
    [cafe.consumerDisplayName, cafe.address.remoteTrimmedNonEmpty]
        .compactMap { $0 }
        .joined(separator: " — ")
}

struct CafeListMembershipSheet: View {
    let cafe: Cafe
    @ObservedObject var dataManager: DataManager
    var onAuthenticationRequired: ((_ title: String, _ message: String) -> Void)? = nil

    @EnvironmentObject private var authModel: AppAuthModel
    @Environment(\.dismiss) private var dismiss
    @State private var rows: [CafeListMembershipRow] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var workingListID: UUID?

    var body: some View {
        NavigationStack {
            Group {
                if isLoading, rows.isEmpty {
                    MugshotLoadingState(layout: .collection, count: 4, label: "Loading your cafe lists")
                        .padding(16)
                } else if let errorMessage, rows.isEmpty {
                    ScrollView {
                        MugshotRecoveryCard(
                            title: "Cafe lists need another try",
                            message: errorMessage,
                            actionTitle: "Retry"
                        ) {
                            Task { await load() }
                        }
                        .padding(16)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                } else if rows.isEmpty {
                    ScrollView {
                        VStack(spacing: 14) {
                            MugsyModelView(configuration: MugsySceneFamily.happyBuilder.configuration)
                                .frame(width: 124, height: 124)
                            Text("No cafe lists yet")
                                .mugshotDisplay(size: 24)
                            Text("Create a list in Saved, then return here to add this cafe.")
                                .font(.body)
                                .foregroundStyle(Color.roastBrown)
                        }
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(28)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                } else {
                    List {
                        Section {
                            ForEach(rows) { row in
                                CafeListMembershipRowView(
                                    row: row,
                                    isWorking: workingListID == row.id
                                ) {
                                    Task { await toggle(row) }
                                }
                            }
                        } header: {
                            Text("Add \(cafe.consumerDisplayName) to lists")
                        } footer: {
                            Text("Select a list to add or remove this cafe. Manage people and access in Saved under Lists.")
                        }

                        if let errorMessage {
                            Section {
                                Label(errorMessage, systemImage: "exclamationmark.circle")
                                    .foregroundColor(.roastBrown)
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Color.creamWhite)
            .navigationTitle("Lists")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                MugshotToolbarAction(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await load() }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    @MainActor
    private func load() async {
        guard let accountID = authModel.authenticatedUser?.id else {
            isLoading = false
            onAuthenticationRequired?(
                "Keep cafe lists in sync",
                "Sign in to add this cafe to a private or shared list."
            )
            dismiss()
            return
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let service = CollaborativeCafeListService(client: try SupabaseClientProvider.shared.client())
            let summaries = try await service.lists(accountID: accountID)
                .filter { $0.accessKind != .pendingInvitation }
            var loadedRows: [CafeListMembershipRow] = []
            for summary in summaries {
                try Task.checkCancellation()
                let detail = summary.canViewItems
                    ? (try? await service.list(id: summary.id, accountID: accountID))
                    : nil
                let remoteCafeID = dataManager.getCafe(id: cafe.id)?.remoteCafeId ?? cafe.remoteCafeId
                let item = remoteCafeID.flatMap { id in
                    detail?.resolvedItems.first { $0.cafeID == id }
                }
                loadedRows.append(CafeListMembershipRow(
                    list: detail ?? summary,
                    itemID: item?.id,
                    errorMessage: nil
                ))
            }
            rows = loadedRows.sorted { $0.list.title.localizedCaseInsensitiveCompare($1.list.title) == .orderedAscending }
        } catch is CancellationError {
            return
        } catch {
            errorMessage = MugshotUserFacingError.message(for: error, context: .loading)
        }
    }

    @MainActor
    private func toggle(_ row: CafeListMembershipRow) async {
        guard workingListID == nil,
              let accountID = authModel.authenticatedUser?.id else { return }
        workingListID = row.id
        errorMessage = nil
        defer { workingListID = nil }
        do {
            let client = try SupabaseClientProvider.shared.client()
            let service = CollaborativeCafeListService(client: client)
            if let itemID = row.itemID {
                try await service.remove(itemID: itemID, accountID: accountID)
            } else {
                let remoteCafe = try await CafeService(client: client).findOrCreateCafe(from: cafe)
                dataManager.upsertRemoteCafe(remoteCafe)
                try await service.add(cafeID: remoteCafe.id, to: row.id, accountID: accountID)
            }
            let refreshed = try await service.list(id: row.id, accountID: accountID)
            let targetID = cafe.remoteCafeId
                ?? dataManager.getCafe(id: cafe.id)?.remoteCafeId
            let item = targetID.flatMap { id in refreshed.resolvedItems.first { $0.cafeID == id } }
            if let index = rows.firstIndex(where: { $0.id == row.id }) {
                rows[index] = CafeListMembershipRow(list: refreshed, itemID: item?.id, errorMessage: nil)
            }
        } catch {
            let message = MugshotUserFacingError.message(for: error, context: .social)
            if let index = rows.firstIndex(where: { $0.id == row.id }) {
                rows[index] = CafeListMembershipRow(
                    list: rows[index].list,
                    itemID: rows[index].itemID,
                    errorMessage: message
                )
            }
            errorMessage = "One list could not be updated. Your other memberships are unchanged."
        }
    }
}

private struct CafeListMembershipRow: Identifiable {
    let list: CollaborativeCafeList
    let itemID: UUID?
    let errorMessage: String?
    var id: UUID { list.id }
    var isMember: Bool { itemID != nil }
    var canEdit: Bool { list.canEditItems && list.socialActionsAvailable }
}

private struct CafeListMembershipRowView: View {
    let row: CafeListMembershipRow
    let isWorking: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: row.isMember ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(row.isMember ? .mugshotSageText : .tertiaryText)
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.list.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.espressoBrown)
                    Text(row.canEdit ? row.list.roleTitle : "\(row.list.roleTitle) · Read-only")
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                    if let error = row.errorMessage {
                        Text(error)
                            .font(.footnote)
                            .foregroundColor(.roastBrown)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                if isWorking {
                    ProgressView().tint(.mugshotSageText)
                } else if !row.canEdit {
                    Image(systemName: "lock.fill").foregroundColor(.tertiaryText)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!row.canEdit || isWorking)
        .accessibilityLabel("\(row.list.title), \(row.isMember ? "selected" : "not selected"), \(row.list.roleTitle)")
        .accessibilityValue(row.errorMessage ?? (isWorking ? "Updating…" : ""))
        .accessibilityHint(row.canEdit ? (row.isMember ? "Removes this cafe from the list" : "Adds this cafe to the list") : "This list is read-only")
        .accessibilityAddTraits(row.isMember ? .isSelected : [])
    }
}

#if DEBUG
extension CafeListMembershipSheet {
    static func sampleRow(_ list: CollaborativeCafeList) -> some View {
        CafeListMembershipRowView(
            row: CafeListMembershipRow(list: list, itemID: UUID(), errorMessage: nil),
            isWorking: false, action: {}
        )
    }
}
#endif
