import Foundation
import PostHog

struct MugshotAnalyticsConfiguration: Equatable {
    let projectToken: String
    let host: URL

    init?(infoDictionary: [String: Any]) {
        guard let projectToken = Self.resolvedString(
            infoDictionary["MUGSHOT_POSTHOG_PROJECT_TOKEN"]
        ),
        projectToken.hasPrefix("phc_"),
        let hostValue = Self.resolvedString(
            infoDictionary["MUGSHOT_POSTHOG_HOST"]
        ),
        let host = URL(string: hostValue),
        host.scheme?.lowercased() == "https",
        host.host != nil else {
            return nil
        }

        self.projectToken = projectToken
        self.host = host
    }

    private static func resolvedString(_ rawValue: Any?) -> String? {
        guard let value = rawValue as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains("$("),
              !trimmed.contains("REPLACE_ME") else {
            return nil
        }
        return trimmed
    }
}

enum MugshotAnalyticsPropertyValue: Equatable {
    case string(String)
    case integer(Int)
    case double(Double)
    case boolean(Bool)

    var postHogValue: Any {
        switch self {
        case .string(let value): value
        case .integer(let value): value
        case .double(let value): value
        case .boolean(let value): value
        }
    }
}

struct MugshotAnalyticsPayload: Equatable {
    let event: String
    let properties: [String: MugshotAnalyticsPropertyValue]
}

enum MugshotAnalyticsScreen: String {
    case map
    case feed
    case sipComposer = "sip_composer"
    case saved
    case journal
    case passport
    case sipDetail = "sip_detail"
    case capturePreferences = "capture_preferences"
    case activityCenter = "activity_center"
    case shareHub = "share_hub"
}

enum MugshotAnalyticsScreenSource: String {
    case tab
    case navigation
    case sheet
    case deepLink = "deep_link"
    case postPublish = "post_publish"
    case notification
}

enum ActivityNotificationEducationSource: String {
    case activityCenter = "activity_center"
    case notificationSettings = "notification_settings"
    case nearbyReminder = "nearby_reminder"
    case reflectionReminders = "reflection_reminders"
    case mugsyReminder = "mugsy_reminder"

    var requiresRemotePush: Bool { self != .nearbyReminder }
}

enum MugshotMemoryOrigin: String {
    case home
    case canonical
}

enum MugsyReminderAnalyticsAction: String {
    case invitationViewed = "mugsy_invitation_viewed"
    case invitationDismissed = "mugsy_invitation_dismissed"
    case cardViewed = "mugsy_card_viewed"
    case cardDismissed = "mugsy_card_dismissed"
    case routeResolved = "mugsy_route_resolved"
    case preferencesSaved = "mugsy_preferences_saved"
    case paused = "mugsy_reminders_paused"
    case synchronizationFailed = "mugsy_synchronization_failed"
}

enum ActivityNotificationRegistrationResult: String {
    case registered
    case tokenRotated = "token_rotated"
    case unregistered
    case offlineUnregister = "offline_unregister"
    case capabilityUnavailable = "capability_unavailable"
    case ownershipFailed = "ownership_failed"
    case apnsFailed = "apns_failed"
    case backendFailed = "backend_failed"
}

enum ActivityNotificationPreference: String, CaseIterable {
    case pushEnabled = "push_enabled"
    case friendPosts = "friend_posts"
    case tags
    case collaborativeListInvitations = "collaborative_list_invitations"
    case likes
    case comments
    case reactions
    case friendRequests = "friend_requests"
}

enum ActivityOpenSource: String, Codable {
    case activityBell = "activity_bell"
    case pushTap = "push_tap"
    case coldLaunchPush = "cold_launch_push"
    case deepLink = "deep_link"
}

enum ActivityRouteResult: String {
    case accepted
    case accountRejected = "account_rejected"
    case malformed
    case unavailableDestination = "unavailable_destination"
}

enum MugshotAuthenticationFlow: String {
    case signIn = "sign_in"
    case signUp = "sign_up"
    case sessionRestore = "session_restore"
    case accountRecovery = "account_recovery"
}

enum MugshotAuthenticationMethod: String {
    case email
    case apple
    case google
    case persistedSession = "persisted_session"
    case deepLink = "deep_link"
}

enum MugshotAnalyticsErrorCode: String {
    case authentication
    case configuration
    case network
    case permission
    case persistence
    case remoteService = "remote_service"
    case validation
    case unknown

    init(error: Error) {
        if error is URLError {
            self = .network
            return
        }

        let typeName = String(describing: type(of: error)).lowercased()
        if typeName.contains("auth") || typeName.contains("session") {
            self = .authentication
        } else if typeName.contains("config") {
            self = .configuration
        } else if typeName.contains("permission") || typeName.contains("authorization") {
            self = .permission
        } else if typeName.contains("store") || typeName.contains("cache") || typeName.contains("file") {
            self = .persistence
        } else if typeName.contains("supabase") || typeName.contains("postgrest") || typeName.contains("http") {
            self = .remoteService
        } else {
            self = .unknown
        }
    }
}

