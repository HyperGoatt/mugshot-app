import SwiftUI

struct EditorialProfileFixture {
    let projection: SharedProfileProjection
    let sips: [PublicProfileVisit]
    let cafes: [SharedProfilePublicCafe]
    let taggedSips: [PublicProfileVisit]

    static let sample = sampleProfile()

    static func sampleProfile(longText: Bool = false, empty: Bool = false) -> EditorialProfileFixture {
        let profileID = UUID(uuidString: "A1000000-0000-4000-8000-000000000001")!
        let authorID = UUID(uuidString: "A1000000-0000-4000-8000-000000000002")!
        let cafeIDs = [
            UUID(uuidString: "C1000000-0000-4000-8000-000000000001")!,
            UUID(uuidString: "C1000000-0000-4000-8000-000000000002")!,
            UUID(uuidString: "C1000000-0000-4000-8000-000000000003")!,
        ]
        let assets = [
            "V3OrangeCreamsicleHeroV2",
            "V3CreamyLatte",
            "V3QuietCafeCorner",
            "V3OrangeCitrusDetail",
            "V3OrangeCreamsicleSquare",
            "OnboardingMarketing03Feed",
        ]
        let names = [longText ? "Wildflower Coffee and Pastry on the North Shore" : "Bad Bunnies Coffee", "Sightsee", "Babas on Meeting"]
        let descriptors = ["Best coffee", "Best fun drinks", "Work remote"]
        let cities = ["Charleston", "Charleston", "Charleston"]
        let coordinates = [(32.7834, -79.9373), (32.7765, -79.9311), (32.7891, -79.9379)]

        let cafes = cafeIDs.enumerated().map { index, id in
            SharedProfilePublicCafe(
                id: id,
                name: names[index],
                city: cities[index],
                address: "Charleston, SC",
                latitude: coordinates[index].0,
                longitude: coordinates[index].1,
                identityKey: "fixture:\(index)",
                score: [4.7, 4.4, 4.2][index],
                evidenceCount: [9, 6, 4][index],
                sipCount: [12, 8, 5][index],
                coverPhotoURL: "asset://\(assets[index])"
            )
        }
        let favorites = cafeIDs.enumerated().map { index, id in
            SharedProfileFavoriteSpot(
                position: index,
                descriptor: descriptors[index],
                cafeID: id,
                name: names[index],
                city: cities[index],
                address: "Charleston, SC",
                latitude: coordinates[index].0,
                longitude: coordinates[index].1,
                identityKey: "fixture:\(index)",
                coverPhotoURL: "asset://\(assets[index])"
            )
        }
        let profile = SupabaseUserProfile(
            id: profileID,
            displayName: longText ? "Alexandria Marie Rivera Thompson" : "amanda",
            username: longText ? "coffee_by_the_water" : "dairiequeen",
            bio: "Cafe walks, fun drinks, and a good corner table.",
            location: "Charleston, SC",
            favoriteDrink: "Coffee",
            instagramHandle: nil,
            avatarURL: "asset://V3CreamyLatte",
            bannerURL: "asset://V3OrangeCreamsicleHeroV2",
            websiteURL: nil
        )

        func visit(_ index: Int, author: UUID = profileID) -> PublicProfileVisit {
            let cafeIndex = index % cafes.count
            return PublicProfileVisit(
                id: UUID(uuidString: String(format: "D1000000-0000-4000-8000-%012d", index + 1))!,
                userID: author,
                cafeID: cafeIDs[cafeIndex],
                caption: "A really good afternoon sip in Charleston.",
                drinkType: "Coffee",
                drinkTypeCustom: nil,
                drinkSubtype: ["Iced latte", "Cortado", "Orange espresso"][cafeIndex],
                visibility: "everyone",
                ratings: ["Taste": [4.7, 4.4, 4.2][cafeIndex]],
                overallScore: [4.7, 4.4, 4.2][cafeIndex],
                posterPhotoURL: longText && index == 0 ? nil : "asset://\(assets[index % assets.count])",
                photoURLs: [],
                contextType: "cafe",
                locationName: nil,
                createdAt: String(format: "2026-08-%02dT15:00:00Z", 25 - index),
                cafeName: names[cafeIndex],
                cafeCity: cities[cafeIndex],
                latitude: coordinates[cafeIndex].0,
                longitude: coordinates[cafeIndex].1,
                identityKey: "fixture:\(cafeIndex)",
                authorDisplayName: author == profileID ? "amanda" : "Maya",
                authorUsername: author == profileID ? "dairiequeen" : "maya_sips",
                authorAvatarURL: nil
            )
        }

        return EditorialProfileFixture(
            projection: SharedProfileProjection(
                profile: profile,
                friendshipState: .friends,
                stats: empty
                    ? SharedProfileStats(friends: 0, sips: 0, cafes: 0)
                    : SharedProfileStats(friends: 152, sips: 56, cafes: 30),
                favoriteSpots: empty ? [] : favorites,
                viewerProjection: "everyone"
            ),
            sips: empty ? [] : (0..<9).map { visit($0) },
            cafes: empty ? [] : cafes,
            taggedSips: empty ? [] : (3..<9).map { visit($0, author: authorID) }
        )
    }
}

