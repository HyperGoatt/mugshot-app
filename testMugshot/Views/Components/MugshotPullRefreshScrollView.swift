import SwiftUI

/// The Feed's single refresh presentation. Native scroll phases own release;
/// no competing refresh control or extra pan recognizer is installed.
struct MugshotPullRefreshScrollView<Content: View>: View {
    let indicatorTopInset: CGFloat
    let refreshIdentity: String
    var isActive = true
    var onScroll: (CGFloat) -> Void = { _ in }
    let refresh: () async -> MugshotRefreshOutcome
    @ViewBuilder let content: (CGFloat) -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.scenePhase) private var scenePhase
    @State private var state = MugshotPullRefreshState()
    @State private var scrollOffset: CGFloat = 0

    private var effectiveReduceMotion: Bool { reduceMotionOverride ?? reduceMotion }

    var body: some View {
        ScrollView {
            content(state.contentReservation)
        }
        .scrollBounceBehavior(.always, axes: .vertical)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, offset in
            updateScrollOffset(offset)
        }
        .onScrollPhaseChange { _, phase, context in
            if phase == .interacting {
                state.interactionBegan()
                updateScrollOffset(context.geometry.contentOffset.y + context.geometry.contentInsets.top)
            } else if state.isInteracting {
                updateScrollOffset(context.geometry.contentOffset.y + context.geometry.contentInsets.top)
                _ = state.interactionEnded()
            }
        }
        .accessibilityAction(named: Text("Refresh feed")) {
            guard isActive else { return }
            _ = state.beginRefresh()
        }
        .accessibilityIdentifier("feed.refresh.scroll")
        .overlay(alignment: .top) {
            // A clipped zero-height view can retain an accessibility node.
            // Remove the complete presentation when no refresh space is exposed.
            if state.visibleHeight(scrollOffset: scrollOffset) > 0 {
                MugshotPullRefreshIndicator(progress: state.progress,
                    isRefreshing: state.isRefreshing, isComplete: state.isComplete)
                    .offset(y: -scrollOffset)
                    .frame(height: state.visibleHeight(scrollOffset: scrollOffset), alignment: .top)
                    .clipped()
                    .offset(y: indicatorTopInset)
                    .allowsHitTesting(false)
            }
        }
        .task(id: state.cycleID) {
            guard let id = state.cycleID, state.isRefreshing else { return }
            await performRefresh(cycle: id)
        }
        .onChange(of: refreshIdentity) { _, _ in state.cancel() }
        .onChange(of: isActive) { _, active in if !active { state.cancel() } }
        .onChange(of: scenePhase) { _, phase in if phase != .active { state.cancel() } }
        .onDisappear { state.cancel() }
    }

    private func updateScrollOffset(_ offset: CGFloat) {
        scrollOffset = max(offset, 0)
        onScroll(scrollOffset)
        if state.updatePullDistance(max(-offset, 0)) {
            MugshotHaptic.refreshArmed.play()
        }
    }

    @MainActor
    private func performRefresh(cycle id: UUID) async {
        let started = ContinuousClock.now
        let outcome = await refresh()
        guard !Task.isCancelled, state.cycleID == id else { return }

        // A fast response still gets a readable focused state. Errors and
        // cancellations never receive a success pose.
        if outcome == .success {
            let remaining = Duration.milliseconds(300) - started.duration(to: .now)
            if remaining > .zero {
                do { try await Task.sleep(for: remaining) } catch { return }
            }
        }
        guard !Task.isCancelled, state.cycleID == id else { return }
        if outcome == .cancelled { state.cancel(); return }
        if outcome == .failure {
            withAnimation(effectiveReduceMotion ? nil : MugshotMotion.response) {
                _ = state.finish(cycle: id, succeeded: false)
            }
            return
        }
        _ = state.finish(cycle: id, succeeded: true)
        do {
            try await Task.sleep(for: .milliseconds(effectiveReduceMotion ? 200 : 620))
        } catch { return }
        guard !Task.isCancelled, state.cycleID == id else { return }
        withAnimation(effectiveReduceMotion ? nil : MugshotMotion.response) {
            state.endCompletion(cycle: id)
        }
    }
}