enum MugshotSipPublishBlockReason: String {
    case accountMismatch = "account_mismatch"
    case cafeRequired = "cafe_required"
    case contextNameRequired = "context_name_required"
    case drinkNameRequired = "drink_name_required"
    case visualRequired = "visual_required"
    case captionRequired = "caption_required"
    case captionTooLong = "caption_too_long"
    case privateNoteTooLong = "private_note_too_long"
    case contextNoteTooLong = "context_note_too_long"
    case tastingLensIncomplete = "tasting_lens_incomplete"
    case sipScoreRequired = "sip_score_required"
    case contextScoreRequired = "context_score_required"
    case recipeSourceRequired = "recipe_source_required"
    case recipeAudienceBlocked = "recipe_audience_blocked"
    case sharedAudienceRequired = "shared_audience_required"
    case sharedPrimaryRequired = "shared_primary_required"
    case publicContentRequired = "public_content_required"
    case textOnlyConfirmation = "text_only_confirmation"
    case authenticationRequired = "authentication_required"
    case pendingConflict = "pending_conflict"
    case unknown
}

enum MugshotSipRecoveryState: String {
    case none
    case protectedRetry = "protected_retry"
    case publicationProtected = "publication_protected"
    case localDraft = "local_draft"
}

enum MugshotCafeState: String {
    case favorite
    case wantToTry = "want_to_try"
}

enum MugshotAnalyticsMutationAction: String {
    case added
    case removed
}

enum MugshotAnalyticsSurface: String {
    case map
    case saved
    case feed
    case sipDetail = "sip_detail"
    case remoteSipDetail = "remote_sip_detail"
    case forYou = "for_you"
    case forYouList = "for_you_list"
    case publicList = "public_list"
    case shareExtension = "share_extension"
    case nearbyReminder = "nearby_reminder"
}

enum MugshotDiscoveryAnalyticsAction: String {
    case scopeSelected = "discovery_scope_selected"
    case recommendationOpened = "discovery_recommendation_opened"
    case picksOpened = "discovery_picks_opened"
    case directionsRequested = "discovery_directions_requested"
    case cafeSaved = "discovery_cafe_saved"
    case importStarted = "discovery_import_started"
    case importCompleted = "discovery_import_completed"
    case importFailed = "discovery_import_failed"
    case publicListFollowed = "discovery_public_list_followed"
    case publicListCopied = "discovery_public_list_copied"
    case publicListCommented = "discovery_public_list_commented"
    case nearbyReminderOpened = "discovery_nearby_reminder_opened"
    case assistedMugshotCreated = "discovery_assisted_mugshot_created"
}

enum MugshotAnalyticsShareAction: String {
    case hubViewed = "share_hub_viewed"
    case formatSelected = "share_format_selected"
    case templateSelected = "share_template_selected"
    case photoLayoutSelected = "share_photo_layout_selected"
    case destinationTapped = "share_destination_tapped"
    case handoffOpened = "share_handoff_opened"
    case handoffFailed = "share_handoff_failed"
    case systemShareCompleted = "system_share_completed"
    case hubDismissed = "share_hub_dismissed"
}

/// Structural Home Workbench signals only. The event intentionally carries no
/// coffee identity, OCR output, recipe contents, measurements, or notes.
enum MugshotHomeWorkbenchAnalyticsAction: String {
    case viewed
    case homeOpened = "home_opened"
    case guidedChosen = "guided_chosen"
    case quickChosen = "quick_chosen"
    case recipeSelected = "recipe_selected"
    case methodSelected = "method_selected"
    case freeSetupSelected = "free_setup_selected"
    case preparationStarted = "preparation_started"
    case preparationCompleted = "preparation_completed"
    case preparationSkipped = "preparation_skipped"
    case preparationResumed = "preparation_resumed"
    case changesUsed = "changes_used"
    case changesSkipped = "changes_skipped"
    case privateResultSavedRated = "private_result_saved_rated"
    case privateResultSavedUnrated = "private_result_saved_unrated"
    case recipeUpdateOffered = "recipe_update_offered"
    case recipeUpdateAccepted = "recipe_update_accepted"
    case shareOpened = "share_opened"
    case repeatStarted = "repeat_started"
    case templateReused = "template_reused"
    case advancedFieldsOpened = "advanced_fields_opened"
    case scanSucceeded = "scan_succeeded"
    case scanFallback = "scan_fallback"
    case recipeSaved = "recipe_saved"
    case completed
}

struct MugshotSipAnalyticsSnapshot: Equatable {
    let entryPoint: String
    let context: String
    let step: String
    let visibility: String
    let captureMode: String
    let isDraftResume: Bool
    let hasPhoto: Bool
    let usesPhotoPlaceholder: Bool
    let hasCaption: Bool
    let hasPrivateNote: Bool
    let hasContextNote: Bool
    let sipCriteriaCount: Int
    let contextCriteriaCount: Int

