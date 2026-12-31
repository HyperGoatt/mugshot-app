import SwiftUI
import UIKit

// MARK: - Value model

enum SipDetailPresentationMode: Equatable {
    case pushed
    case postSave

    var dismissIcon: String {
        switch self {
        case .pushed: "chevron.left"
        case .postSave: "xmark"
        }
    }

    var dismissLabel: String {
        switch self {
        case .pushed: "Back"
        case .postSave: "Close sip"
        }
    }
}

enum SipDetailPhotoSource: Identifiable, Equatable {
    case local(String)
    case remote(String)
    case asset(String)

    var id: String {
        switch self {
        case .local(let path): "local-\(path)"
        case .remote(let url): "remote-\(url)"
        case .asset(let name): "asset-\(name)"
        }
    }

    var postMediaSource: MugshotPostMediaSource {
        switch self {
        case .local(let path): .local(path)
        case .remote(let url): .remote(url)
        case .asset(let name): .asset(name)
        }
    }
}

struct SipDetailPhotoViewerPresentation: Identifiable, Equatable {
    let id = UUID()
    let photos: [SipDetailPhotoSource]
    let initialIndex: Int
    let drinkName: String
    let locationName: String

    static func == (lhs: SipDetailPhotoViewerPresentation, rhs: SipDetailPhotoViewerPresentation) -> Bool {
        lhs.id == rhs.id
    }
}

struct SipDetailRatingItem: Identifiable, Equatable {
    let name: String
    let score: Double
    let importance: SipCriterionImportance?

    var id: String { name }

    init(name: String, score: Double, weight: Double? = nil) {
        self.name = name
        self.score = score
        self.importance = SipCriterionImportance.allCases.first { $0.weight == weight }
    }

    static func saved(_ snapshots: [SipRatingCriterionSnapshot]) -> [Self] {
        snapshots
            .filter { $0.isRelevant && (0.5...5).contains($0.score) && $0.name.remoteTrimmedNonEmpty != nil }
            .sorted { $0.sortOrder < $1.sortOrder }
            .map { Self(name: $0.name, score: $0.score, weight: $0.weight) }
    }
}

struct SipDetailReactionSummary: Identifiable, Equatable {
    let title: String
    let systemImage: String
    let count: Int

    var id: String { title }
}

struct SipDetailCommentAction: Identifiable, Equatable {
    let id: String
    let title: String
    let systemImage: String
    let isDestructive: Bool
}

enum SipDetailCommentActionPolicy {
    static func actions(
        commentOwnerID: UUID,
        postOwnerID: UUID,
        viewerID: UUID?
    ) -> [SipDetailCommentAction] {
        if commentOwnerID == viewerID {
            return [
                SipDetailCommentAction(
                    id: "edit",
                    title: "Edit comment",
                    systemImage: "pencil",
                    isDestructive: false
                ),
                SipDetailCommentAction(
                    id: "remove",
                    title: "Remove comment",
                    systemImage: "trash",
                    isDestructive: true
                )
            ]
        }

        var actions: [SipDetailCommentAction] = []
        if postOwnerID == viewerID {
            actions.append(SipDetailCommentAction(
                id: "remove",
                title: "Remove from your post",
                systemImage: "trash",
                isDestructive: true
            ))
        }
        actions.append(SipDetailCommentAction(
            id: "report",
            title: "Report comment",
            systemImage: "exclamationmark.bubble",
            isDestructive: true
        ))
        return actions
    }
}

struct SipDetailCommentModel: Identifiable, Equatable {
    let id: UUID
    let authorID: UUID?
    let parentID: UUID?
    let authorName: String
    let username: String
    let avatarURL: String?
    let text: String
    let styledText: AttributedString?
    let timestamp: String
    let canReply: Bool
    let actions: [SipDetailCommentAction]

    init(
        id: UUID,
        parentID: UUID? = nil,
        authorID: UUID? = nil,
        authorName: String,
        username: String,
        avatarURL: String? = nil,
        text: String,
        styledText: AttributedString? = nil,
        timestamp: String,
        canReply: Bool,
        actions: [SipDetailCommentAction] = []
    ) {
        self.id = id
        self.parentID = parentID
        self.authorID = authorID
        self.authorName = authorName
        self.username = username
        self.avatarURL = avatarURL
        self.text = text
        self.styledText = styledText
        self.timestamp = timestamp
        self.canReply = canReply
        self.actions = actions
    }
}

struct SipDetailThreadedComment: Identifiable, Equatable {
    let comment: SipDetailCommentModel
    let depth: Int

    var id: UUID { comment.id }
}

enum SipDetailCommentThreading {
    static func ordered(_ comments: [SipDetailCommentModel]) -> [SipDetailThreadedComment] {
        let knownIDs = Set(comments.map(\.id))
        let roots = comments.filter { comment in
            guard let parentID = comment.parentID else { return true }
            return !knownIDs.contains(parentID)
        }
        let rootIDs = Set(roots.map(\.id))
        var ordered: [SipDetailThreadedComment] = []
        var included = Set<UUID>()

        for root in roots {
            ordered.append(SipDetailThreadedComment(comment: root, depth: 0))
            included.insert(root.id)
            for reply in comments where reply.parentID == root.id {
                ordered.append(SipDetailThreadedComment(comment: reply, depth: 1))
                included.insert(reply.id)
            }
        }

        for comment in comments where !included.contains(comment.id) {
            ordered.append(SipDetailThreadedComment(
                comment: comment,
                depth: rootIDs.contains(comment.parentID ?? UUID()) ? 1 : 0
            ))
        }
        return ordered
    }
}

struct SipDetailMentionSuggestion: Identifiable, Equatable {
    let id: UUID
    let username: String
    let displayName: String
    let avatarURL: String?
    let isFriend: Bool

    init(
        id: UUID,
        username: String,
        displayName: String? = nil,
        avatarURL: String? = nil,
        isFriend: Bool = false
    ) {
        self.id = id
        self.username = username
        self.displayName = displayName?.remoteTrimmedNonEmpty ?? username
        self.avatarURL = avatarURL
        self.isFriend = isFriend
    }
}

enum SipDetailSection: String, CaseIterable, Equatable {
    case note
    case rawNote
    case recipe
    case taggedPeople
    case actions
    case friendsNoticed
    case taste
    case contextEvidence
    case privateNote
    case conversation
}


enum SipDetailRecipeAccessState: Equatable {
    case available
    case locked
}

enum SipDetailRecipeAction: Equatable {
    case brewAgain
    case saveAndAdapt
}

struct SipDetailRecipeModel: Identifiable, Equatable {
    let id: UUID
    let recipeIdentityID: UUID?
    let recipeVersionID: UUID?
    let name: String
    let versionLabel: String?
    let creatorName: String
    let creatorUsername: String
    let accessState: SipDetailRecipeAccessState
    let visibility: String?
    let sourceKind: String?
    let brewMethod: String?
    let equipment: String?
    let details: BrewDetails?
    let canSaveAndAdapt: Bool
    let canBrewAgain: Bool

    var suggestedAdaptationName: String {
        let base = name.remoteTrimmedNonEmpty ?? "Saved recipe"
        let suffix = " Adaptation"
        guard base.count + suffix.count <= 120 else {
            return String(base.prefix(120 - suffix.count)) + suffix
        }
        return base + suffix
    }
}

struct SipDetailTaggedAccount: Identifiable, Equatable {
    let userID: UUID
    let displayName: String
    let username: String
    let avatarURL: String?
    let isCurrentUser: Bool

    var id: UUID { userID }
}

enum SipDetailAction: String, CaseIterable, Identifiable, Equatable {
    case like
    case comment
    case saveCafe
    case share
    case recommend
    case more
    case edit
    case correctDrink
    case repeatSip
    case delete
    case report
    case block

    var id: String { rawValue }

    var title: String {
        switch self {
        case .like: "Like"
        case .comment: "Comment"
        case .saveCafe: "Save cafe"
        case .share: "Share"
        case .recommend: "Recommend"
        case .more: "More"
        case .edit: "Edit Sip"
        case .correctDrink: "Correct Drink Details"
        case .repeatSip: "Repeat Sip"
        case .delete: "Delete Sip"
        case .report: "Report Sip"
        case .block: "Block User"
        }
    }

    var systemImage: String {
        switch self {
        case .like: "heart"
        case .comment: "bubble.right"
        case .saveCafe: "bookmark"
        case .share: "square.and.arrow.up"
        case .recommend: "paperplane"
        case .more: "ellipsis"
        case .edit: "pencil"
        case .correctDrink: "slider.horizontal.3"
        case .repeatSip: "plus.square.on.square"
        case .delete: "trash"
        case .report: "exclamationmark.bubble"
        case .block: "hand.raised"
        }
    }
}

enum SipDetailInteractionGate {
    static func requiresAuthentication(
        for action: SipDetailAction,
        currentUserID: UUID?
    ) -> Bool {
        guard currentUserID == nil else { return false }
        switch action {
        case .like, .comment, .saveCafe, .recommend, .report, .block:
            return true
        case .share, .more, .edit, .correctDrink, .repeatSip, .delete:
            return false
        }
    }
}

struct SipDetailCapabilities: Equatable {
    let isOwner: Bool
    let dockActions: [SipDetailAction]
    let menuActions: [SipDetailAction]
    let canComment: Bool

    static func owner(
        hasCafe: Bool,
        canComment: Bool,
        canRepeat: Bool,
        canCorrectDrink: Bool = true
    ) -> SipDetailCapabilities {
        var dock: [SipDetailAction] = []
        if canComment {
            dock.append(.comment)
        } else if canRepeat {
            dock.append(.repeatSip)
        }
        if hasCafe { dock.append(.saveCafe) }
        dock.append(.edit)

        var menu: [SipDetailAction] = [.share, .edit]
        if canCorrectDrink { menu.append(.correctDrink) }
        if canRepeat { menu.append(.repeatSip) }
        menu.append(.delete)

        return SipDetailCapabilities(
            isOwner: true,
            dockActions: dock,
            menuActions: menu,
            canComment: canComment
        )
    }

    static func friend(
        hasCafe: Bool,
        canComment: Bool,
        canRecommend: Bool,
        canShareExternally: Bool
    ) -> SipDetailCapabilities {
        var dock: [SipDetailAction] = [.like, .comment]
        if hasCafe { dock.append(.saveCafe) }

        var menu: [SipDetailAction] = []
        if canRecommend { menu.append(.recommend) }
        if canShareExternally { menu.append(.share) }
        menu.append(contentsOf: [.report, .block])

        return SipDetailCapabilities(
            isOwner: false,
            dockActions: dock,
            menuActions: menu,
            canComment: canComment
        )
    }
}

struct SipJournalNoteSection: Identifiable, Equatable {
    let title: String
    let text: String

    var id: String { title }
}

struct SipDetailContentModel: Identifiable, Equatable {
    let id: UUID
    let authorName: String
    let authorUsername: String
    let authorAvatarURL: String?
    let timestamp: String
    let visibility: String
    let drinkName: String
    let locationName: String
    let locationSubtitle: String?
    let locationSystemImage: String
    /// The whole-memory score shown on the post.
    let score: Double
    /// The independent drink score used inside taste evidence.
    let sipScore: Double
    /// The optional Cafe, Home, or Elsewhere context score supporting the Mugshot score.
    let contextScore: Double?
    let caption: String?
    let sharedRawNote: String?
    var sharedRawNoteSections: [SipJournalNoteSection] = []
    let journalVisibility: String?
    let privateNote: String?
    let recipe: SipDetailRecipeModel?
    let taggedAccounts: [SipDetailTaggedAccount]
    let photos: [SipDetailPhotoSource]
    let usesMugsyPhotoFallback: Bool
    let ratings: [SipDetailRatingItem]
    let contextRatingLabel: String?
    let contextRatings: [SipDetailRatingItem]
    let sensorySnapshot: SipSensorySnapshot?
    let reactions: [SipDetailReactionSummary]
    let comments: [SipDetailCommentModel]
    let isLiked: Bool
    let likeCount: Int
    var reactionState: VisitReactionState? = nil
    let isCafeSaved: Bool
    let replyingToUsername: String?
    let sharePayload: SipShareCardPayload

    var journalNoteTitle: String {
        switch journalVisibility?.lowercased() {
        case "friends": "Journal note · Friends"
        case "everyone", "public": "Journal note · Public"
        default: "Journal note · Only you"
        }
    }

    func visibleSections(capabilities: SipDetailCapabilities) -> [SipDetailSection] {
        var sections: [SipDetailSection] = []
        if caption != nil { sections.append(.note) }
        if sharedRawNote != nil { sections.append(.rawNote) }
        if recipe != nil { sections.append(.recipe) }
        if !taggedAccounts.isEmpty { sections.append(.taggedPeople) }
        if !capabilities.dockActions.isEmpty { sections.append(.actions) }
        if !reactions.isEmpty { sections.append(.friendsNoticed) }
        if sipScore > 0 || !ratings.isEmpty || sensorySnapshot != nil { sections.append(.taste) }
        if !contextRatings.isEmpty { sections.append(.contextEvidence) }
        if capabilities.isOwner, privateNote != nil { sections.append(.privateNote) }
        if capabilities.canComment || !comments.isEmpty { sections.append(.conversation) }
        return sections
    }
}

struct SipDetailPresentation: Equatable {
    let content: SipDetailContentModel
    let capabilities: SipDetailCapabilities
}