#if DEBUG
struct EditorialProfilePreviewHost: View {
    let showsOwnerControls: Bool
    @StateObject private var dataManager = DataManager()
    @State private var sheet: Preview?
    private let fixture: EditorialProfileFixture
    private let profileState: String

    private enum Preview: String, Identifiable {
        case edit, share, post, friends, text
        case pendingAudience, missingAudience, broaderAudience, pendingFollowUp
        var id: Self { self }
    }

    init(showsOwnerControls: Bool) {
        self.showsOwnerControls = showsOwnerControls
        let state = ProcessInfo.processInfo.arguments.first {
            $0.hasPrefix("--profile-state=")
        }.map { String($0.dropFirst("--profile-state=".count)) } ?? ""
        _sheet = State(initialValue: Preview(rawValue: state))
        profileState = state
        fixture = .sampleProfile(longText: state == "long", empty: state == "empty")
    }

    var body: some View {
        if profileState == "local" {
            LocalOwnerProfileView(dataManager: dataManager)
        } else if profileState == "blocked" || profileState == "incoming" {
            let profile = fixture.projection.profile
            NavigationStack {
                PublicProfileView(
                    route: PeopleProfileRoute(
                        id: profile.id, displayName: profile.displayName, username: profile.username,
                        state: profileState == "blocked" ? .blocked : .incoming
                    ),
                    dataManager: dataManager,
                    onRelationshipChanged: {},
                    previewFixture: fixture
                )
            }
        } else if profileState == "passport" {
            NavigationStack {
                ScrollView {
                    TastePassportProjectionSection(
                        state: .loaded(.visible(TastePassportProjection(
                            userID: fixture.projection.profile.id, visibility: .friends,
                            descriptors: [
                                .init(kind: .orderPreference, label: "Iced lattes"),
                                .init(kind: .sensoryLens, label: "Bright and citrusy"),
                                .init(kind: .ritual, label: "Slow mornings")
                            ],
                            summaryDescription: "You often reach for a cold latte with a bright, citrusy finish.",
                            isForming: false, confidenceBand: .emerging,
                            calculationVersion: "design-preview", updatedAt: nil
                        ))),
                        context: .owner
                    )
                    .padding(18)
                }
                .background(Color.creamWhite)
            }
        } else {
            NavigationStack {
                SharedProfileView(
                    source: .user(fixture.projection.profile.id, asEveryone: true),
                    dataManager: dataManager,
                    showsOwnerControls: showsOwnerControls,
                    onEditProfile: { sheet = .edit },
                    previewFixture: fixture
                )
            }
            .sheet(item: $sheet) { preview in
                Group {
                    switch preview {
                    case .edit:
                        EditProfileView(profile: fixture.projection.profile, dataManager: dataManager)
                    case .share:
                        ProfileShareHubView(
                            content: ProfileShareContent(projection: fixture.projection, sips: fixture.sips),
                            publicURL: URL(string: "https://example.invalid/profile")!
                        )
                    case .pendingAudience, .missingAudience, .broaderAudience, .pendingFollowUp:
                        MugshotShareHubView(
                            summary: sampleSip(preview),
                            isOpeningMugshot: false, statusMessage: nil,
                            onViewMugshot: {}, onViewPassport: {}, onFinish: { sheet = nil },
                            onStartAnother: nil,
                            receiptVisibility: [.pendingAudience, .pendingFollowUp].contains(preview) ? .private
                                : preview == .broaderAudience ? .everyone : nil,
                            usesCafeVisitAudience: preview == .pendingFollowUp
                        )
                    case .post, .friends, .text:
                        MugshotShareHubView(
                            summary: sampleSip(preview),
                            isOpeningMugshot: false, statusMessage: nil,
                            onViewMugshot: {}, onViewPassport: {}, onFinish: { sheet = nil },
                            onStartAnother: nil, isPostPublish: false
                        )
                    }
                }
                .modifier(MugshotDebugDynamicTypeModifier())
            }
        }
    }

    /// Local artwork only. This fixture cannot create a link or update a remote post.
    private func sampleSip(_ preview: Preview) -> LogASipV3PassportSummary {
        let assets = ["V3CreamyLatte", "V3OrangeCreamsicleHeroV2", "V3QuietCafeCorner", "V3OrangeCitrusDetail"]
        let photos = preview == .text ? [] : assets.compactMap { UIImage(named: $0) }
        let selected: VisitVisibility = switch preview {
        case .friends: .friends
        case .pendingAudience, .missingAudience: .everyone
        default: .private
        }
        return LogASipV3PassportSummary(
            visitID: fixture.sips[0].id, visibility: selected,
            isOwner: true, isRemote: false, displayName: "Amanda", authorUsername: "dairiequeen",
            drinkName: "Maple cortado", contextName: "Bad Bunnies Coffee", locationDetail: "Charleston, SC",
            createdAt: Date(timeIntervalSince1970: 1_778_444_800),
            sipScore: 4.7, contextScore: 4.5, mugshotScore: 4.6,
            identityTitle: "Cafe walks", identityDetail: "A weekend ritual",
            memoryCount: 3, criteria: [], evidence: [],
            publicCaption: "Rain at the window. Just enough maple.",
            photoImages: photos, coverImage: photos.first
        )
    }
}
#endif