    init(draft: SipDraft, photoCount: Int, isDraftResume: Bool) {
        entryPoint = Self.entryPoint(draft.launchContext.source)
        context = draft.context.rawValue.lowercased()
        step = (draft.v3Step ?? .setup).rawValue
        visibility = draft.visibility.rawValue.lowercased()
        captureMode = Self.captureMode(draft.captureMode)
        self.isDraftResume = isDraftResume
        hasPhoto = photoCount > 0
        usesPhotoPlaceholder = draft.photoFallback != nil
        hasCaption = draft.socialCaption.remoteTrimmedNonEmpty != nil
        hasPrivateNote = draft.privateNotes.remoteTrimmedNonEmpty != nil
        hasContextNote = draft.contextNotes.remoteTrimmedNonEmpty != nil
        sipCriteriaCount = min(max(draft.ratingCriteria.count, 0), 20)
        contextCriteriaCount = min(max(draft.contextRatingCriteria.count, 0), 20)
    }

    fileprivate var properties: [String: MugshotAnalyticsPropertyValue] {
        [
            "entry_point": .string(entryPoint),
            "context": .string(context),
            "step": .string(step),
            "visibility": .string(visibility),
            "capture_mode": .string(captureMode),
            "is_draft_resume": .boolean(isDraftResume),
            "has_photo": .boolean(hasPhoto),
            "uses_photo_placeholder": .boolean(usesPhotoPlaceholder),
            "has_caption": .boolean(hasCaption),
            "has_private_note": .boolean(hasPrivateNote),
            "has_context_note": .boolean(hasContextNote),
            "sip_criteria_count": .integer(sipCriteriaCount),
            "context_criteria_count": .integer(contextCriteriaCount)
        ]
    }

    private static func entryPoint(_ source: SipComposerSource) -> String {
        switch source {
        case .centralAdd: "central_add"
        case .map: "map"
        case .saved: "saved"
        case .cafeDetail: "cafe_detail"
        case .repeatSip: "repeat_sip"
        case .addAnotherSip: "add_another_sip"
        case .brewAgain: "brew_again"
        case .widget: "widget"
        case .appShortcut: "app_shortcut"
        case .camera: "camera"
        case .engagementNotification: "engagement_notification"
        case .activityInbox: "activity_inbox"
        }
    }

    private static func captureMode(_ mode: SipCaptureMode) -> String {
        switch mode {
        case .quickSip: "quick_sip"
        case .addDetails: "add_details"
        }
    }
}

enum MugshotHomeRecipeAnalyticsAction: String {
    case logOpened = "home_log_opened"
    case reflectionViewed = "home_reflection_viewed"
    case logSaved = "home_log_saved"
    case logLeftUnfinished = "home_log_left_unfinished"
    case saveFailed = "home_save_failed"
    case recipeSaved = "home_recipe_saved"
    case syncFailed = "home_sync_failed"
    case repeated = "home_make_repeated"
    case referenceSaved = "home_recipe_reference_saved"
    case adapted = "home_recipe_adapted"
}