enum SipDetailPresentationAdapter {
    static func remote(
        detail: RemoteVisitDetail,
        currentUserID: UUID?,
        reactions: [SipReactionRecord],
        isCafeSaved: Bool,
        canRecommend: Bool,
        canRepeat: Bool,
        replyingToUsername: String?
    ) -> SipDetailPresentation {
        let visit = detail.summary.visit
        let reflection = detail.v3Reflection.flatMap { $0.visitID == visit.id ? $0 : nil }
        let projection = detail.summary.v3FeedProjection.flatMap { $0.visitID == visit.id ? $0 : nil }
        let isOwner = visit.userId == currentUserID
        let authorName = detail.summary.authorDisplayName
        let caption = consumerCaption(visit.caption)
        let rawNoteSections = rawNoteSections(
            reflection,
            context: visit.journalContext,
            isOwner: isOwner,
            authenticatedProjection: currentUserID != nil
        )
        let rawNote = combinedRawNote(rawNoteSections)
        let hasContext = visit.journalContext == .cafe || visit.journalContext == .elsewhere
        // Detail and bulk reads can straddle a privacy edit. Either redaction wins for social display.
        let sharesRating = reflection?.shareContextRating != false && projection?.shareContextRating != false &&
            (projection?.sipScore == nil || projection?.contextScore != nil)
        let contextScore = hasContext && (isOwner || sharesRating) ? reflection?.contextScore : nil
        let sipScore = reflection?.sipScore ?? SipCardRatings(summary: detail.summary).sip
        // A redacted cafe score must not be recoverable from an aggregate or the share payload.
        let displayedScore = !isOwner && visit.journalContext == .cafe && contextScore == nil
            ? sipScore
            : reflection?.mugshotScore ?? projection?.mugshotScore ?? visit.overallScore
        let usesMugsyPhotoFallback = reflection.map {
            $0.photoFallback == .mugsyMissedPhoto
        } ?? detail.summary.usesMugsyPhotoFallback
        let reactionSummaries = Dictionary(grouping: reactions, by: \SipReactionRecord.reaction)
            .map { reaction, records in
                SipDetailReactionSummary(
                    title: reaction.title,
                    systemImage: reaction.systemImage,
                    count: records.count
                )
            }
            .sorted { lhs, rhs in
                if lhs.count == rhs.count { return lhs.title < rhs.title }
                return lhs.count > rhs.count
            }

        let content = SipDetailContentModel(
            id: detail.id,
            authorName: authorName,
            authorUsername: "@\(detail.summary.authorUsername)",
            authorAvatarURL: detail.summary.author?.avatarURL,
            timestamp: SipDetailFormat.timestamp(visit.createdAtDate),
            visibility: audienceLabel(VisitVisibility.supabaseValue(visit.visibility).rawValue),
            drinkName: visit.drinkDisplayName,
            locationName: detail.summary.locationTitle,
            locationSubtitle: visit.journalContext == .cafe
                ? MugshotPostLocationLine.locality(
                    address: detail.summary.cafe?.address,
                    cityState: visit.cityState,
                    city: detail.summary.cafe?.city
                )
                : nil,
            locationSystemImage: visit.journalContext.systemImage,
            score: displayedScore,
            sipScore: sipScore,
            contextScore: contextScore,
            caption: caption,
            sharedRawNote: rawNote,
            sharedRawNoteSections: rawNoteSections,
            journalVisibility: reflection.map { audienceLabel($0.rawNoteVisibility.supabaseValue) },
            privateNote: isOwner && reflection == nil
                ? detail.privateNote?.remoteTrimmedNonEmpty
                : nil,
            recipe: remoteRecipeModel(
                detail,
                isOwner: isOwner,
                canRepeat: canRepeat
            ),
            taggedAccounts: detail.taggedAccounts.map { tag in
                SipDetailTaggedAccount(
                    userID: tag.userID,
                    displayName: tag.personLabel,
                    username: "@\(tag.username)",
                    avatarURL: tag.avatarURL,
                    isCurrentUser: tag.userID == currentUserID
                )
            },
            photos: detail.photoURLs.map(SipDetailPhotoSource.remote),
            usesMugsyPhotoFallback: usesMugsyPhotoFallback,
            ratings: visit.orderedRatingScores.compactMap { row in
                guard (0.5...5).contains(row.score), row.name.remoteTrimmedNonEmpty != nil else { return nil }
                return SipDetailRatingItem(
                    name: row.name, score: row.score,
                    weight: visit.categoryScores?.isEmpty == false ? row.weight : nil
                )
            },
            contextRatingLabel: hasContext ? contextRatingLabel(for: visit.journalContext) : nil,
            contextRatings: contextScore == nil ? [] : SipDetailRatingItem.saved(reflection?.contextCriteria ?? []),
            sensorySnapshot: isOwner ? detail.sensorySnapshot : nil,
            reactions: reactionSummaries,
            comments: detail.comments.map { comment in
                SipDetailCommentModel(
                    id: comment.id,
                    parentID: comment.comment.parentCommentId,
                    authorID: comment.comment.userId,
                    authorName: comment.authorDisplayName,
                    username: "@\(comment.authorUsername)",
                    avatarURL: comment.author?.avatarURL,
                    text: comment.comment.text,
                    styledText: MentionTextFormatter.commentAttributedString(
                        for: comment.comment.text,
                        mentions: comment.mentions
                    ),
                    timestamp: SipDetailFormat.relative(comment.comment.createdAtDate),
                    canReply: currentUserID != nil && comment.comment.parentCommentId == nil,
                    actions: SipDetailCommentActionPolicy.actions(
                        commentOwnerID: comment.comment.userId,
                        postOwnerID: visit.userId,
                        viewerID: currentUserID
                    )
                )
            },
            isLiked: detail.currentUserHasLiked,
            likeCount: detail.likeCount,
            reactionState: detail.summary.socialState.reactionState,
            isCafeSaved: isCafeSaved,
            replyingToUsername: replyingToUsername,
            sharePayload: SipShareCardPayload(
                visitID: visit.id,
                visibility: .supabaseValue(visit.visibility),
                isOwner: isOwner,
                isRemote: true,
                authorName: detail.summary.authorDisplayName,
                authorUsername: detail.summary.authorUsername,
                drinkName: visit.drinkDisplayName,
                cafeName: detail.summary.locationTitle,
                locationDetail: visit.journalContext == .cafe
                    ? MugshotPostLocationLine.locality(
                        address: detail.summary.cafe?.address,
                        cityState: visit.cityState,
                        city: detail.summary.cafe?.city
                    )
                    : nil,
                rating: sipScore,
                contextRating: sharesRating ? contextScore : nil,
                date: visit.createdAtDate,
                publicCaption: caption,
                remotePhotoURL: detail.photoURLs.first,
                localPhotoPath: nil
            )
        )

        let capabilities = isOwner
            ? SipDetailCapabilities.owner(
                hasCafe: visit.journalContext == .cafe && detail.summary.cafe != nil,
                canComment: SipAudience(content.visibility) != .owner,
                canRepeat: canRepeat
            )
            : SipDetailCapabilities.friend(
                hasCafe: visit.journalContext == .cafe && detail.summary.cafe != nil,
                canComment: currentUserID != nil,
                canRecommend: canRecommend,
                canShareExternally: visit.visibility.lowercased() == "everyone"
            )

        return SipDetailPresentation(content: content, capabilities: capabilities)
    }

    static func local(
        visit: Visit,
        cafe: Cafe?,
        user: User?,
        comments: [Comment],
        isCafeSaved: Bool
    ) -> SipDetailPresentation {
        let isOwner = user?.id == visit.userId
        let reflection = visit.v3Reflection.flatMap { $0.visitID == visit.id ? $0 : nil }
        let authorDisplayName = user?.displayNameOrUsername ?? "Mugshot User"
        let caption = consumerCaption(visit.caption)
        let orderedPhotos = orderedLocalPhotos(visit)
        let rawNoteSections = rawNoteSections(
            reflection,
            context: visit.context,
            isOwner: isOwner,
            authenticatedProjection: false
        )
        let rawNote = combinedRawNote(rawNoteSections)
        let hasContext = visit.context == .cafe || visit.context == .elsewhere
        let allowsRating = isOwner || reflection?.shareContextRating != false
        let contextScore = hasContext && allowsRating ? reflection?.contextScore : nil
        let displayedScore = !isOwner && visit.context == .cafe && contextScore == nil
            ? reflection?.sipScore ?? visit.overallScore
            : reflection?.mugshotScore ?? visit.overallScore
        let ratings = SipDetailRatingItem.saved(visit.ratingCriteria)
        let fallbackRatings = visit.ratings.keys.sorted().compactMap { name -> SipDetailRatingItem? in
            guard let score = visit.ratings[name], (0.5...5).contains(score), name.remoteTrimmedNonEmpty != nil else { return nil }
            return SipDetailRatingItem(name: name, score: score)
        }

        let content = SipDetailContentModel(
            id: visit.id,
            authorName: authorDisplayName,
            authorUsername: "@\(user?.username ?? "user")",
            authorAvatarURL: nil,
            timestamp: SipDetailFormat.timestamp(visit.createdAt),
            visibility: visit.visibility == .everyone ? "Public" : visit.visibility.rawValue,
            drinkName: visit.journalDrinkName,
            locationName: visit.context == .cafe
                ? (cafe?.consumerDisplayName ?? "Cafe")
                : (visit.locationName?.remoteTrimmedNonEmpty ?? visit.context.locationFallback),
            locationSubtitle: visit.context == .cafe
                ? MugshotPostLocationLine.locality(from: cafe?.address)
                : nil,
            locationSystemImage: visit.context.systemImage,
            score: displayedScore,
            sipScore: reflection?.sipScore ?? visit.overallScore,
            contextScore: contextScore,
            caption: caption,
            sharedRawNote: rawNote,
            sharedRawNoteSections: rawNoteSections,
            journalVisibility: reflection.map {
                $0.rawNoteVisibility == .everyone ? "Public" : $0.rawNoteVisibility.rawValue
            },
            privateNote: isOwner && reflection == nil
                ? visit.notes?.remoteTrimmedNonEmpty
                : nil,
            recipe: localRecipeModel(
                visit,
                creatorName: authorDisplayName,
                creatorUsername: "@\(user?.username ?? "user")"
            ),
            taggedAccounts: [],
            photos: orderedPhotos.map(SipDetailPhotoSource.local),
            usesMugsyPhotoFallback: reflection?.photoFallback == .mugsyMissedPhoto,
            ratings: visit.ratingCriteria.isEmpty ? fallbackRatings : ratings,
            contextRatingLabel: hasContext ? contextRatingLabel(for: visit.context) : nil,
            contextRatings: contextScore == nil ? [] : SipDetailRatingItem.saved(reflection?.contextCriteria ?? []),
            sensorySnapshot: isOwner ? visit.sensorySnapshot : nil,
            reactions: [],
            comments: comments.map { comment in
                SipDetailCommentModel(
                    id: comment.id,
                    parentID: nil,
                    authorID: comment.userId,
                    authorName: comment.userId == user?.id ? authorDisplayName : "Mugshot User",
                    username: comment.userId == user?.id ? "@\(user?.username ?? "user")" : "@user",
                    text: comment.text,
                    timestamp: SipDetailFormat.relative(comment.createdAt),
                    canReply: false
                )
            },
            isLiked: user.map { visit.isLikedBy(userId: $0.id) } ?? false,
            likeCount: visit.likeCount,
            isCafeSaved: isCafeSaved,
            replyingToUsername: nil,
            sharePayload: SipShareCardPayload(
                visitID: visit.id,
                visibility: visit.visibility,
                isOwner: isOwner,
                isRemote: false,
                authorName: authorDisplayName,
                authorUsername: user?.username,
                drinkName: visit.journalDrinkName,
                cafeName: visit.context == .cafe
                    ? (cafe?.consumerDisplayName ?? "Cafe")
                    : (visit.locationName?.remoteTrimmedNonEmpty ?? visit.context.locationFallback),
                locationDetail: visit.context == .cafe
                    ? MugshotPostLocationLine.locality(from: cafe?.address)
                    : nil,
                rating: reflection?.sipScore ?? visit.overallScore,
                contextRating: reflection?.shareContextRating == false ? nil : contextScore,
                date: visit.createdAt,
                publicCaption: caption,
                remotePhotoURL: nil,
                localPhotoPath: orderedPhotos.first
            )
        )

        let capabilities = isOwner
            ? SipDetailCapabilities.owner(
                hasCafe: visit.context == .cafe && cafe != nil,
                canComment: visit.visibility != .private,
                canRepeat: false,
                canCorrectDrink: false
            )
            : SipDetailCapabilities.friend(
                hasCafe: visit.context == .cafe && cafe != nil,
                canComment: user != nil,
                canRecommend: false,
                canShareExternally: visit.visibility == .everyone
            )

        return SipDetailPresentation(content: content, capabilities: capabilities)
    }

    private static func consumerCaption(_ caption: String) -> String? {
        let trimmed = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let internalMarkers = ["smoke", "photo-required", "ui pass", "polish pass"]
        guard !internalMarkers.contains(where: trimmed.lowercased().contains) else { return nil }
        return trimmed
    }

    private static func rawNoteSections(
        _ reflection: V3VisitReflection?,
        context: JournalEntryContext,
        isOwner: Bool,
        authenticatedProjection: Bool
    ) -> [SipJournalNoteSection] {
        guard let reflection else { return [] }
        // The detail RPC strips friends-only text for unapproved readers.
        // A local cache has no equivalent proof for a non-owner.
        guard isOwner || reflection.rawNoteVisibility == .everyone ||
              (authenticatedProjection && reflection.rawNoteVisibility == .friends) else { return [] }
        var sections: [SipJournalNoteSection] = []
        if let sip = reflection.sipRawNote?.remoteTrimmedNonEmpty {
            sections.append(SipJournalNoteSection(title: "Sip", text: sip))
        }
        if let contextNote = reflection.contextRawNote?.remoteTrimmedNonEmpty {
            sections.append(
                SipJournalNoteSection(
                    title: contextRatingLabel(for: context),
                    text: contextNote
                )
            )
        }
        return sections
    }

    private static func combinedRawNote(_ sections: [SipJournalNoteSection]) -> String? {
        sections
            .map { "\($0.title)\n\($0.text)" }
            .joined(separator: "\n\n")
            .remoteTrimmedNonEmpty
    }

