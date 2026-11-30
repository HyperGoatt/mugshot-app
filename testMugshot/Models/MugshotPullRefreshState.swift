import Foundation

/// Value-state ownership for the Feed's pull, release, and one refresh cycle.
/// ScrollView supplies geometry and interaction phases; this type owns no
/// gesture recognizer, clock, network request, or character artwork.
struct MugshotPullRefreshState: Equatable {
    enum Phase: Equatable {
        case idle
        case pulling
        case armed
        case refreshing
        case completed
    }

    static let triggerDistance: CGFloat = 112
    static let indicatorHeight: CGFloat = 112

    private(set) var phase: Phase = .idle
    private(set) var pullDistance: CGFloat = 0
    private(set) var isInteracting = false
    private(set) var cycleID: UUID?
    private var armedFeedbackPlayed = false

    var isRefreshing: Bool { phase == .refreshing }
    var isComplete: Bool { phase == .completed }
    var holdsSpace: Bool { isRefreshing || isComplete }
    var progress: CGFloat {
        holdsSpace ? 1 : min(max(pullDistance / Self.triggerDistance, 0), 1)
    }

    // Pulling already exposes space. During rebound, reserve only the missing
    // portion, so release never creates a second gap or covers the first card.
    var contentReservation: CGFloat {
        holdsSpace ? max(Self.indicatorHeight - pullDistance, 0) : 0
    }

    func visibleHeight(scrollOffset: CGFloat = 0) -> CGFloat {
        min(max(pullDistance + contentReservation - max(scrollOffset, 0), 0), Self.indicatorHeight)
    }

    static func semanticProgress(_ progress: CGFloat, reduceMotion: Bool) -> CGFloat {
        let value = min(max(progress, 0), 1)
        guard reduceMotion else { return value }
        if value < 0.20 { return 0 }
        return value < 0.85 ? 0.6 : 1
    }

    mutating func interactionBegan() {
        if !isInteracting { armedFeedbackPlayed = false }
        isInteracting = true
    }

    /// Returns true only for the first threshold crossing in this gesture.
    @discardableResult
    mutating func updatePullDistance(_ distance: CGFloat) -> Bool {
        pullDistance = distance.isFinite ? max(distance, 0) : 0
        guard !holdsSpace else { return false }
        guard isInteracting || phase == .pulling || phase == .armed else {
            pullDistance = 0
            return false
        }
        phase = pullDistance == 0 ? .idle : (progress >= 1 && isInteracting ? .armed : .pulling)
        guard phase == .armed, !armedFeedbackPlayed else { return false }
        armedFeedbackPlayed = true
        return true
    }

    mutating func interactionEnded() -> UUID? {
        isInteracting = false
        guard phase == .armed else { return nil }
        return beginRefresh()
    }

    /// Also used by the explicit accessibility action, without a synthetic pull.
    @discardableResult
    mutating func beginRefresh() -> UUID? {
        guard !holdsSpace else { return nil }
        let id = UUID()
        cycleID = id
        phase = .refreshing
        isInteracting = false
        return id
    }

    @discardableResult
    mutating func finish(cycle id: UUID, succeeded: Bool) -> Bool {
        guard cycleID == id, phase == .refreshing else { return false }
        if succeeded {
            phase = .completed
        } else {
            cancel()
        }
        return true
    }

    mutating func endCompletion(cycle id: UUID) {
        guard cycleID == id, phase == .completed else { return }
        cancel()
    }

    mutating func cancel() {
        phase = .idle
        pullDistance = 0
        isInteracting = false
        cycleID = nil
        armedFeedbackPlayed = false
    }
}

enum MugshotRefreshOutcome: Equatable, Sendable {
    case success
    case failure
    case cancelled
}