enum MugshotAnalyticsEvent: Equatable {
    /// Deliberately accepts no free text, IDs, source URLs or preparation data.
    case homeRecipe(MugshotHomeRecipeAnalyticsAction, hasRecipe: Bool, durationSeconds: Int)
    case screenViewed(MugshotAnalyticsScreen, source: MugshotAnalyticsScreenSource)
    case onboardingStarted
    case onboardingStepCompleted(step: Int, totalSteps: Int)
    case onboardingSkipped(step: Int, totalSteps: Int)
    case onboardingAbandoned(step: Int, totalSteps: Int)
    case onboardingCompleted(durationSeconds: Int)
    case guestIntroductionStarted
    case guestIntroductionCompleted(durationSeconds: Int)
    case guestIntroductionDismissed
    case timeToFirstValue(value: String, durationSeconds: Int)
    case authPromptViewed(source: String)
    case authenticationStarted(
        flow: MugshotAuthenticationFlow,
        method: MugshotAuthenticationMethod
    )
    case authAbandoned(source: String)
    case authenticationCompleted(
        flow: MugshotAuthenticationFlow,
        method: MugshotAuthenticationMethod
    )
    case authenticationFailed(
        flow: MugshotAuthenticationFlow,
        method: MugshotAuthenticationMethod,
        errorCode: MugshotAnalyticsErrorCode
    )
    case accountSignedOut(usedLocalFallback: Bool)
    case capturePreferencesViewed(allowsSkipping: Bool)
    case capturePreferencesCompleted(
        selectedDrinkFamilyCount: Int,
        selectedDiscoveryIntentCount: Int,
        hasHabit: Bool
    )
    case capturePreferencesSkipped
    case sipComposerOpened(MugshotSipAnalyticsSnapshot)
    case sipContextSelected(MugshotSipAnalyticsSnapshot)
    case sipStepViewed(MugshotSipAnalyticsSnapshot)
    case sipPublishAttempted(MugshotSipAnalyticsSnapshot, isRecovery: Bool)
    case sipPublishBlocked(
        MugshotSipAnalyticsSnapshot,
        reason: MugshotSipPublishBlockReason
    )
    case sipPublished(
        MugshotSipAnalyticsSnapshot,
        durationSeconds: Int,
        isRemote: Bool,
        wasRecovery: Bool
    )
    case sipPublishFailed(
        MugshotSipAnalyticsSnapshot,
        errorCode: MugshotAnalyticsErrorCode,
        recoveryState: MugshotSipRecoveryState
    )
    case sipDraftSaved(
        MugshotSipAnalyticsSnapshot,
        durationSeconds: Int
    )
    case guestDraftCreated(MugshotSipAnalyticsSnapshot)
    case guestDraftSavedAfterSignup(MugshotSipAnalyticsSnapshot)
    case draftRestored(MugshotSipAnalyticsSnapshot, wasGuest: Bool)
    case visibilityChanged(
        MugshotSipAnalyticsSnapshot,
        from: VisitVisibility,
        to: VisitVisibility
    )
    case logAbandoned(
        MugshotSipAnalyticsSnapshot,
        durationSeconds: Int
    )
    case sipRecoveryResumed(MugshotSipAnalyticsSnapshot)
    case sipPublicationDeduplicated(MugshotSipAnalyticsSnapshot)
    case homeWorkbench(action: MugshotHomeWorkbenchAnalyticsAction)
    case cafeStateChanged(
        state: MugshotCafeState,
        action: MugshotAnalyticsMutationAction,
        surface: MugshotAnalyticsSurface
    )
    case sipLiked(
        action: MugshotAnalyticsMutationAction,
        surface: MugshotAnalyticsSurface
    )
    case commentAdded(surface: MugshotAnalyticsSurface)
    case notificationEducationViewed(source: ActivityNotificationEducationSource)
    case notificationPermissionResult(
        ActivityPushPermissionState,
        source: ActivityNotificationEducationSource
    )
    case notificationRegistrationResult(
        ActivityNotificationRegistrationResult,
        environment: ActivityPushEnvironment?
    )
    case notificationPreferenceChanged(
        ActivityNotificationPreference,
        enabled: Bool
    )
    case activityOpened(source: ActivityOpenSource)
    case activityRouteResult(ActivityRouteResult, source: ActivityOpenSource)
    case memoryCompleted(origin: MugshotMemoryOrigin)
    case mugsyReminder(
        action: MugsyReminderAnalyticsAction,
        family: String = "none",
        outcome: String = "success",
        pace: String = "standard",
        templateVersion: Int = 1
    )
    case peopleHubOpened(source: PeopleDiscoverySource)
    case peopleProfileShareOpened(format: String, source: PeopleDiscoverySource)
    case peopleSearchCompleted(resultCount: Int, outcome: String, durationSeconds: Int)
    case peopleFriendRequestCompleted(
        action: String,
        outcome: String,
        source: PeopleDiscoverySource
    )
    case peopleSuggestionOpened(reason: String, rankingVersion: String)
    case peopleSuggestionDismissed(reason: String, action: String, rankingVersion: String)
    case peopleContactsStarted(mode: String)
    case peopleContactsSelectionCompleted(selectedCount: Int, usableCount: Int)
    case peopleContactsMatchCompleted(selectedCount: Int, matchedCount: Int, outcome: String)
    case peopleInviteResolved(outcome: String, source: PeopleDiscoverySource)
    case peopleInviteCreated(outcome: String)
    case peopleInviteHandoffCompleted(outcome: String)
    case peopleFirstWeekPrompt(action: String)
    case peopleDiscoveryPreferenceChanged(preference: String, enabled: Bool, outcome: String)
    case discovery(
        action: MugshotDiscoveryAnalyticsAction,
        source: DiscoveryAttributionSource,
        surface: MugshotAnalyticsSurface,
        rankingVersion: String?,
        cafeID: UUID?
    )
    case share(
        action: MugshotAnalyticsShareAction,
        destination: String?,
        format: String?,
        template: String?,
        photoLayout: String?,
        visibility: String,
        hasPublicLink: Bool
    )