    private static func contextRatingLabel(for context: JournalEntryContext) -> String {
        context == .cafe ? "Cafe" : "Setting"
    }

    private static func audienceLabel(_ visibility: String) -> String {
        switch visibility.lowercased() {
        case "everyone": "Public"
        case "friends": "Friends"
        case "private": "Private"
        default: visibility.capitalized
        }
    }

    private static func remoteRecipeModel(
        _ detail: RemoteVisitDetail,
        isOwner: Bool,
        canRepeat: Bool
    ) -> SipDetailRecipeModel? {
        let visit = detail.summary.visit
        guard let referencedVersionID = visit.recipeVersionID else { return nil }

        if let projection = detail.recipeProjection {
            let owner = projection.owner
            return SipDetailRecipeModel(
                id: projection.recipeVersionID,
                recipeIdentityID: projection.recipeIdentityID,
                recipeVersionID: projection.recipeVersionID,
                name: projection.recipeName,
                versionLabel: projection.versionLabel?.remoteTrimmedNonEmpty
                    ?? "Version \(projection.versionNumber)",
                creatorName: owner?.personLabel ?? detail.summary.authorDisplayName,
                creatorUsername: "@\(owner?.username ?? detail.summary.authorUsername)",
                accessState: .available,
                visibility: audienceLabel(projection.visibilityValue),
                sourceKind: projection.sourceKindValue
                    .replacingOccurrences(of: "_", with: " ")
                    .capitalized,
                brewMethod: projection.brewMethod?.remoteTrimmedNonEmpty,
                equipment: projection.equipment?.remoteTrimmedNonEmpty,
                details: projection.resolvedBrewDetails,
                canSaveAndAdapt: !isOwner && projection.canSaveAndAdapt,
                canBrewAgain: isOwner && canRepeat
            )
        }

        // The identity-only RPC is deliberately separate from the protected
        // blueprint projection. Never fall back to visit brew payload when
        // the caller-bound full projection is unavailable.
        let identity = detail.recipeIdentityProjection
        return SipDetailRecipeModel(
            id: referencedVersionID,
            recipeIdentityID: identity?.recipeIdentityID,
            recipeVersionID: referencedVersionID,
            name: identity?.recipeName.remoteTrimmedNonEmpty ?? "Private recipe",
            versionLabel: identity?.versionLabel?.remoteTrimmedNonEmpty
                ?? identity.map { "Version \($0.versionNumber)" },
            creatorName: identity?.ownerLabel ?? detail.summary.authorDisplayName,
            creatorUsername: "@\(identity?.ownerUsername ?? detail.summary.authorUsername)",
            accessState: .locked,
            visibility: nil,
            sourceKind: nil,
            brewMethod: nil,
            equipment: nil,
            details: nil,
            canSaveAndAdapt: false,
            canBrewAgain: false
        )
    }

    private static func localRecipeModel(
        _ visit: Visit,
        creatorName: String,
        creatorUsername: String
    ) -> SipDetailRecipeModel? {
        guard visit.context == .recipe else { return nil }
        let identityID = visit.brewDetails.recipeIdentityID
        return SipDetailRecipeModel(
            id: identityID ?? visit.id,
            recipeIdentityID: identityID,
            recipeVersionID: nil,
            name: visit.brewDetails.recipeName?.remoteTrimmedNonEmpty ?? "Saved recipe",
            versionLabel: visit.brewDetails.recipeVersion?.remoteTrimmedNonEmpty,
            creatorName: creatorName,
            creatorUsername: creatorUsername,
            accessState: .available,
            visibility: nil,
            sourceKind: nil,
            brewMethod: visit.brewMethod?.remoteTrimmedNonEmpty,
            equipment: visit.equipment?.remoteTrimmedNonEmpty,
            details: visit.brewDetails,
            canSaveAndAdapt: false,
            canBrewAgain: false
        )
    }

    private static func orderedLocalPhotos(_ visit: Visit) -> [String] {
        guard !visit.photos.isEmpty else { return [] }
        var ordered = visit.photos
        if let poster = visit.posterImagePath,
           let posterIndex = ordered.firstIndex(of: poster) {
            ordered.remove(at: posterIndex)
            ordered.insert(poster, at: 0)
        }
        return ordered
    }

}

// MARK: - Shared Immersive Pour screen

struct SipDetailScreen: View {
    let presentation: SipDetailPresentation
    @Binding var selectedPhotoIndex: Int
    @Binding var commentText: String
    let commentFocus: FocusState<Bool>.Binding
    let isWorking: Bool
    let statusMessage: String?
    let mentionSuggestions: [SipDetailMentionSuggestion]
    let composerMentionTokens: [String]
    let onAction: (SipDetailAction) -> Void
    var onSetReaction: (PostReactionKind) -> Void = { _ in }
    let onSubmitComment: () -> Void
    let onReply: (UUID) -> Void
    let onCommentAction: (UUID, SipDetailCommentAction) -> Void
    let onCancelReply: () -> Void
    let onSelectMention: (UUID) -> Void
    let onPhotoTap: (Int) -> Void
    var onReactionPeople: () -> Void = {}
    var onAuthorTap: () -> Void = {}
    var onCommentAuthor: (UUID) -> Void = { _ in }
    var onCafeTap: (() -> Void)? = nil
    let onRecipeAction: (SipDetailRecipeAction) -> Void
    let onTaggedAccount: (UUID) -> Void
    let onCommentMention: (UUID) -> Void
    let onRemoveOwnTag: () -> Void
    var opensComments = false
    var reactionPeople: [ReactionPeoplePage.Person] = []
    var initialJournalSide: SipDetailJournalSide? = nil
    var fromFeed = false
    var links: SipPostLinks? = nil
    var profileVisibility: SipPostProfileVisibility? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isJournalExpanded = true
    @State private var isComposerPresented = false
    @State private var didOpenComments = false
    @State private var didJumpToJournal = false
    @State private var journalJump: SipDetailJournalSide?
    @State private var journalHeight: CGFloat = 0
    @State private var viewportHeight: CGFloat = 0
    @AccessibilityFocusState private var focusedEntry: SipDetailJournalSide?

    private var readyJournalJump: SipDetailJournalSide? {
        guard isJournalExpanded, viewportHeight > 0, journalHeight > 0 else { return nil }
        return journalJump
    }

    private var tabInset: CGFloat {
        fromFeed && !commentFocus.wrappedValue ? FeedViewport.dockHeight : 0
    }

    private var showsPost: Bool { presentation.showsPost(fromFeed: fromFeed) }
    private let journalAnchor = "sip-post-journal"
    private let commentsAnchor = "sip-detail-comments"

    private var isPrivateOwner: Bool {
        presentation.capabilities.isOwner && SipAudience(presentation.content.visibility) == .owner
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    if showsPost {
                        SipPostByline(
                            presentation: presentation, links: links, profileVisibility: profileVisibility,
                            onAuthor: onAuthorTap, onAction: onAction, isWorking: isWorking
                        )
                    }
                    let hero = SipDetailHero(
                        model: presentation.content,
                        selectedPhotoIndex: $selectedPhotoIndex,
                        onPhotoTap: onPhotoTap
                    )
                    if showsPost {
                        if !presentation.content.photos.isEmpty || presentation.content.usesMugsyPhotoFallback {
                            hero
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay(alignment: .topTrailing) { photoCounter }
                                .padding(.horizontal, 18)
                        }
                    } else {
                        hero
                    }
                    contentSurface(proxy: proxy)
                }
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .task(id: presentation.content.id) {
                guard !isPrivateOwner else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                if opensComments, !didOpenComments {
                    didOpenComments = true
                    handle(.comment, proxy: proxy)
                } else if showsPost, !didJumpToJournal, let initialJournalSide {
                    didJumpToJournal = true
                    journalJump = initialJournalSide
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewportHeight = $0 }
            .task(id: readyJournalJump) {
                guard let side = readyJournalJump else { return }
                // Wait for a folded journal to lay out before targeting a section.
                await Task.yield()
                guard !Task.isCancelled, isJournalExpanded else { return }
                let entries = presentation.postJournal
                if entries.contains(where: { $0.side == side }) {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.23)) {
                        if side == entries.first?.side || journalHeight + 12 <= viewportHeight - tabInset {
                            proxy.scrollTo(journalAnchor, anchor: .top)
                        } else {
                            proxy.scrollTo(side, anchor: .top)
                        }
                    }
                    focusedEntry = side
                }
                journalJump = nil
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isComposerPresented && !isPrivateOwner {
                    SipDetailComposerBar(
                        text: $commentText,
                        replyingToUsername: presentation.content.replyingToUsername,
                        isWorking: isWorking,
                        mentionSuggestions: mentionSuggestions,
                        mentionTokens: composerMentionTokens,
                        focus: commentFocus,
                        onCancelReply: onCancelReply,
                        onSelectMention: onSelectMention,
                        onMinimize: minimizeComposer,
                        onSubmit: onSubmitComment
                    )
                    .frame(maxWidth: 680)
                    .padding(.bottom, tabInset)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                } else if !showsPost {
                    SipDetailActionDock(
                        capabilities: presentation.capabilities,
                        model: presentation.content,
                        isWorking: isWorking,
                        people: reactionPeople,
                        onAction: { action in handle(action, proxy: proxy) },
                        onReactionPeople: onReactionPeople,
                        onReaction: onSetReaction
                    )
                    .padding(.horizontal, 16)
                    .frame(maxWidth: 680)
                    .padding(.bottom, 4)
                }
            }
        }
        .background(Color.creamWhite)
        .accessibilityIdentifier("sip.detail.screen")
        .accessibilityElement(children: .contain)
        .onChange(of: commentFocus.wrappedValue) { _, isFocused in
            guard !isFocused, commentText.remoteTrimmedNonEmpty == nil else { return }
            withAnimation(MugshotMotion.animation(MugshotMotion.response, reduceMotion: reduceMotion)) {
                isComposerPresented = false
            }
        }
    }

    @ViewBuilder private var photoCounter: some View {
        let count = presentation.content.photos.count
        if count > 1 {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    selectedPhotoIndex = (selectedPhotoIndex + 1) % count
                }
            } label: {
                Text("\(selectedPhotoIndex + 1) / \(count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.foamWhite)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.espressoBrown.opacity(0.68), in: Capsule())
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, 8)
            .accessibilityLabel("Photo \(selectedPhotoIndex + 1) of \(count)")
            .accessibilityHint("Shows the next photo")
        }
    }

    private func postContent(proxy: ScrollViewProxy) -> some View {
        let model = presentation.content
        let entries = presentation.postJournal
        return VStack(alignment: .leading, spacing: 0) {
            SipPostSummary(model: model, entries: entries, openCafe: onCafeTap) { side in
                isJournalExpanded = true
                journalJump = side
            }
            SipDetailActionDock(
                capabilities: presentation.capabilities, model: model, isWorking: isWorking,
                people: reactionPeople, onAction: { handle($0, proxy: proxy) },
                onReactionPeople: onReactionPeople, onReaction: onSetReaction, inline: true
            )
            .padding(.top, 8)
            links?.actions
            if !entries.isEmpty {
                SipPostJournal(
                    entries: entries, author: presentation.postAuthor,
                    audience: SipAudience(model.journalVisibility), expanded: $isJournalExpanded,
                    focusedEntry: $focusedEntry
                )
                .padding(.top, 10)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    journalHeight = isJournalExpanded ? height : 0
                }
                .id(journalAnchor)
            }
        }
        .padding(.horizontal, 18)
    }

    private func contentSurface(proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            let model = presentation.content
            if showsPost {
                postContent(proxy: proxy)
            } else {
                SipDetailSummary(model: model, photoIndex: $selectedPhotoIndex, onCafeTap: onCafeTap)
                if let links {
                    links.header.padding(.horizontal, 18)
                    links.actions.padding(.horizontal, 18)
                }
            }

            let journalSections = model.journalSections(isOwner: presentation.capabilities.isOwner)
            if !showsPost && !journalSections.isEmpty {
                SipDetailJournal(
                    sections: journalSections,
                    title: model.journalHeading(isOwner: presentation.capabilities.isOwner),
                    audience: model.privateNote == nil ? SipAudience(model.journalVisibility) : .owner,
                    expanded: $isJournalExpanded
                )
                .padding(.horizontal, 18)
                .padding(.top, 25)
            }

            if let statusMessage {
                SipDetailStatusBanner(message: statusMessage)
                    .padding(.horizontal, 18)
                    .padding(.top, 16)
            }

            if !showsPost, model.score > 0 || model.sipScore > 0 || !model.ratings.isEmpty ||
                !model.contextRatings.isEmpty || model.sensorySnapshot != nil {
                SipTasteEvidenceSection(model: model)
                    .padding(.horizontal, 17)
                    .padding(.top, journalSections.isEmpty ? 30 : 13)
            }

            if !isPrivateOwner && !model.reactions.isEmpty {
                SipSocialProofSection(model: model)
                    .padding(.horizontal, 18)
                    .padding(.top, 18)
            }

            if let recipe = presentation.content.recipe {
                SipDetailRecipeSection(
                    model: recipe,
                    isWorking: isWorking,
                    onAction: onRecipeAction
                )
                .padding(.horizontal, 22)
                .padding(.top, 20)
            }

            if !presentation.content.taggedAccounts.isEmpty {
                SipDetailTaggedPeopleSection(
                    accounts: presentation.content.taggedAccounts,
                    isWorking: isWorking,
                    onOpenProfile: onTaggedAccount,
                    onRemoveOwnTag: onRemoveOwnTag
                )
                .padding(.horizontal, 22)
                .padding(.top, 14)
            }

            if !isPrivateOwner && (presentation.capabilities.canComment || !model.comments.isEmpty) {
                SipConversationSection(
                    comments: model.comments,
                    ownerReactionCount: presentation.capabilities.isOwner && !showsPost ? model.reactionState?.totalCount ?? 0 : 0,
                    onReactionPeople: onReactionPeople,
                    canComment: presentation.capabilities.canComment,
                    onReply: { commentID in
                        onReply(commentID)
                        focusComposer(proxy: proxy)
                    },
                    onCompose: { focusComposer(proxy: proxy) },
                    onMention: onCommentMention,
                    onAuthor: onCommentAuthor,
                    onCommentAction: onCommentAction,
                    postAuthor: showsPost ? (presentation.capabilities.isOwner ? "" : String(model.authorName.prefix { !$0.isWhitespace })) : nil
                )
                .padding(.horizontal, showsPost ? 18 : 22)
                .padding(.top, showsPost ? 6 : 24)
                .id(commentsAnchor)
            }

        }
        .padding(.bottom, tabInset > 0 ? tabInset + 12 : 42)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.creamWhite)
    }

    private func handle(_ action: SipDetailAction, proxy: ScrollViewProxy) {
        if action == .comment {
            guard presentation.capabilities.canComment else {
                onAction(.comment)
                return
            }
            focusComposer(proxy: proxy)
            return
        }
        if action == .like || action == .saveCafe {
            MugshotHaptic.softImpact.play()
        }
        onAction(action)
    }

    private func minimizeComposer() {
        commentFocus.wrappedValue = false
        withAnimation(MugshotMotion.animation(MugshotMotion.response, reduceMotion: reduceMotion)) {
            isComposerPresented = false
        }
    }

    private func focusComposer(proxy: ScrollViewProxy) {
        withAnimation(MugshotMotion.animation(MugshotMotion.response, reduceMotion: reduceMotion)) {
            proxy.scrollTo(commentsAnchor, anchor: .bottom)
            isComposerPresented = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 20 : 140))
            guard !Task.isCancelled, isComposerPresented, !isPrivateOwner else { return }
            commentFocus.wrappedValue = true
            onAction(.comment)
        }
    }

}