    var payload: MugshotAnalyticsPayload {
        switch self {
        case .memoryCompleted(let origin):
            return payload("memory_completed", ["origin": .string(origin.rawValue)])
        case .mugsyReminder(let action, let family, let outcome, let pace, let version):
            return payload(action.rawValue, [
                "family": .string(Self.allowlisted(family, allowed: [
                    "none", "first_memory", "second_memory", "photo_memory", "repeat_memory",
                    "home_memory", "weekly_pour", "return_memory", "on_this_day", "friend_digest", "nearby"
                ])),
                "outcome": .string(Self.allowlisted(outcome, allowed: [
                    "success", "failed", "unavailable", "accepted", "rejected", "expired",
                    "malformed", "account_rejected", "dismissed", "pending", "paused"
                ])),
                "pace": .string(Self.allowlisted(pace, allowed: ["standard", "light", "off"])),
                "template_version": .integer(version == 1 ? 1 : 0)
            ])
        case .homeRecipe(let action, let hasRecipe, let duration):
            return payload(action.rawValue, ["has_recipe": .boolean(hasRecipe),
                "duration_seconds": .integer(min(86_400, max(0, duration)))])
        case .screenViewed(let screen, let source):
            return payload(
                "screen_viewed",
                [
                    "screen_name": .string(screen.rawValue),
                    "source": .string(source.rawValue)
                ]
            )
        case .onboardingStarted:
            return payload("onboarding_started")
        case .onboardingStepCompleted(let step, let totalSteps):
            return payload(
                "onboarding_step_completed",
                Self.onboardingProperties(step: step, totalSteps: totalSteps)
            )
        case .onboardingSkipped(let step, let totalSteps):
            return payload(
                "onboarding_skipped",
                Self.onboardingProperties(step: step, totalSteps: totalSteps)
            )
        case .onboardingAbandoned(let step, let totalSteps):
            return payload(
                "onboarding_abandoned",
                Self.onboardingProperties(step: step, totalSteps: totalSteps)
            )
        case .onboardingCompleted(let durationSeconds):
            return payload(
                "onboarding_completed",
                ["duration_seconds": .integer(Self.boundedDuration(durationSeconds))]
            )
        case .guestIntroductionStarted:
            return payload("guest_introduction_started")
        case .guestIntroductionCompleted(let durationSeconds):
            return payload(
                "guest_introduction_completed",
                ["duration_seconds": .integer(Self.boundedDuration(durationSeconds))]
            )
        case .guestIntroductionDismissed:
            return payload("guest_introduction_dismissed")
        case .timeToFirstValue(let value, let durationSeconds):
            return payload(
                "time_to_first_value",
                [
                    "value": .string(value),
                    "duration_seconds": .integer(Self.boundedDuration(durationSeconds))
                ]
            )
        case .authPromptViewed(let source):
            return payload("auth_prompt_viewed", ["source": .string(source)])
        case .authenticationStarted(let flow, let method):
            return authenticationPayload(
                "auth_started",
                flow: flow,
                method: method
            )
        case .authAbandoned(let source):
            return payload("auth_abandoned", ["source": .string(source)])
        case .authenticationCompleted(let flow, let method):
            return authenticationPayload(
                "authentication_completed",
                flow: flow,
                method: method
            )
        case .authenticationFailed(let flow, let method, let errorCode):
            var properties = authenticationProperties(flow: flow, method: method)
            properties["error_code"] = .string(errorCode.rawValue)
            return payload("authentication_failed", properties)
        case .accountSignedOut(let usedLocalFallback):
            return payload(
                "account_signed_out",
                ["used_local_fallback": .boolean(usedLocalFallback)]
            )
        case .capturePreferencesViewed(let allowsSkipping):
            return payload(
                "capture_preferences_viewed",
                ["allows_skipping": .boolean(allowsSkipping)]
            )
        case .capturePreferencesCompleted(
            let drinkFamilyCount,
            let discoveryIntentCount,
            let hasHabit
        ):
            return payload(
                "capture_preferences_completed",
                [
                    "drink_family_count": .integer(min(max(drinkFamilyCount, 0), 4)),
                    "discovery_intent_count": .integer(
                        min(max(discoveryIntentCount, 0), 5)
                    ),
                    "has_habit": .boolean(hasHabit)
                ]
            )
        case .capturePreferencesSkipped:
            return payload("capture_preferences_skipped")
        case .sipComposerOpened(let snapshot):
            return sipPayload("sip_composer_opened", snapshot: snapshot)
        case .sipContextSelected(let snapshot):
            return sipPayload("sip_context_selected", snapshot: snapshot)
        case .sipStepViewed(let snapshot):
            return sipPayload("sip_step_viewed", snapshot: snapshot)
        case .sipPublishAttempted(let snapshot, let isRecovery):
            return sipPayload(
                "sip_publish_attempted",
                snapshot: snapshot,
                additional: ["is_recovery": .boolean(isRecovery)]
            )
        case .sipPublishBlocked(let snapshot, let reason):
            return sipPayload(
                "sip_publish_blocked",
                snapshot: snapshot,
                additional: ["reason": .string(reason.rawValue)]
            )
        case .sipPublished(
            let snapshot,
            let durationSeconds,
            let isRemote,
            let wasRecovery
        ):
            return sipPayload(
                "sip_published",
                snapshot: snapshot,
                additional: [
                    "duration_seconds": .integer(Self.boundedDuration(durationSeconds)),
                    "is_remote": .boolean(isRemote),
                    "was_recovery": .boolean(wasRecovery)
                ]
            )
        case .sipPublishFailed(let snapshot, let errorCode, let recoveryState):
            return sipPayload(
                "sip_publish_failed",
                snapshot: snapshot,
                additional: [
                    "error_code": .string(errorCode.rawValue),
                    "recovery_state": .string(recoveryState.rawValue)
                ]
            )
        case .sipDraftSaved(let snapshot, let durationSeconds):
            return sipPayload(
                "sip_draft_saved",
                snapshot: snapshot,
                additional: [
                    "duration_seconds": .integer(Self.boundedDuration(durationSeconds))
                ]
            )
        case .guestDraftCreated(let snapshot):
            return sipPayload("guest_draft_created", snapshot: snapshot)
        case .guestDraftSavedAfterSignup(let snapshot):
            return sipPayload("guest_draft_saved_after_signup", snapshot: snapshot)
        case .draftRestored(let snapshot, let wasGuest):
            return sipPayload(
                "draft_restored",
                snapshot: snapshot,
                additional: ["was_guest": .boolean(wasGuest)]
            )
        case .visibilityChanged(let snapshot, let oldVisibility, let newVisibility):
            return sipPayload(
                "visibility_changed",
                snapshot: snapshot,
                additional: [
                    "from_visibility": .string(oldVisibility.rawValue.lowercased()),
                    "to_visibility": .string(newVisibility.rawValue.lowercased())
                ]
            )
        case .logAbandoned(let snapshot, let durationSeconds):
            return sipPayload(
                "log_abandoned",
                snapshot: snapshot,
                additional: [
                    "duration_seconds": .integer(Self.boundedDuration(durationSeconds))
                ]
            )
        case .sipRecoveryResumed(let snapshot):
            return sipPayload("sip_recovery_resumed", snapshot: snapshot)
        case .sipPublicationDeduplicated(let snapshot):
            return sipPayload("sip_publication_deduplicated", snapshot: snapshot)
        case .homeWorkbench(let action):
            return payload(
                "home_workbench",
                ["action": .string(action.rawValue)]
            )
        case .cafeStateChanged(let state, let action, let surface):
            return payload(
                "cafe_state_changed",
                [
                    "state": .string(state.rawValue),
                    "action": .string(action.rawValue),
                    "surface": .string(surface.rawValue)
                ]
            )
        case .sipLiked(let action, let surface):
            return payload(
                "sip_liked",
                [
                    "action": .string(action.rawValue),
                    "surface": .string(surface.rawValue)
                ]
            )
        case .commentAdded(let surface):
            return payload(
                "comment_added",
                ["surface": .string(surface.rawValue)]
            )
        case .notificationEducationViewed(let source):
            return payload(
                "notification_education_viewed",
                ["source": .string(source.rawValue)]
            )
        case .notificationPermissionResult(let result, let source):
            return payload(
                "notification_permission_result",
                [
                    "result": .string(result.rawValue),
                    "source": .string(source.rawValue)
                ]
            )
        case .notificationRegistrationResult(let result, let environment):
            var properties: [String: MugshotAnalyticsPropertyValue] = [
                "result": .string(result.rawValue)
            ]
            if let environment {
                properties["environment"] = .string(environment.rawValue)
            }
            return payload("notification_registration_result", properties)
        case .notificationPreferenceChanged(let preference, let enabled):
            return payload(
                "notification_preference_changed",
                [
                    "preference": .string(preference.rawValue),
                    "enabled": .boolean(enabled)
                ]
            )
        case .activityOpened(let source):
            return payload(
                "activity_opened",
                ["source": .string(source.rawValue)]
            )
        case .activityRouteResult(let result, let source):
            return payload(
                "activity_route_result",
                [
                    "result": .string(result.rawValue),
                    "source": .string(source.rawValue)
                ]
            )
        case .peopleHubOpened(let source):
            return payload(
                "people_hub_opened",
                ["source": .string(source.rawValue)]
            )
        case .peopleProfileShareOpened(let format, let source):
            return payload(
                "people_profile_share_opened",
                [
                    "format": .string(Self.allowlisted(format, allowed: ["link", "qr"])),
                    "source": .string(source.rawValue)
                ]
            )
        case .peopleSearchCompleted(let resultCount, let outcome, let durationSeconds):
            return payload(
                "people_search_completed",
                [
                    "result_bucket": .string(Self.countBucket(resultCount)),
                    "outcome": .string(Self.allowlisted(outcome, allowed: ["success", "failed"])),
                    "duration_seconds": .integer(Self.boundedPeopleDuration(durationSeconds))
                ]
            )
        case .peopleFriendRequestCompleted(let action, let outcome, let source):
            return payload(
                "people_friend_request_completed",
                [
                    "action": .string(Self.allowlisted(action, allowed: ["send", "accept", "decline", "cancel"])),
                    "outcome": .string(Self.allowlisted(outcome, allowed: ["success", "failed"])),
                    "source": .string(source.rawValue)
                ]
            )
        case .peopleSuggestionOpened(let reason, let rankingVersion):
            return payload(
                "people_suggestion_opened",
                [
                    "reason": .string(Self.allowlisted(reason, allowed: [
                        "shared_mugshot", "shared_list", "mutual_friends",
                        "interacted_with_you", "you_interacted", "people_you_may_know"
                    ])),
                    "ranking_version": .string(["people_v1", "people_v2"].contains(rankingVersion) ? rankingVersion : "other")
                ]
            )
        case .peopleSuggestionDismissed(let reason, let action, let rankingVersion):
            return payload(
                "people_suggestion_dismissed",
                [
                    "reason": .string(Self.allowlisted(reason, allowed: [
                        "shared_mugshot", "shared_list", "mutual_friends",
                        "interacted_with_you", "you_interacted", "people_you_may_know"
                    ])),
                    "action": .string(Self.allowlisted(action, allowed: ["dismiss", "undo"])),
                    "ranking_version": .string(["people_v1", "people_v2"].contains(rankingVersion) ? rankingVersion : "other")
                ]
            )
        case .peopleContactsStarted(let mode):
            return payload(
                "people_contacts_started",
                ["mode": .string(Self.allowlisted(mode, allowed: ["invite", "selected", "limited", "full"]))]
            )
        case .peopleContactsSelectionCompleted(let selectedCount, let usableCount):
            return payload(
                "people_contacts_selection_completed",
                [
                    "selected_bucket": .string(Self.countBucket(selectedCount)),
                    "usable_bucket": .string(Self.countBucket(usableCount))
                ]
            )
        case .peopleContactsMatchCompleted(let selectedCount, let matchedCount, let outcome):
            return payload(
                "people_contacts_match_completed",
                [
                    "selected_bucket": .string(Self.countBucket(selectedCount)),
                    "matched_bucket": .string(Self.countBucket(matchedCount)),
                    "outcome": .string(Self.allowlisted(outcome, allowed: ["success", "failed"]))
                ]
            )
        case .peopleInviteResolved(let outcome, let source):
            return payload(
                "people_invite_resolved",
                [
                    "outcome": .string(Self.allowlisted(outcome, allowed: ["success", "failed", "expired", "revoked"])),
                    "source": .string(source.rawValue)
                ]
            )
        case .peopleInviteCreated(let outcome):
            return payload(
                "people_invite_created",
                ["outcome": .string(Self.allowlisted(outcome, allowed: ["success", "failed"]))]
            )
        case .peopleInviteHandoffCompleted(let outcome):
            return payload(
                "people_invite_handoff_completed",
                ["outcome": .string(Self.allowlisted(outcome, allowed: ["completed", "canceled", "failed"]))]
            )
        case .peopleFirstWeekPrompt(let action):
            return payload(
                "people_first_week_prompt",
                ["action": .string(Self.allowlisted(action, allowed: ["viewed", "opened", "dismissed"]))]
            )
        case .peopleDiscoveryPreferenceChanged(let preference, let enabled, let outcome):
            return payload(
                "people_discovery_preference_changed",
                [
                    "preference": .string(Self.allowlisted(
                        preference,
                        allowed: ["email", "suggestions", "mutual_explanations"]
                    )),
                    "enabled": .boolean(enabled),
                    "outcome": .string(Self.allowlisted(outcome, allowed: ["success", "failed"]))
                ]
            )
        case .discovery(let action, let source, let surface, let rankingVersion, _):
            var properties: [String: MugshotAnalyticsPropertyValue] = [
                "source": .string(source.rawValue),
                "surface": .string(surface.rawValue)
            ]
            if let rankingVersion {
                properties["ranking_version"] = .string(rankingVersion)
            }
            // Place identifiers belong to the owner-bound discovery contract,
            // never to product analytics, including existing caller arguments.
            return payload(action.rawValue, properties)
        case .share(
            let action,
            let destination,
            let format,
            let template,
            let photoLayout,
            let visibility,
            let hasPublicLink
        ):
            var properties: [String: MugshotAnalyticsPropertyValue] = [
                "visibility": .string(visibility),
                "has_public_link": .boolean(hasPublicLink)
            ]
            if let destination {
                properties["destination"] = .string(destination)
            }
            if let format {
                properties["format"] = .string(format)
            }
            if let template {
                properties["template"] = .string(template)
            }
            if let photoLayout {
                properties["photo_layout"] = .string(photoLayout)
            }
            return payload(action.rawValue, properties)
        }
    }

    private func authenticationPayload(
        _ event: String,
        flow: MugshotAuthenticationFlow,
        method: MugshotAuthenticationMethod
    ) -> MugshotAnalyticsPayload {
        payload(
            event,
            authenticationProperties(flow: flow, method: method)
        )
    }

    private static func countBucket(_ count: Int) -> String {
        switch max(0, count) {
        case 0: "0"
        case 1: "1"
        case 2...5: "2_5"
        case 6...20: "6_20"
        default: "21_plus"
        }
    }

    private static func allowlisted(_ value: String, allowed: Set<String>) -> String {
        allowed.contains(value) ? value : "other"
    }

    private static func boundedPeopleDuration(_ durationSeconds: Int) -> Int {
        min(max(durationSeconds, 0), 3_600)
    }

    private func authenticationProperties(
        flow: MugshotAuthenticationFlow,
        method: MugshotAuthenticationMethod
    ) -> [String: MugshotAnalyticsPropertyValue] {
        [
            "auth_flow": .string(flow.rawValue),
            "auth_method": .string(method.rawValue)
        ]
    }

    private func sipPayload(
        _ event: String,
        snapshot: MugshotSipAnalyticsSnapshot,
        additional: [String: MugshotAnalyticsPropertyValue] = [:]
    ) -> MugshotAnalyticsPayload {
        payload(event, snapshot.properties.merging(additional) { _, new in new })
    }