private struct SipDetailStatusBanner: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "info.circle.fill")
            .font(.system(.footnote, design: .default, weight: .semibold))
            .foregroundStyle(Color.espressoBrown)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(13)
            .background(
                Color.sandBeige.opacity(0.72),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .accessibilityElement(children: .combine)
            .accessibilityLabel(message)
            .accessibilityIdentifier("sip.detail.status")
    }
}


private struct SipDetailRecipeSection: View {
    let model: SipDetailRecipeModel
    let isWorking: Bool
    let onAction: (SipDetailRecipeAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: model.accessState == .locked ? "lock.fill" : "book.pages.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.mugshotSageText)
                    .frame(width: 38, height: 38)
                    .background(Color.mugshotMint.opacity(0.34), in: Circle())

                VStack(alignment: .leading, spacing: 3) {
                    Text(model.name)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Color.espressoBrown)
                    HStack(spacing: 5) {
                        if let version = model.versionLabel {
                            Text(version)
                        }
                        Text("by \(model.creatorUsername)")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.secondaryText)
                }
                Spacer(minLength: 0)
            }

            if model.accessState == .locked {
                lockedContent
            } else {
                availableContent
            }

            if model.canBrewAgain {
                recipeButton(
                    title: "Brew Again",
                    systemImage: "arrow.clockwise.circle.fill",
                    action: .brewAgain
                )
            } else if model.canSaveAndAdapt {
                recipeButton(
                    title: "Save & Adapt",
                    systemImage: "square.and.pencil",
                    action: .saveAndAdapt
                )
            }
        }
        .padding(16)
        .background(Color.foamWhite)
        .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DesignSystem.Radius.card, style: .continuous)
                .stroke(Color.mugshotLine, lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sip.detail.recipe")
    }

    private var lockedContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Private blueprint", systemImage: "lock.shield.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color.espressoBrown)
            Text("You can see which recipe inspired this MugShot, but its method, equipment, quantities, and steps stay private.")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.sandBeige.opacity(0.66), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var availableContent: some View {
        VStack(alignment: .leading, spacing: 13) {
            if model.visibility != nil || model.sourceKind != nil {
                HStack(spacing: 8) {
                    if let visibility = model.visibility {
                        recipeChip(visibility, systemImage: "eye.fill")
                    }
                    if let sourceKind = model.sourceKind {
                        recipeChip(sourceKind, systemImage: "point.3.connected.trianglepath.dotted")
                    }
                }
            }

            if let method = model.brewMethod {
                detailLine("Method", method)
            }
            if let equipment = model.equipment {
                detailLine("Equipment", equipment)
            }
            if let details = model.details {
                if let extraction = details.extractionSummary {
                    detailLine("Extraction", extraction)
                }
                if let beans = details.beans?.remoteTrimmedNonEmpty {
                    detailLine("Beans", beans)
                }
                if let origin = details.beanOrigin?.remoteTrimmedNonEmpty {
                    detailLine("Origin", origin)
                }
                if let roast = details.roastLevel?.remoteTrimmedNonEmpty {
                    detailLine("Roast", roast)
                }
                if let grind = details.grindSetting?.remoteTrimmedNonEmpty {
                    detailLine("Grind", grind)
                }
                if let temperature = details.waterTemperatureCelsius {
                    detailLine("Water", String(format: "%.0f°C", temperature))
                }
                if let waterNotes = details.waterNotes?.remoteTrimmedNonEmpty {
                    detailLine("Water notes", waterNotes)
                }
                if let additions = details.additions?.remoteTrimmedNonEmpty {
                    detailLine("Additions", additions)
                }
                if let servingVolume = details.servingVolumeMilliliters {
                    detailLine("Serving", String(format: "%.0f ml", servingVolume))
                }
                if let shotCount = details.espressoShotCount {
                    detailLine("Espresso", "\(shotCount) \(shotCount == 1 ? "shot" : "shots")")
                }
                if let steps = details.steps?.filter({ $0.instruction.remoteTrimmedNonEmpty != nil }),
                   !steps.isEmpty {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("Instructions")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Color.tertiaryText)
                        ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                            HStack(alignment: .top, spacing: 9) {
                                Text("\(index + 1)")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Color.foamWhite)
                                    .frame(width: 22, height: 22)
                                    .background(Color.mugshotSage, in: Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(step.instruction)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(Color.espressoBrown)
                                    if let duration = step.durationSeconds {
                                        Text("\(duration) sec")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(Color.tertiaryText)
                                    }
                                }
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("Step \(index + 1), \(step.instruction)")
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    private func recipeChip(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(Color.espressoBrown)
            .padding(.horizontal, 9)
            .frame(minHeight: 32)
            .background(Color.mugshotMint.opacity(0.28), in: Capsule())
    }

    private func detailLine(_ label: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label)
                    .frame(width: 82, alignment: .leading)
                Text(value)
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                Text(value)
            }
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(Color.espressoBrown)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label), \(value)")
    }

    private func recipeButton(
        title: String,
        systemImage: String,
        action: SipDetailRecipeAction
    ) -> some View {
        Button {
            onAction(action)
        } label: {
            Label(title, systemImage: systemImage)
                .font(.system(size: 14, weight: .bold))
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(isWorking)
    }
}

private struct SipDetailTaggedPeopleSection: View {
    let accounts: [SipDetailTaggedAccount]
    let isWorking: Bool
    let onOpenProfile: (UUID) -> Void
    let onRemoveOwnTag: () -> Void

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let layout = textSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            HStack(spacing: 2) {
                ForEach(accounts.prefix(3)) { account in
                    Button {
                        onOpenProfile(account.userID)
                    } label: {
                        MugshotAvatar(
                            name: account.displayName,
                            size: 36,
                            imageURL: account.avatarURL
                        )
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open \(account.displayName)’s profile")
                }
            }

            Text(taggedSummary)
                .font(.system(.subheadline, design: .serif, weight: .semibold))
                .foregroundStyle(Color.espressoBrown)
                .frame(maxWidth: .infinity, alignment: .leading)

            if accounts.contains(where: \.isCurrentUser) {
                Button(role: .destructive, action: onRemoveOwnTag) {
                    Text("Remove")
                        .font(.footnote.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isWorking)
                .accessibilityHint("Removes your name without changing this post's audience")
            }
        }
        .padding(.vertical, 8)
        .frame(minHeight: 58)
        .overlay(alignment: .top) { Divider().foregroundStyle(Color.mugshotLine) }
        .overlay(alignment: .bottom) { Divider().foregroundStyle(Color.mugshotLine) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sip.detail.taggedPeople")
    }

    private var taggedSummary: String {
        let names = accounts.map(\.displayName)
        switch names.count {
        case 0: return "With friends"
        case 1: return "With \(names[0])"
        case 2: return "With \(names[0]) and \(names[1])"
        default: return "With \(names[0]), \(names[1]) and \(names.count - 2) more"
        }
    }
}

// MARK: - Hero

private struct SipDetailHero: View {
    let model: SipDetailContentModel
    @Binding var selectedPhotoIndex: Int
    let onPhotoTap: (Int) -> Void
    @State private var coverMeasurement: (key: String, ratio: CGFloat)?

    var body: some View {
        if model.photos.isEmpty {
            ZStack {
                Color.sandBeige
                Image(MugsyCatalogPose.journalKeeper.assetName)
                    .resizable().scaledToFit()
                    .frame(height: 152)
                    .accessibilityLabel(model.usesMugsyPhotoFallback ? "Oops, missed the photo" : "No sip photo")
            }
            .frame(height: 180)
        } else {
            Color.creamWhite
                .aspectRatio(coverRatio, contentMode: .fit)
                .overlay {
                    TabView(selection: $selectedPhotoIndex) {
                        ForEach(Array(model.photos.enumerated()), id: \.offset) { index, source in
                            SipDetailPhoto(source: source, reportsImageSize: true)
                                .environment(\.mugshotImageSizeReporter, { size in
                                    guard index == 0, size.width > 0, size.height > 0 else { return }
                                    let key = source.postMediaSource.cacheKey
                                    let ratio = MugshotPostAspectRatioPolicy.ratio(for: size)
                                    guard coverMeasurement?.key != key || abs(coverRatio - ratio) > 0.001 else { return }
                                    MugshotPostAspectRatioCache.shared.store(ratio, for: key)
                                    coverMeasurement = (key, ratio)
                                })
                                .tag(index)
                                .contentShape(Rectangle())
                                .onTapGesture { onPhotoTap(index) }
                                .accessibilityElement(children: .combine)
                                .accessibilityAddTraits(.isButton)
                                .accessibilityIdentifier("sip.detail.photo.\(index)")
                                .accessibilityHint("Open photo \(index + 1) of \(model.photos.count) full screen")
                                .accessibilityAction { onPhotoTap(index) }
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                }
        }
    }

    // One stable pager height keeps the caption and actions still as pages change.
    // Each page fits its original aspect ratio inside the cover’s frame.
    private var coverRatio: CGFloat {
        guard let key = model.photos.first?.postMediaSource.cacheKey else {
            return MugshotPostAspectRatioPolicy.fallback
        }
        if let coverMeasurement, coverMeasurement.key == key { return coverMeasurement.ratio }
        return MugshotPostAspectRatioCache.shared.ratio(for: key) ?? MugshotPostAspectRatioPolicy.fallback
    }
}

private func sipDetailAsset(_ name: String) -> UIImage {
#if DEBUG
    if ProcessInfo.processInfo.arguments.contains("--ui-testing-sip-detail-friend"),
       let portrait = SavedAuditFixtures.portraitPhoto(named: name) { return portrait }
#endif
    return UIImage(named: name) ?? UIImage()
}

private struct SipDetailPhoto: View {
    let source: SipDetailPhotoSource
    var reportsImageSize = false
    @Environment(\.mugshotImageSizeReporter) private var reportImageSize

    var body: some View {
        switch source {
        case .local(let path):
            PhotoImageView(photoPath: path, contentMode: reportsImageSize ? .fit : .fill)
                .environment(\.mugshotImageSizeReporter, reportsImageSize ? reportImageSize : nil)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .clipped()
        case .remote(let url):
            RemotePhotoImageView(urlString: url, placeholderSystemName: "photo.on.rectangle", contentMode: reportsImageSize ? .fit : .fill)
                .environment(\.mugshotImageSizeReporter, reportsImageSize ? reportImageSize : nil)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .clipped()
        case .asset(let name):
            let asset = sipDetailAsset(name)
            Image(uiImage: asset)
                .resizable()
                .aspectRatio(contentMode: reportsImageSize ? .fit : .fill)
                .accessibilityLabel("Photo")
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .clipped()
                .onAppear {
                    guard reportsImageSize else { return }
                    reportImageSize?(asset.size)
                }
        }
    }
}

struct SipDetailPhotoViewer: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var motionOverride
    let presentation: SipDetailPhotoViewerPresentation
    @Environment(\.dismiss) private var dismiss
    @State private var selectedIndex: Int
    @State private var currentPhotoIsZoomed = false
    @State private var resetTokens: [Int: Int] = [:]

    init(presentation: SipDetailPhotoViewerPresentation) {
        self.presentation = presentation
        _selectedIndex = State(initialValue: presentation.initialIndex)
    }

    var body: some View {
        ZStack {
            Color.espressoBrown.ignoresSafeArea()

            VStack(spacing: 0) {
                ZStack {
                    Text("\(selectedIndex + 1) of \(presentation.photos.count)")
                        .font(.system(.subheadline, design: .default, weight: .semibold))
                        .foregroundStyle(Color.creamWhite)
                        .monospacedDigit()

                    HStack {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark")
                                .font(.system(.body, design: .default, weight: .bold))
                                .foregroundStyle(Color.creamWhite)
                                .frame(width: 44, height: 44)
                                .background(.black.opacity(0.22), in: Circle())
                        }
                        .accessibilityLabel("Close photo viewer")

                        Spacer()

                        if currentPhotoIsZoomed {
                            Button {
                                resetTokens[selectedIndex, default: 0] += 1
                            } label: {
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.system(.body, design: .default, weight: .bold))
                                    .foregroundStyle(Color.creamWhite)
                                    .frame(width: 44, height: 44)
                                    .background(.black.opacity(0.22), in: Circle())
                            }
                            .accessibilityLabel("Reset photo zoom")
                        }
                    }
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 60)

                TabView(selection: $selectedIndex) {
                    ForEach(Array(presentation.photos.enumerated()), id: \.element.id) { index, source in
                        SipDetailViewerPhoto(
                            source: source,
                            resetToken: resetTokens[index, default: 0],
                            onZoomStateChange: { isZoomed in
                                guard selectedIndex == index else { return }
                                currentPhotoIsZoomed = isZoomed
                            }
                        )
                            .tag(index)
                            .padding(.horizontal, 10)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                if presentation.photos.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(Array(presentation.photos.enumerated()), id: \.element.id) { index, source in
                                Button {
                                    withAnimation((motionOverride ?? reduceMotion) ? nil : DesignSystem.Motion.fast) {
                                        selectedIndex = index
                                    }
                                } label: {
                                    SipDetailPhoto(source: source)
                                        .frame(width: 58, height: 72)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .stroke(
                                                    index == selectedIndex ? Color.mugshotMint : Color.creamWhite.opacity(0.24),
                                                    lineWidth: index == selectedIndex ? 3 : 1
                                                )
                                        }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Show photo \(index + 1)")
                                .accessibilityAddTraits(index == selectedIndex ? .isSelected : [])
                            }
                        }
                        .padding(.horizontal, 18)
                    }
                    .frame(height: 88)
                }

                Text("\(presentation.drinkName)  ·  \(presentation.locationName)")
                    .font(.system(.footnote, design: .serif, weight: .regular))
                    .foregroundStyle(Color.creamWhite)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 16)
            }
        }
        .onChange(of: selectedIndex) { _, newIndex in
            currentPhotoIsZoomed = false
            resetTokens[newIndex, default: 0] += 1
        }
    }
}

private struct SipDetailViewerPhoto: View {
    let source: SipDetailPhotoSource
    let resetToken: Int
    let onZoomStateChange: (Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var motionOverride
    @State private var scale: CGFloat = 1
    @State private var settledScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var settledOffset: CGSize = .zero

    var body: some View {
        GeometryReader { proxy in
            photo
                .scaleEffect(scale)
                .offset(offset)
                .frame(width: proxy.size.width, height: proxy.size.height)
                .contentShape(Rectangle())
                .clipped()
                .simultaneousGesture(magnificationGesture(in: proxy.size))
                .highPriorityGesture(panGesture(in: proxy.size))
                .onTapGesture(count: 2) {
                    withAnimation((motionOverride ?? reduceMotion) ? nil : DesignSystem.Motion.base) {
                        if scale > 1.01 {
                            reset()
                        } else {
                            scale = 2.5
                            settledScale = 2.5
                            offset = .zero
                            settledOffset = .zero
                            onZoomStateChange(true)
                        }
                    }
                }
                .onChange(of: resetToken) { _, _ in
                    withAnimation((motionOverride ?? reduceMotion) ? nil : DesignSystem.Motion.fast) { reset() }
                }
        }
    }

    @ViewBuilder
    private var photo: some View {
        switch source {
        case .local(let path):
            PhotoImageView(photoPath: path, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .remote(let url):
            RemotePhotoImageView(
                urlString: url,
                placeholderSystemName: "photo.on.rectangle",
                contentMode: .fit
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .asset(let name):
            let asset = sipDetailAsset(name)
            Image(uiImage: asset)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func magnificationGesture(in size: CGSize) -> some Gesture {
        MagnificationGesture()
            .onChanged { value in
                scale = min(max(settledScale * value, 1), 5)
                offset = clamped(offset, in: size, at: scale)
                onZoomStateChange(scale > 1.01)
            }
            .onEnded { _ in
                if scale < 1.05 {
                    reset()
                } else {
                    settledScale = scale
                    offset = clamped(offset, in: size, at: scale)
                    settledOffset = offset
                    onZoomStateChange(true)
                }
            }
    }

    private func panGesture(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: scale > 1.01 ? 0 : .greatestFiniteMagnitude)
            .onChanged { value in
                guard scale > 1.01 else { return }
                let proposed = CGSize(
                    width: settledOffset.width + value.translation.width,
                    height: settledOffset.height + value.translation.height
                )
                offset = clamped(proposed, in: size, at: scale)
            }
            .onEnded { _ in
                guard scale > 1.01 else { return }
                settledOffset = clamped(offset, in: size, at: scale)
                offset = settledOffset
            }
    }

    private func clamped(_ proposed: CGSize, in size: CGSize, at scale: CGFloat) -> CGSize {
        let maxX = max(0, size.width * (scale - 1) / 2)
        let maxY = max(0, size.height * (scale - 1) / 2)
        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }

    private func reset() {
        scale = 1
        settledScale = 1
        offset = .zero
        settledOffset = .zero
        onZoomStateChange(false)
    }
}

// MARK: - Content sections

private struct SipDetailActionDock: View {
    let capabilities: SipDetailCapabilities
    let model: SipDetailContentModel
    let isWorking: Bool
    let people: [ReactionPeoplePage.Person]
    let onAction: (SipDetailAction) -> Void
    let onReactionPeople: () -> Void
    let onReaction: (PostReactionKind) -> Void
    var inline = false

    var body: some View {
        if inline {
            inlineActions
        } else {
            dock
        }
    }

    private var inlineActions: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 14) {
                if capabilities.dockActions.contains(.like) { actionControl(.like) }
                if capabilities.dockActions.contains(.comment) { actionControl(.comment) }
                Spacer(minLength: 0)
                if capabilities.dockActions.contains(.saveCafe) { actionControl(.saveCafe) }
            }
            if let count = model.reactionState?.totalCount, count > 0 {
                Button(action: onReactionPeople) {
                    HStack(spacing: 10) {
                        if !people.isEmpty {
                            HStack(spacing: -6) {
                                ForEach(people.prefix(3)) { person in
                                    MugshotAvatar(name: person.display_name, size: 24, imageURL: person.avatar_url)
                                        .overlay(Circle().strokeBorder(Color.creamWhite, lineWidth: 1.5))
                                }
                            }
                        }
                        Text(reactionLine(count))
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Color.roastBrown)
                            .multilineTextAlignment(.leading)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sip.detail.reactionPeople")
            }
        }
    }

    private func reactionLine(_ count: Int) -> String {
        guard let name = people.first?.display_name.split(whereSeparator: \.isWhitespace).first else {
            return MugshotCount.reactions(count)
        }
        return count == 1 ? "\(name) reacted" : "\(name) and \(count - 1) more reacted"
    }

    private var dock: some View {
        HStack(spacing: 4) {
            if capabilities.isOwner {
                ownerActions
            } else {
                viewerActions
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Color.espressoBrown)
        .padding(.horizontal, 7)
        .padding(.vertical, 7)
        .mugshotGlassSurface(radius: 30)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    @ViewBuilder
    private var ownerActions: some View {
        if capabilities.dockActions.contains(.repeatSip) {
            secondaryButton(.repeatSip, title: "Log again", icon: "arrow.clockwise")
        } else if capabilities.dockActions.contains(.comment) {
            secondaryButton(.comment, title: "Comments", icon: "bubble.left")
        }
        if capabilities.dockActions.contains(.saveCafe) {
            actionControl(.saveCafe)
        }
        if capabilities.dockActions.contains(.edit) {
            primaryButton(.edit, title: "Edit sip", icon: "pencil")
        }
    }

    @ViewBuilder
    private var viewerActions: some View {
        if capabilities.dockActions.contains(.like) {
            actionControl(.like)
        }
        if let state = model.reactionState, state.totalCount > 0 {
            Button(action: onReactionPeople) {
                ViewThatFits(in: .horizontal) {
                    if !people.isEmpty {
                        HStack(spacing: -7) {
                            ForEach(people) { person in
                                MugshotAvatar(name: person.display_name, size: 25, imageURL: person.avatar_url)
                                    .overlay(Circle().strokeBorder(Color.foamWhite, lineWidth: 1.5))
                            }
                        }
                        .fixedSize()
                    }
                    Image(systemName: "person.2.fill")
                        .foregroundStyle(Color.mugshotSageText)
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("See all \(state.totalCount) reactions")
            .accessibilityIdentifier("sip.detail.reactionPeople")
        }
        Spacer(minLength: 0)
        if capabilities.dockActions.contains(.comment) {
            actionControl(.comment)
        }
        if capabilities.dockActions.contains(.saveCafe) {
            Spacer(minLength: 0)
            primaryButton(.saveCafe, title: model.isCafeSaved ? "Saved" : "Save cafe",
                          icon: model.isCafeSaved ? "bookmark.fill" : "bookmark")
        }
    }

    private func secondaryButton(_ action: SipDetailAction, title: String, icon: String) -> some View {
        Button { onAction(action) } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.body.weight(.medium))
                ViewThatFits(in: .horizontal) {
                    Text(title).fixedSize()
                    Color.clear.frame(width: 0, height: 0)
                }
                if action == .comment {
                    Text("\(model.comments.count)").monospacedDigit().foregroundStyle(Color.roastBrown)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(SipDetailPressButtonStyle())
        .disabled(isWorking)
        .accessibilityLabel(action == .comment ? accessibilityLabel(.comment) : title)
    }

    private func primaryButton(_ action: SipDetailAction, title: String, icon: String) -> some View {
        Button { onAction(action) } label: {
            HStack(spacing: 7) {
                Image(systemName: icon)
                Text(title).lineLimit(1).minimumScaleFactor(0.80)
            }
            .foregroundStyle(Color.espressoBrown)
            .padding(.horizontal, 8)
            .frame(minWidth: 44, maxWidth: capabilities.isOwner ? 132 : 126, minHeight: 44)
            .background(Color.mugshotMint, in: Capsule())
        }
        .buttonStyle(SipDetailPressButtonStyle())
        .disabled(isWorking)
        .accessibilityLabel(action == .saveCafe ? accessibilityLabel(.saveCafe) : title)
    }

    @ViewBuilder
    private func actionControl(_ action: SipDetailAction) -> some View {
        if action == .like, model.reactionState != nil {
            Menu {
                ForEach(PostReactionKind.allCases) { reaction in
                    Button {
                        onReaction(reaction)
                    } label: {
                        Label(reaction.title, systemImage: reaction.systemImage)
                    }
                }
            } label: {
                SipDetailDockLabel(
                    action: action,
                    isActive: isActive(action),
                    value: displayValue(for: action),
                    reaction: model.reactionState?.viewerReaction,
                    inline: inline
                )
            } primaryAction: {
                onAction(action)
            }
            .buttonStyle(SipDetailPressButtonStyle())
            .disabled(isWorking)
            .accessibilityLabel(accessibilityLabel(action))
            .accessibilityHint("Long press to choose Like, Love, Laugh, or Yummy")
            .accessibilityAction(named: Text("React with Like")) { onReaction(.like) }
            .accessibilityAction(named: Text("React with Love")) { onReaction(.love) }
            .accessibilityAction(named: Text("React with Laugh")) { onReaction(.laugh) }
            .accessibilityAction(named: Text("React with Yummy")) { onReaction(.yummy) }
        } else {
            Button {
                onAction(action)
            } label: {
                SipDetailDockLabel(
                    action: action,
                    isActive: isActive(action),
                    value: displayValue(for: action),
                    reaction: model.reactionState?.viewerReaction,
                    inline: inline
                )
            }
            .buttonStyle(SipDetailPressButtonStyle())
            .disabled(isWorking)
            .accessibilityLabel(accessibilityLabel(action))
        }
    }

    private func displayValue(for action: SipDetailAction) -> String? {
        if inline {
            switch action {
            case .like: return model.likeCount == 0 ? "Like" : "\(model.likeCount)"
            case .comment: return model.comments.isEmpty ? "Reply" : (model.comments.count == 1 ? "1 reply" : "\(model.comments.count) replies")
            case .saveCafe: return model.isCafeSaved ? "Saved" : "Save cafe"
            default: return nil
            }
        }
        switch action {
        case .like where model.likeCount > 0:
            return "\(model.likeCount)"
        case .comment where !model.comments.isEmpty:
            return "\(model.comments.count)"
        default:
            return nil
        }
    }

    private func isActive(_ action: SipDetailAction) -> Bool {
        switch action {
        case .like: model.isLiked
        case .saveCafe: model.isCafeSaved
        default: false
        }
    }

    private func accessibilityLabel(_ action: SipDetailAction) -> String {
        switch action {
        case .like where model.isLiked: "Remove reaction, \(MugshotCount.reactions(model.likeCount))"
        case .like: "Like sip, \(MugshotCount.reactions(model.likeCount))"
        case .comment: "Comment, \(MugshotCount.comments(model.comments.count))"
        case .saveCafe where model.isCafeSaved: "Cafe saved"
        case .recommend: "Recommend this sip"
        default: action.title
        }
    }
}

struct SipDetailDockLabel: View {
    let action: SipDetailAction
    let isActive: Bool
    let value: String?

    var reaction: PostReactionKind? = nil
    var inline = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: activeSystemImage)
                .font(.system(size: 22, weight: .medium))
            if let value {
                ViewThatFits(in: .horizontal) {
                    Text(value).font(inline ? .subheadline.weight(.medium) : .system(size: 13, weight: .semibold))
                        .monospacedDigit().fixedSize()
                    if inline, let number = Int(value.prefix(while: \.isNumber)) {
                        Text("\(number)").font(.footnote.weight(.medium)).fixedSize()
                    }
                    Color.clear.frame(width: 0, height: 0)
                }
            }
        }
        .foregroundStyle(isActive ? Color.mugshotSageText : Color.espressoBrown)
        .frame(minWidth: 44, minHeight: 44)
        .padding(.horizontal, inline || value == nil ? 0 : 5)
        .contentShape(Rectangle())
    }

    private var activeSystemImage: String {
        guard isActive else { return action.systemImage }
        switch action {
        case .like: return reaction?.systemImage ?? "heart.fill"
        case .saveCafe: return "bookmark.fill"
        default: return action.systemImage
        }
    }
}

private struct SipDetailPressButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .background(
                configuration.isPressed ? Color.mugshotMint.opacity(0.16) : .clear,
                in: Capsule()
            )
            .animation(MugshotMotion.animation(MugshotMotion.response, reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

private struct SipSocialProofSection: View {
    let model: SipDetailContentModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(model.reactions) { reaction in
                    Label("\(reaction.title) \(reaction.count)", systemImage: reaction.systemImage)
                        .font(.system(.caption, design: .default, weight: .semibold))
                        .foregroundStyle(Color.roastBrown)
                        .padding(.horizontal, 11)
                        .frame(minHeight: 34)
                        .background(Color.sandBeige.opacity(0.58), in: Capsule())
                    }
                }
        }
        .padding(.bottom, 16)
        .overlay(alignment: .bottom) { Divider().foregroundStyle(Color.mugshotLine) }
        .accessibilityElement(children: .contain)
    }
}

private struct SipTasteEvidenceSection: View {
    let model: SipDetailContentModel
    @State private var explainingScore = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var responses: [SipSensoryResponseSnapshot] {
        model.sensorySnapshot?.responses.filter { $0.state != .notAsked && $0.state != .skipped } ?? []
    }

    var body: some View {
        VStack(spacing: 0) {
            heading
            Rectangle()
                .fill(Color.clear)
                .frame(height: 0)
                .overlay {
                    ReceiptPerforation()
                        .stroke(Color.mugshotSage.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
                .overlay(alignment: .leading) { notch.offset(x: -8) }
                .overlay(alignment: .trailing) { notch.offset(x: 8) }
            VStack(spacing: 0) {
                if model.sipScore > 0 || !model.ratings.isEmpty || !responses.isEmpty {
                    SipRatingDisclosure(
                        title: "Sip",
                        icon: "cup.and.saucer.fill",
                        score: model.sipScore,
                        ratings: model.ratings,
                        responses: responses
                    )
                }
                if model.contextScore != nil || !model.contextRatings.isEmpty {
                    Divider()
                    SipRatingDisclosure(
                        title: model.contextRatingLabel ?? "Setting",
                        icon: model.contextRatingLabel == "Cafe" ? "storefront.fill" : "mappin.and.ellipse",
                        score: model.contextScore,
                        ratings: model.contextRatings,
                        responses: []
                    )
                }
            }
            .padding(.horizontal, 16)
        }
        .foregroundStyle(Color.espressoBrown)
        .background(Color.foamWhite)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: Color.espressoBrown.opacity(0.06), radius: 10, y: 4)
    }

    private var notch: some View {
        Circle().fill(Color.creamWhite).frame(width: 16, height: 16)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    explainingScore.toggle()
                }
            } label: {
                HStack(spacing: 9) {
                    MugshotScoreStamp()
                    Text("Mugshot score")
                        .font(.system(.title3, design: .serif))
                        .tracking(-0.6)
                        .multilineTextAlignment(.leading)
                    Image(systemName: "info.circle")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.mugshotSageText)
                    Spacer(minLength: 0)
                    Text(model.score, format: .number.precision(.fractionLength(1)))
                        .font(.system(.largeTitle, design: .serif))
                        .foregroundStyle(Color.mugshotSageText)
                        .fixedSize()
                }
                .padding(.horizontal, 15)
                .frame(minHeight: 82)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Mugshot score \(model.score.formatted(.number.precision(.fractionLength(1)))). How it’s calculated")
            .accessibilityIdentifier("sip.detail.taste.toggle")
            .accessibilityValue(explainingScore ? "Expanded" : "Collapsed")
            if explainingScore {
                Text(explanation)
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 16)
            }
        }
        .background(Color.mugshotMint.opacity(0.38))
    }

    private var explanation: String {
        if model.contextScore != nil {
            let context = model.contextRatingLabel?.lowercased() ?? "setting"
            return "The sip and \(context) ratings count equally. Their average is rounded to one decimal place."
        }
        return model.score == model.sipScore
            ? "The sip rating is the Mugshot score for this entry."
            : "This sip has a recorded Mugshot score. The separate setting rating is unavailable."
    }
}