    private func payload(
        _ event: String,
        _ properties: [String: MugshotAnalyticsPropertyValue] = [:]
    ) -> MugshotAnalyticsPayload {
        MugshotAnalyticsPayload(event: event, properties: properties)
    }

    private static func boundedDuration(_ durationSeconds: Int) -> Int {
        min(max(durationSeconds, 0), 14_400)
    }

    private static func onboardingProperties(
        step: Int,
        totalSteps: Int
    ) -> [String: MugshotAnalyticsPropertyValue] {
        let boundedTotal = min(max(totalSteps, 1), 20)
        return [
            "step": .integer(min(max(step, 1), boundedTotal)),
            "total_steps": .integer(boundedTotal)
        ]
    }
}

protocol MugshotAnalyticsTransport: AnyObject {
    func configure(_ configuration: MugshotAnalyticsConfiguration)
    func capture(_ payload: MugshotAnalyticsPayload)
    func identify(distinctID: String)
    func reset()
    func close()
}

private final class PostHogMugshotAnalyticsTransport: MugshotAnalyticsTransport {
    func configure(_ configuration: MugshotAnalyticsConfiguration) {
        let config = PostHogConfig(
            projectToken: configuration.projectToken,
            host: configuration.host.absoluteString
        )
        let session = URLSessionConfiguration.ephemeral
        session.timeoutIntervalForRequest = 15
        session.timeoutIntervalForResource = 30
        session.urlCache = nil
        config.urlSessionConfiguration = session
        config.captureApplicationLifecycleEvents = true
        config.captureScreenViews = false
        config.captureElementInteractions = false
        config.sessionReplay = false
        config.surveys = false
        config.enableSwizzling = false
        PostHogSDK.shared.setup(config)
    }