private struct ReceiptPerforation: Shape {
    func path(in rect: CGRect) -> Path {
        Path { line in
            line.move(to: CGPoint(x: rect.minX, y: rect.midY))
            line.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

private struct SipRatingDisclosure: View {
    let title: String
    let icon: String
    let score: Double?
    let ratings: [SipDetailRatingItem]
    let responses: [SipSensoryResponseSnapshot]
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hasEvidence: Bool { !ratings.isEmpty || !responses.isEmpty }

    private var descriptors: String {
        let sensory = responses.flatMap(\.descriptors).map(\.displayedTitle)
        return (sensory.isEmpty ? ratings.map(\.name) : sensory)
            .sensoryUnique.prefix(2).joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasEvidence {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        expanded.toggle()
                    }
                } label: {
                    row
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sip.detail.rating.\(title.lowercased())")
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            } else {
                row
            }
            if expanded {
                VStack(alignment: .leading, spacing: 11) {
                    ForEach(responses) { response in
                        SipSensoryResponseDetail(response: response)
                    }
                    ForEach(Array(ratings.enumerated()), id: \.offset) { _, rating in
                        HStack(spacing: 12) {
                            Text(rating.name)
                                .frame(minWidth: 86, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                            ProgressView(value: min(max(rating.score, 0), 5), total: 5)
                                .tint(Color.mugshotSage)
                                .accessibilityHidden(true)
                            Text(rating.score, format: .number.precision(.fractionLength(1)))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                        }
                        .font(.footnote)
                        .foregroundStyle(Color.roastBrown)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.bottom, 17)
                .transition(.opacity)
            }
        }
    }

    private var row: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.callout.weight(.medium))
                .foregroundStyle(Color.mugshotSageText)
                .frame(width: 34, height: 34)
                .background(Color.mugshotMint.opacity(0.22), in: RoundedRectangle(cornerRadius: 11))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.semibold))
                if !descriptors.isEmpty {
                    Text(descriptors).font(.footnote).foregroundStyle(Color.roastBrown)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let score, score > 0 {
                Text(score, format: .number.precision(.fractionLength(1)))
                    .font(.headline).monospacedDigit()
                    .foregroundStyle(Color.mugshotSageText)
                    .fixedSize()
            }
            if hasEvidence {
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(expanded ? 180 : 0))
                    .foregroundStyle(Color.roastBrown)
            }
        }
        .padding(.vertical, 10)
        .frame(minHeight: 73)
        .contentShape(Rectangle())
    }
}

private struct SipSensoryResponseDetail: View {
    let response: SipSensoryResponseSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(response.displayedCriterionTitle)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Color.espressoBrown)
                Spacer(minLength: 10)
                Text(stateLabel)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(response.state == .observed ? Color.mugshotSage : Color.tertiaryText)
            }

            if !detailParts.isEmpty {
                Text(detailParts.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Color.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var stateLabel: String {
        switch response.state {
        case .notAsked: return "Unanswered"
        case .skipped: return "Skipped"
        case .notPresent: return "Not present"
        case .unsure: return "Not sure yet"
        case .observed: return "Observed"
        case .notRelevant: return "Not relevant"
        }
    }

    private var detailParts: [String] {
        var parts = response.descriptors.map(\.displayedTitle)
        parts.append(contentsOf: response.selectedChoices.map(\.displayedLabel))
        if let customText = response.customText?.remoteTrimmedNonEmpty {
            parts.append(customText)
        }
        if let intensity = response.intensity {
            let label = response.displayedScaleAnchors
                .first(where: { $0.value == intensity.level })?.displayedLabel
                ?? "Intensity \(intensity.level)"
            parts.append(label)
        }
        if let duration = response.duration {
            parts.append(duration.title)
        }
        if let preference = response.preference {
            parts.append(preference.title)
        }
        if let quality = response.qualityImpression {
            parts.append("Personal style impression \(quality.value) of 5")
        }
        if let confidence = response.confidence {
            parts.append(confidence.title)
        }
        return parts.sensoryUnique
    }
}

private extension Array where Element == String {
    var sensoryUnique: [String] {
        var seen: Set<String> = []
        return filter { seen.insert($0).inserted }
    }
}

private struct SipConversationSection: View {
    let comments: [SipDetailCommentModel]
    let ownerReactionCount: Int
    let onReactionPeople: () -> Void
    let canComment: Bool
    let onReply: (UUID) -> Void
    let onCompose: () -> Void
    let onMention: (UUID) -> Void
    let onAuthor: (UUID) -> Void
    let onCommentAction: (UUID, SipDetailCommentAction) -> Void
    let postAuthor: String?

    private var threadedComments: [SipDetailThreadedComment] {
        SipDetailCommentThreading.ordered(comments)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: postAuthor == nil ? 16 : 10) {
            if postAuthor != nil { Divider() }
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Text(postAuthor == nil ? "Comments" : "Replies")
                    .font(.system(.title2, design: .serif))
                    .accessibilityAddTraits(.isHeader)
                if postAuthor == nil {
                    Text("\(comments.count)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.roastBrown)
                }
                Spacer(minLength: 0)
                if ownerReactionCount > 0 {
                    Button(action: onReactionPeople) {
                        Label(MugshotCount.reactions(ownerReactionCount), systemImage: "heart")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.mugshotSageText)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("sip.detail.reactionPeople")
                }
            }

            if !comments.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(threadedComments.enumerated()), id: \.element.id) { index, threaded in
                        SipDetailCommentRow(
                            comment: threaded.comment,
                            depth: threaded.depth,
                            onReply: onReply,
                            onMention: onMention,
                            onAuthor: onAuthor,
                            onAction: onCommentAction
                        )
                        if index < threadedComments.count - 1 {
                            Divider().foregroundStyle(Color.mugshotLine)
                                .padding(.leading, threaded.depth == 0 ? 0 : 30)
                        }
                    }
                }
            }

            if let postAuthor, canComment {
                if comments.isEmpty {
                    Text("Be the first to reply.").font(.footnote).foregroundStyle(Color.roastBrown)
                }
                Divider()
                Button(action: onCompose) {
                    HStack(spacing: 8) {
                        Text(postAuthor.isEmpty ? "Write a reply…" : "Reply to \(postAuthor)…")
                            .foregroundStyle(Color.roastBrown)
                            .padding(.horizontal, 14)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 19))
                            .overlay(RoundedRectangle(cornerRadius: 19).stroke(Color.mugshotLine))
                        Image(systemName: "arrow.up")
                            .foregroundStyle(Color.foamWhite)
                            .frame(width: 44, height: 44)
                            .background(Color.mugshotSage, in: Circle())
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("Add a thought")
            } else if canComment {
                Button(action: onCompose) {
                    HStack(spacing: 10) {
                        Image(systemName: "bubble.right")
                        Text("Add a comment…")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "arrow.up.circle.fill")
                            .foregroundStyle(Color.mugshotSageText)
                    }
                    .font(.system(.body, design: .default, weight: .semibold))
                    .foregroundStyle(Color.espressoBrown)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 50)
                    .background(Color.creamWhite)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.mugshotLine, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("Add a thought")
            }
        }
    }
}

private struct SipDetailCommentRow: View {
    let comment: SipDetailCommentModel
    let depth: Int
    let onReply: (UUID) -> Void
    let onMention: (UUID) -> Void
    let onAuthor: (UUID) -> Void
    let onAction: (UUID, SipDetailCommentAction) -> Void

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if depth > 0 {
                VStack(spacing: 2) {
                    Rectangle()
                        .fill(Color.mugshotMint.opacity(0.75))
                        .frame(width: 2, height: 20)
                    Image(systemName: "arrow.turn.down.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.mugshotSageText)
                }
                .frame(width: 18)
                .accessibilityHidden(true)
            }

            Button { if let id = comment.authorID { onAuthor(id) } } label: {
                MugshotAvatar(name: comment.authorName, size: 36, imageURL: comment.avatarURL)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(comment.authorID == nil)
            .accessibilityLabel("Open \(comment.authorName)'s profile")

            VStack(alignment: .leading, spacing: 5) {
                let heading = textSize >= .xxLarge
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                heading {
                    Button { if let id = comment.authorID { onAuthor(id) } } label: {
                        Text(comment.authorName)
                            .font(.subheadline.weight(.semibold))
                            .multilineTextAlignment(.leading)
                            .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(comment.authorID == nil)
                    Text(comment.timestamp)
                        .font(.caption2)
                        .foregroundStyle(Color.roastBrown)
                    if textSize < .xxLarge { Spacer(minLength: 8) }
                    if !comment.actions.isEmpty {
                        Menu {
                            ForEach(comment.actions) { action in
                                Button(role: action.isDestructive ? .destructive : nil) {
                                    onAction(comment.id, action)
                                } label: {
                                    Label(action.title, systemImage: action.systemImage)
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 14, weight: .bold))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Actions for \(comment.authorName)’s comment")
                    }
                }
                Text(comment.styledText ?? AttributedString(comment.text))
                    .font(.body)
                    .foregroundStyle(Color.espressoBrown)
                    .fixedSize(horizontal: false, vertical: true)
                    .tint(Color.mugshotSageText)
                    .environment(\.openURL, OpenURLAction { url in
                        guard url.scheme == "mugshot-mention",
                              let userID = UUID(uuidString: url.lastPathComponent) else {
                            return .systemAction
                        }
                        onMention(userID)
                        return .handled
                    })
                if comment.canReply {
                    Button {
                        onReply(comment.id)
                    } label: {
                        Text("Reply")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.mugshotSageText)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 14)
        .padding(.leading, depth > 0 ? 12 : 0)
    }
}

private struct SipDetailComposerBar: View {
    @Binding var text: String
    let replyingToUsername: String?
    let isWorking: Bool
    let mentionSuggestions: [SipDetailMentionSuggestion]
    let mentionTokens: [String]
    let focus: FocusState<Bool>.Binding
    let onCancelReply: () -> Void
    let onSelectMention: (UUID) -> Void
    let onMinimize: () -> Void
    let onSubmit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let replyingToUsername {
                HStack {
                    Text("Replying to \(replyingToUsername)")
                        .font(.system(.caption, design: .default, weight: .semibold))
                        .foregroundStyle(Color.mugshotSageText)
                    Spacer()
                    Button(action: onCancelReply) {
                        Text("Cancel")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.espressoBrown)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                }
            }

            if !mentionSuggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(mentionSuggestions) { suggestion in
                            Button {
                                onSelectMention(suggestion.id)
                            } label: {
                                HStack(spacing: 8) {
                                    MugshotAvatar(
                                        name: suggestion.displayName,
                                        size: 30,
                                        imageURL: suggestion.avatarURL
                                    )
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(suggestion.displayName)
                                            .font(.system(.caption, design: .default, weight: .bold))
                                            .foregroundStyle(Color.espressoBrown)
                                        Text("@\(suggestion.username)")
                                            .font(.caption2)
                                            .foregroundStyle(Color.secondaryText)
                                    }
                                    if suggestion.isFriend {
                                        Image(systemName: "person.2.fill")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(Color.mugshotSageText)
                                            .accessibilityLabel("Friend")
                                    }
                                }
                                .padding(.horizontal, 9)
                                .frame(minHeight: 44)
                                .background(Color.creamWhite, in: Capsule())
                                .overlay(Capsule().stroke(Color.mugshotLine, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            HStack(alignment: .bottom, spacing: 6) {
                Button(action: onMinimize) {
                    Image(systemName: "chevron.down")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.espressoBrown)
                        .frame(width: 44, height: 46)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Minimize comment")
                .accessibilityHint("Keeps your draft while you use the sip actions")

                ZStack(alignment: .topLeading) {
                    SipDetailMentionComposerField(
                        text: $text,
                        mentionTokens: mentionTokens,
                        isFocused: focus.wrappedValue,
                        onFocusChange: { focus.wrappedValue = $0 },
                        onSubmit: onSubmit
                    )
                    if text.isEmpty {
                        Text("Add a thought")
                            .font(.body)
                            .foregroundStyle(Color.secondaryText.opacity(0.72))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 12)
                            .allowsHitTesting(false)
                    }
                }
                .frame(minHeight: 46)
                .background(Color.creamWhite)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.mugshotLine, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                Button(action: onSubmit) {
                    Image(systemName: isWorking ? "hourglass" : "arrow.up")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Color.creamWhite)
                        .frame(width: 46, height: 46)
                        .background(Color.mugshotSageText, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(text.remoteTrimmedNonEmpty == nil || isWorking)
                .opacity(text.remoteTrimmedNonEmpty == nil ? 0.45 : 1)
                .accessibilityLabel("Post comment")
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Divider() }
    }
}

enum SipDetailComposerFocusAction: Equatable {
    case none
    case focus
    case blur
}

enum SipDetailComposerFocusPolicy {
    static func action(
        isFocusRequested: Bool,
        wasFocusRequested: Bool,
        isFirstResponder: Bool
    ) -> SipDetailComposerFocusAction {
        if isFocusRequested, !isFirstResponder {
            return .focus
        }
        if !isFocusRequested, wasFocusRequested, isFirstResponder {
            return .blur
        }
        return .none
    }
}

private struct SipDetailMentionComposerField: UIViewRepresentable {
    @Binding var text: String
    let mentionTokens: [String]
    let isFocused: Bool
    let onFocusChange: (Bool) -> Void
    let onSubmit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.isScrollEnabled = false
        view.textContainerInset = UIEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        view.textContainer.lineFragmentPadding = 0
        view.returnKeyType = .send
        view.adjustsFontForContentSizeCategory = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        applyStyles(to: view)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        let selection = view.selectedRange
        if view.text != text {
            view.text = text
        }
        applyStyles(to: view)
        view.selectedRange = NSRange(
            location: min(selection.location, (view.text as NSString).length),
            length: 0
        )

        let focusAction = SipDetailComposerFocusPolicy.action(
            isFocusRequested: isFocused,
            wasFocusRequested: context.coordinator.wasFocusRequested,
            isFirstResponder: view.isFirstResponder
        )
        context.coordinator.wasFocusRequested = isFocused

        switch focusAction {
        case .focus:
            DispatchQueue.main.async { [weak view, weak coordinator = context.coordinator] in
                guard let view,
                      let coordinator,
                      coordinator.parent.isFocused,
                      !view.isFirstResponder else { return }
                view.becomeFirstResponder()
            }
        case .blur:
            view.resignFirstResponder()
        case .none:
            break
        }
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: UITextView,
        context: Context
    ) -> CGSize? {
        guard let width = proposal.width else { return nil }
        let measured = uiView.sizeThatFits(
            CGSize(width: width, height: .greatestFiniteMagnitude)
        )
        return CGSize(width: width, height: min(max(measured.height, 46), 112))
    }

    private func applyStyles(to view: UITextView) {
        let source = view.text ?? ""
        let selectedRange = view.selectedRange
        let bodyFont = UIFont.preferredFont(forTextStyle: .body)
        let fullRange = NSRange(location: 0, length: (source as NSString).length)
        let bodyAttributes: [NSAttributedString.Key: Any] = [
            .font: bodyFont,
            .foregroundColor: UIColor(Color.espressoBrown)
        ]

        view.textStorage.beginEditing()
        if fullRange.length > 0 {
            view.textStorage.setAttributes(bodyAttributes, range: fullRange)
        }

        for token in mentionTokens
        where MentionTextFormatter.containsAccountBackedToken(token, in: source) {
            let escaped = NSRegularExpression.escapedPattern(for: token)
            guard let expression = try? NSRegularExpression(
                pattern: "(?<![\\p{L}\\p{N}_])\(escaped)(?![\\p{L}\\p{N}_])",
                options: [.caseInsensitive]
            ) else { continue }
            for match in expression.matches(in: source, range: fullRange) {
                view.textStorage.addAttributes([
                    .font: UIFont.systemFont(ofSize: bodyFont.pointSize, weight: .bold),
                    .foregroundColor: UIColor(Color.mugshotMint)
                ], range: match.range)
            }
        }
        view.textStorage.endEditing()

        view.typingAttributes = bodyAttributes
        view.selectedRange = selectedRange
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: SipDetailMentionComposerField
        var wasFocusRequested = false

        init(parent: SipDetailMentionComposerField) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            parent.onFocusChange(true)
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            parent.onFocusChange(false)
        }

        func textView(
            _ textView: UITextView,
            shouldChangeTextIn range: NSRange,
            replacementText text: String
        ) -> Bool {
            guard text == "\n" else { return true }
            parent.onSubmit()
            return false
        }
    }
}

// MARK: - Loading, error, edit, and delete surfaces

struct SipDetailLoadingView: View {
    @State private var shimmerOffset: CGFloat = -1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 18) {
            RoundedRectangle(cornerRadius: 0)
                .fill(Color.sandBeige.opacity(0.72))
                .frame(height: 420)
                .overlay(shimmer)

            VStack(alignment: .leading, spacing: 12) {
                skeleton(width: 0.82, height: 28)
                skeleton(width: 0.64, height: 28)
                skeleton(width: 0.48, height: 16)
                HStack(spacing: 10) {
                    ForEach(0..<4, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Color.sandBeige.opacity(0.7))
                            .frame(height: 66)
                    }
                }
            }
            .padding(.horizontal, 20)
            Spacer()
        }
        .background(Color.creamWhite)
        .ignoresSafeArea(edges: .top)
        .accessibilityLabel("Loading sip")
        .onAppear {
            if reduceMotion {
                shimmerOffset = 0
            } else {
                withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) {
                    shimmerOffset = 1
                }
            }
        }
    }

    private var shimmer: some View {
        LinearGradient(
            colors: [.clear, Color.mugshotMint.opacity(0.28), .clear],
            startPoint: .leading,
            endPoint: .trailing
        )
        .offset(x: shimmerOffset * 360)
        .clipped()
    }

    private func skeleton(width: CGFloat, height: CGFloat) -> some View {
        GeometryReader { geometry in
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.sandBeige.opacity(0.72))
                .frame(width: geometry.size.width * width, height: height)
        }
        .frame(height: height)
    }
}

struct SipDetailErrorView: View {
    let message: String
    let onRetry: () -> Void
    let onClose: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "exclamationmark.icloud")
                    .font(.system(size: 48, weight: .light))
                    .foregroundStyle(Color.red.opacity(0.78))
                Text("Couldn’t load this sip")
                    .font(.system(.title2, design: .default, weight: .bold))
                    .foregroundStyle(Color.espressoBrown)
                    .accessibilityAddTraits(.isHeader)
                Text(message)
                    .font(.body)
                    .foregroundStyle(Color.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                Button("Try again", action: onRetry)
                    .buttonStyle(PrimaryButtonStyle())
                    .frame(minHeight: 50)
                Button("Close", action: onClose)
                    .font(.system(.body, design: .default, weight: .semibold))
                    .foregroundStyle(Color.mugshotSageText)
                    .frame(minHeight: 44)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.creamWhite)
    }
}

struct SipDeleteConfirmationSheet: View {
    let isDeleting: Bool
    let errorMessage: String?
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "trash")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.red)
                .frame(width: 46, height: 46)
                .background(Color.red.opacity(0.10), in: Circle())
            Text("Delete this sip?")
                .font(.system(.title2, design: .default, weight: .bold))
                .foregroundStyle(Color.espressoBrown)
            Text("This permanently removes the sip, photos, comments, and reactions. This cannot be undone.")
                .font(.callout)
                .foregroundStyle(Color.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let errorMessage {
                Text(errorMessage)
                    .font(.system(.footnote, design: .default, weight: .semibold))
                    .foregroundStyle(Color.red)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("sip.delete.error")
            }
            Button(role: .destructive, action: onDelete) {
                HStack {
                    if isDeleting { ProgressView().tint(.white) }
                    Text("Delete Sip")
                        .frame(maxWidth: .infinity)
                }
                .font(.system(.body, design: .default, weight: .bold))
                .foregroundStyle(.white)
                .frame(height: 50)
                .background(Color.red, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .disabled(isDeleting)
            Button("Cancel") { dismiss() }
                .font(.system(.body, design: .default, weight: .semibold))
                .foregroundStyle(Color.espressoBrown)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(Color.creamWhite)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.mugshotLine, lineWidth: 1)
                )
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 18)
        .background(Color.creamWhite)
    }
}

enum SipDetailEditSaveResult: Equatable {
    case success
    case failure(String)
}

struct SipDetailEditForm: View {
    let summary: SipDetailContentModel
    let allowsPrivateNoteEditing: Bool
    @State private var publicNote: String
    @State private var privateNote: String
    @State private var visibility: VisitVisibility
    @State private var isSaving = false
    @State private var errorMessage: String?
    let onSave: (String, String, VisitVisibility) async -> SipDetailEditSaveResult

    @Environment(\.dismiss) private var dismiss