    func capture(_ payload: MugshotAnalyticsPayload) {
        PostHogSDK.shared.capture(
            payload.event,
            properties: payload.properties.mapValues(\.postHogValue)
        )
    }

    func identify(distinctID: String) {
        PostHogSDK.shared.identify(distinctID)
    }

    func reset() {
        PostHogSDK.shared.reset()
    }

    func close() {
        PostHogSDK.shared.close()
    }
}

final class MugshotAnalytics {
    static let shared = MugshotAnalytics(
        transport: PostHogMugshotAnalyticsTransport()
    )

    private let transport: MugshotAnalyticsTransport
    private var suspendedForDeletion = false
    private let quarantine: AnalyticsDeletionQuarantine
    private let lifecycleLock = NSRecursiveLock()
    private let metadata: [String: MugshotAnalyticsPropertyValue]
    private(set) var isConfigured = false
    private(set) var isAuthenticated = false
    private var identifiedUserID: UUID?

    init(
        transport: MugshotAnalyticsTransport,
        bundle: Bundle = .main,
        buildConfiguration: String = {
#if DEBUG
            "debug"
#else
            "release"
#endif
        }(),
        quarantine: AnalyticsDeletionQuarantine = .live
    ) {
        self.transport = transport
        self.quarantine = quarantine
        metadata = [
            "analytics_version": .integer(2),
            "platform": .string("ios"),
            "app_version": .string(
                bundle.object(
                    forInfoDictionaryKey: "CFBundleShortVersionString"
                ) as? String ?? "unknown"
            ),
            "app_build": .string(
                bundle.object(
                    forInfoDictionaryKey: "CFBundleVersion"
                ) as? String ?? "unknown"
            ),
            "build_configuration": .string(buildConfiguration)
        ]
    }

    func configure(
        infoDictionary: [String: Any] = Bundle.main.infoDictionary ?? [:],
        discardPriorIdentity: Bool = false
    ) {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        guard !isConfigured, !suspendedForDeletion,
              let configuration = MugshotAnalyticsConfiguration(
                infoDictionary: infoDictionary
              ) else {
            return
        }
        do {
            try quarantine.purgeBeforeStartup(
                projectToken: configuration.projectToken,
                discardPriorIdentity: discardPriorIdentity
            )
        } catch {
            return // Keep telemetry off while local disposal is unconfirmed.
        }
        transport.configure(configuration)
        isConfigured = true
    }

    func prepareForAccountDeletion() throws {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        try quarantine.prepare()
        suspendedForDeletion = true
        isConfigured = false
        isAuthenticated = false
        identifiedUserID = nil
        transport.close()
    }

    func capture(_ event: MugshotAnalyticsEvent, expectedUserID: UUID? = nil) {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        guard isConfigured, expectedUserID == nil || identifiedUserID == expectedUserID else { return }
        let eventPayload = event.payload
        let properties = metadata
            .merging(eventPayload.properties) { _, eventValue in eventValue }
            .merging(
                ["is_authenticated": .boolean(isAuthenticated)]
            ) { _, currentValue in currentValue }
        transport.capture(
            MugshotAnalyticsPayload(
                event: eventPayload.event,
                properties: properties
            )
        )
    }

    func identify(userID: UUID) {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        guard isConfigured else { return }
        transport.identify(distinctID: userID.uuidString.lowercased())
        identifiedUserID = userID
        isAuthenticated = true
    }

    func reset() {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        guard isConfigured else { return }
        transport.reset()
        isAuthenticated = false
        identifiedUserID = nil
    }
}