    init(
        summary: SipDetailContentModel,
        initialVisibility: VisitVisibility,
        allowsPrivateNoteEditing: Bool,
        onSave: @escaping (String, String, VisitVisibility) async -> SipDetailEditSaveResult
    ) {
        self.summary = summary
        self.allowsPrivateNoteEditing = allowsPrivateNoteEditing
        self.onSave = onSave
        _publicNote = State(initialValue: summary.caption ?? "")
        _privateNote = State(initialValue: summary.privateNote ?? "")
        _visibility = State(initialValue: initialVisibility)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    SipEditSummaryRow(summary: summary)
                        .padding(.bottom, DesignSystem.Space.lg)

                    editSection(
                        title: "Caption",
                        helper: "Saved with the sip. Your journal notes stay separate.",
                        placeholder: "Write a caption",
                        identifier: "localEdit.caption",
                        text: $publicNote
                    )

                    if let captionValidationError {
                        Label(captionValidationError.localizedDescription, systemImage: "exclamationmark.circle")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.roastBrown)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 8)
                    }

                    Text("\(publicCaptionCount.formatted()) / \(SipCaptionPolicy.maximumLength.formatted())")
                        .font(.caption)
                        .foregroundStyle(Color.roastBrown)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.top, 6)

                    Divider().padding(.vertical, 20)

                    if allowsPrivateNoteEditing {
                        editSection(
                            title: "Private journal note",
                            helper: "Only visible to you",
                            placeholder: "What do you want to remember?",
                            identifier: "localEdit.privateNote",
                            text: $privateNote
                        )
                    } else {
                        Label(
                            "Your structured journal notes stay unchanged in this editor.",
                            systemImage: "lock.fill"
                        )
                        .font(.footnote)
                        .foregroundStyle(Color.secondaryText)
                    }

                    Divider().padding(.vertical, 20)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Post audience")
                            .font(.system(.caption, design: .default, weight: .bold))
                            .textCase(.uppercase)
                            .tracking(0.8)
                            .foregroundStyle(Color.mugshotSageText)
                        MugshotSegmentedControl(
                            options: [VisitVisibility.private, .friends, .everyone],
                            selection: $visibility,
                            title: { $0.rawValue },
                            accessibilityIdentifier: { "localEdit.audience.\($0.rawValue.lowercased())" }
                        )
                        Text(audienceExplanation)
                            .font(.subheadline)
                            .foregroundStyle(Color.roastBrown)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button(action: save) {
                        HStack {
                            if isSaving { ProgressView().tint(Color.mugshotSageText) }
                            Text(isSaving ? "Saving…" : "Save sip")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(isSaving || captionValidationError != nil)
                    .padding(.top, 24)
                }
                .padding(20)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
                .disabled(isSaving)
            }
            .scrollDismissesKeyboard(.interactively)
            // Keep the full field border clear of the 44 pt Done row,
            // including when the keyboard adds a prediction strip.
            .safeAreaPadding(.bottom, 44)
            .mugshotKeyboardControls()
            .safeAreaInset(edge: .top, spacing: 0) {
                if let errorMessage {
                    MugshotFormError(message: errorMessage, identifier: "localEdit.error")
                }
            }
            .background(Color.creamWhite)
            .tint(.mugshotSageText)
            .navigationTitle("Edit sip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                MugshotToolbarAction(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                MugshotToolbarAction(placement: .confirmationAction) {
                    Button(isSaving ? "Saving…" : "Save", action: save)
                        .disabled(isSaving || captionValidationError != nil)
                }
            }
        }
    }

    private var audienceExplanation: String {
        switch visibility {
        case .private: visibility.postAudienceExplanation
        case .friends: "Friends means confirmed friends. A shared sip can also appear on public profiles, depending on profile settings."
        case .everyone: "Everyone means public, including people outside your friends."
        }
    }

    private func editSection(
        title: String,
        helper: String,
        placeholder: String,
        identifier: String,
        text: Binding<String>
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title)
                .font(.system(.caption, design: .default, weight: .bold))
                .textCase(.uppercase)
                .tracking(0.8)
                .foregroundStyle(Color.mugshotSageText)
                .accessibilityAddTraits(.isHeader)
            TextField(placeholder, text: text, axis: .vertical)
                .lineLimit(3...6)
                .editSipField()
                .accessibilityLabel(title)
                .accessibilityIdentifier(identifier)
            Text(helper)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Color.roastBrown)
        }
    }

    private func save() {
        guard !isSaving else { return }
        guard let normalizedCaption = try? SipCaptionPolicy.validateAndNormalize(publicNote) else {
            errorMessage = captionValidationError?.localizedDescription
            return
        }
        isSaving = true
        errorMessage = nil
        Task { @MainActor in
            let result = await onSave(normalizedCaption, privateNote, visibility)
            isSaving = false
            switch result {
            case .success:
                dismiss()
            case .failure(let message):
                errorMessage = message
            }
        }
    }

    private var publicCaptionCount: Int {
        SipCaptionPolicy.characterCount(publicNote)
    }

    private var captionValidationError: SipCaptionValidationError? {
        SipCaptionPolicy.validationError(for: publicNote)
    }
}

private struct SipEditSummaryRow: View {
    let summary: SipDetailContentModel
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 14))
        layout {
            if let source = summary.photos.first {
                SipDetailPhoto(source: source)
                    .frame(width: 64, height: 82)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.sandBeige)
                    .frame(width: 64, height: 82)
                    .overlay(Image(systemName: "cup.and.saucer").foregroundStyle(Color.mugshotSageText))
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(summary.drinkName)
                    .font(.system(.title2, design: .serif, weight: .regular))
                    .foregroundStyle(Color.espressoBrown)
                    .fixedSize(horizontal: false, vertical: true)
                Text(summary.locationName)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Color.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Label("Edits stay on this device. Shared posts won’t change.", systemImage: "iphone")
                    .font(.footnote)
                    .foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Deterministic previews

#if DEBUG
extension SipDetailPresentation {
    static var previewOwner: SipDetailPresentation {
        let id = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--ui-testing-sip-detail-friend") { return previewFriend }
        let cover = arguments.contains("--preview-crop=portrait") ? "V3TastePassportBackdrop"
            : arguments.contains("--preview-crop=wide") ? "V3OrangeCreamsicleHeroV2" : "V3CreamyLatte"
        let content = SipDetailContentModel(
            id: id,
            authorName: "Your sip",
            authorUsername: "@joe",
            authorAvatarURL: nil,
            timestamp: "Jul 23, 2026",
            visibility: "Friends",
            drinkName: "Iced Pistachio Latte",
            locationName: "Nook Tiny Cafe & Market",
            locationSubtitle: "Charleston, SC",
            locationSystemImage: JournalEntryContext.cafe.systemImage,
            score: 4,
            sipScore: 3.8,
            contextScore: 4.2,
            caption: "Mid-work day pick me up at Nook! Support your local cafe.",
            sharedRawNote: nil,
            sharedRawNoteSections: [
                SipJournalNoteSection(title: "Sip", text: "Starts with a punchy pistachio flavor right off the bat. It settles into a coffee-forward aftertaste that lingers. The drink is creamy and uses quality dairy, which gives it the mouth-feel I enjoy."),
                SipJournalNoteSection(title: "Cafe", text: "This was a to-go order during a work call. Nook felt quiet and welcoming, the barista was kind, and the drink was ready quickly.")
            ],
            journalVisibility: "Friends",
            privateNote: nil,
            recipe: nil,
            taggedAccounts: [
                SipDetailTaggedAccount(
                    userID: UUID(uuidString: "22222222-2222-4222-8222-222222222222")!,
                    displayName: "Jamie",
                    username: "@jamie",
                    avatarURL: nil,
                    isCurrentUser: false
                ),
                SipDetailTaggedAccount(
                    userID: UUID(uuidString: "33333333-3333-4333-8333-333333333333")!,
                    displayName: "Marco",
                    username: "@marco",
                    avatarURL: nil,
                    isCurrentUser: false
                )
            ],
            photos: MugshotLaunchEnvironment.shouldShowSipDetailPhotoDesignQA
                ? [
                    .asset(cover),
                    .asset("V3QuietCafeCorner"),
                    .asset("V3OrangeCitrusDetail")
                ]
                : [],
            usesMugsyPhotoFallback: !MugshotLaunchEnvironment.shouldShowSipDetailPhotoDesignQA,
            ratings: [
                SipDetailRatingItem(name: "Flavor balance", score: 3.7),
                SipDetailRatingItem(name: "Mouth-feel", score: 4.2),
                SipDetailRatingItem(name: "Coffee finish", score: 4)
            ],
            contextRatingLabel: "Cafe",
            contextRatings: [
                SipDetailRatingItem(name: "Atmosphere", score: 4),
                SipDetailRatingItem(name: "Service", score: 4.5),
                SipDetailRatingItem(name: "Menu clarity", score: 3.5),
                SipDetailRatingItem(name: "Wait time", score: 4.5)
            ],
            sensorySnapshot: nil,
            reactions: [
                SipDetailReactionSummary(title: "Great find", systemImage: "sparkles", count: 3),
                SipDetailReactionSummary(title: "Want this", systemImage: "cup.and.saucer.fill", count: 2)
            ],
            comments: [
                SipDetailCommentModel(
                    id: UUID(uuidString: "44444444-4444-4444-8444-444444444444")!,
                    authorName: "Jamie",
                    username: "@jamie",
                    text: "That pistachio finish sounds so good.",
                    timestamp: "12m",
                    canReply: true
                ),
                SipDetailCommentModel(
                    id: UUID(uuidString: "55555555-5555-4555-8555-555555555555")!,
                    authorName: "Marco",
                    username: "@marco",
                    text: "Adding Nook to my list.",
                    timestamp: "9m",
                    canReply: true
                ),
                SipDetailCommentModel(
                    id: UUID(uuidString: "66666666-6666-4666-8666-666666666666")!,
                    parentID: UUID(uuidString: "44444444-4444-4444-8444-444444444444")!,
                    authorName: "Avery",
                    username: "@avery",
                    text: "Coffee-forward is exactly how I’d order it.",
                    timestamp: "4m",
                    canReply: false
                )
            ],
            isLiked: false,
            likeCount: 12,
            isCafeSaved: true,
            replyingToUsername: nil,
            sharePayload: SipShareCardPayload(
                authorName: "Joe",
                drinkName: "Iced Pistachio Latte",
                cafeName: "Nook Tiny Cafe & Market",
                rating: 4,
                date: Date(timeIntervalSince1970: 1_768_000_000),
                publicCaption: "Mid-work day pick me up at Nook! Support your local cafe.",
                remotePhotoURL: nil,
                localPhotoPath: nil
            )
        )
        return SipDetailPresentation(
            content: content,
            capabilities: .owner(hasCafe: true, canComment: true, canRepeat: true)
        )
    }

    static var previewFriend: SipDetailPresentation {
        let id = UUID(uuidString: "11111111-1111-1111-1111-111111111112")!
        let caption = "First coffee with Jules since she moved back. We stayed till they stacked the chairs."
        let payload = SipShareCardPayload(
            visitID: id, visibility: .everyone, isOwner: false, isRemote: false,
            authorName: "Luis Vega", drinkName: "Flat white", cafeName: "Sunday Cafe",
            rating: 4.9, contextRating: 4.7, date: Date().addingTimeInterval(-34 * 60), publicCaption: caption,
            remotePhotoURL: nil, localPhotoPath: nil
        )
        let reactions = VisitReactionState(viewerReaction: nil, likeCount: 2, loveCount: 1, laughCount: 0, yummyCount: 0)
        let content = SipDetailContentModel(
            id: id, authorName: payload.authorName, authorUsername: "@luis", authorAvatarURL: nil,
            timestamp: "34m", visibility: "Public", drinkName: payload.drinkName,
            locationName: "Sunday Cafe", locationSubtitle: "North Side",
            locationSystemImage: JournalEntryContext.cafe.systemImage,
            score: 4.8, sipScore: 4.9, contextScore: 4.7, caption: caption, sharedRawNote: nil,
            sharedRawNoteSections: [
                .init(title: "Sip", text: "Silky right to the last sip. A little bright for me, but the espresso still came through."),
                .init(title: "Cafe", text: "We got our old window seat. Jules still puts her bag on the wobbly chair so nobody sits there.")
            ],
            journalVisibility: "Public", privateNote: nil, recipe: nil, taggedAccounts: [],
            photos: [.asset("V3CreamyLatte"), .asset("V3QuietCafeCorner")],
            usesMugsyPhotoFallback: false,
            ratings: [
                .init(name: "Milk integration", score: 5, weight: 1.5),
                .init(name: "Coffee presence", score: 5, weight: 1),
                .init(name: "Flavor balance", score: 4.5, weight: 1)
            ],
            contextRatingLabel: "Cafe",
            contextRatings: [
                .init(name: "Atmosphere", score: 5, weight: 1),
                .init(name: "Service", score: 4.5, weight: 1),
                .init(name: "Comfort", score: 4.5, weight: 1)
            ],
            sensorySnapshot: nil, reactions: [],
            comments: [
                .init(id: UUID(uuidString: "44444444-4444-4444-8444-444444444444")!,
                      authorName: "Jules", username: "@jules", text: "Same time next week?", timestamp: "33m", canReply: true)
            ],
            isLiked: false, likeCount: 3, reactionState: reactions,
            isCafeSaved: true, replyingToUsername: nil, sharePayload: payload
        )
        return SipDetailPresentation(
            content: content,
            capabilities: .friend(hasCafe: true, canComment: true, canRecommend: true, canShareExternally: false)
        )
    }
}

struct SipDetailPreviewHost: View {
    let presentation: SipDetailPresentation
    @State private var photoIndex = 0
    @State private var comment = ""
    @State private var photoViewerPresentation: SipDetailPhotoViewerPresentation?
    @FocusState private var commentFocus: Bool

    var body: some View {
        NavigationStack {
            SipDetailScreen(
                presentation: presentation,
                selectedPhotoIndex: $photoIndex,
                commentText: $comment,
                commentFocus: $commentFocus,
                isWorking: false,
                statusMessage: nil,
                mentionSuggestions: [],
                composerMentionTokens: [],
                onAction: { _ in },
                onSubmitComment: {},
                onReply: { _ in },
                onCommentAction: { _, _ in },
                onCancelReply: {},
                onSelectMention: { _ in },
                onPhotoTap: { index in
                    guard presentation.content.photos.indices.contains(index) else { return }
                    photoViewerPresentation = SipDetailPhotoViewerPresentation(
                        photos: presentation.content.photos,
                        initialIndex: index,
                        drinkName: presentation.content.drinkName,
                        locationName: presentation.content.locationName
                    )
                },
                onRecipeAction: { _ in },
                onTaggedAccount: { _ in },
                onCommentMention: { _ in },
                onRemoveOwnTag: {}
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if presentation.showsPost(fromFeed: false) {
                    SipPostToolbar(presentation: presentation, mode: .pushed, perform: { _ in })
                } else {
                    MugshotToolbarAction(placement: .topBarLeading) {
                        Image(systemName: "chevron.left").sipDetailToolbarIcon()
                    }
                    ToolbarItem(placement: .principal) {
                        SipDetailByline(model: presentation.content, onAuthorTap: nil)
                    }
                    MugshotToolbarAction(placement: .topBarTrailing) {
                        Image(systemName: "ellipsis").sipDetailToolbarIcon()
                    }
                }
            }
            .toolbarBackground(Color.creamWhite, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .fullScreenCover(item: $photoViewerPresentation) { presentation in
                SipDetailPhotoViewer(presentation: presentation)
            }
        }
    }
}

#Preview("Immersive Pour — Owner") {
    SipDetailPreviewHost(presentation: .previewOwner)
}

#Preview("Immersive Pour — No Photo, AX5") {
    SipDetailPreviewHost(presentation: .previewOwner)
        .environment(\.dynamicTypeSize, .accessibility3)
}

#Preview("Immersive Pour — Loading") {
    SipDetailLoadingView()
}

#Preview("Immersive Pour — Failure") {
    SipDetailErrorView(message: "Check your connection and try again.", onRetry: {}, onClose: {})
}
#endif
