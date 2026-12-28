#if DEBUG
import SwiftUI

extension EnvironmentValues {
    /// A share sheet uses a host controller without a SwiftUI app scene.
    /// The container supplies its foreground state, the app uses scenePhase.
    @Entry var socialHostActive: Bool? = nil
}

/// Only foreground transitions request feedback. No animation tick, photo,
/// Maps response, or background delivery can trigger a second impact.
struct SocialShareFeedback {
    private var started = false
    private var found = false

    static func isActive(host: Bool?, scene: ScenePhase) -> Bool {
        host ?? (scene == .active)
    }

    mutating func begin() -> MugshotHaptic? {
        guard !started else { return nil }
        started = true
        return .softImpact
    }

    mutating func discovery(hasResult: Bool) -> MugshotHaptic? {
        guard started, !found, hasResult else { return nil }
        found = true
        return .mediumImpact
    }

    static func accepted(_ action: SocialTicket.Action, current: Bool) -> MugshotHaptic? {
        guard current else { return nil }
        return action == .selection ? .success : .softImpact
    }
}

extension SocialDeviceReader.Activity {
    func title(for platform: String) -> String {
        switch self {
        case .opening: platform == "Instagram" ? "Reading your Reel" : "Reading your post"
        case .location: "Checking the location"
        case .video: "Checking the video"
        case .scanning: "Scanning the video"
        case .frames: "Reading on-screen text"
        case .speech: "Checking the audio"
        case .photos: "Looking through photos"
        }
    }

    var fraction: Double? {
        switch self {
        case let .scanning(done, total), let .frames(done, total), let .photos(done, total):
            total > 0 ? Double(max(0, min(done, total))) / Double(total) : nil
        default: nil
        }
    }
}

/// Animate the catalog rig itself. The feet stay planted while reading.
/// For a discovery, bend, take off, follow a short arc and absorb the landing.
struct SocialMugsy: View {
    enum Moment: Equatable {
        case opening, watching, locating, cafe, recipe, saved, waiting, review

        var working: Bool { self == .opening || self == .watching || self == .locating }
        var celebrates: Bool { self == .saved || self == .cafe || self == .recipe }

        var pose: MugsyCatalogPose {
            switch self {
            case .opening: .friendsHello
            case .watching: .cameraCompanion
            case .locating: .mapExplorer
            case .cafe: .cafeScout
            case .recipe: .journalKeeper
            case .saved: .firstSipCelebration
            case .waiting: .wishlistKeeper
            case .review: .helpfulGuide
            }
        }

        static func reading(_ activity: SocialDeviceReader.Activity) -> Self {
            switch activity {
            case .opening: .opening
            case .location: .locating
            case .video, .scanning, .photos, .frames, .speech: .watching
            }
        }
    }

    struct Frame {
        var model: MugsyModelConfiguration
        var eyes: CGFloat = 1
        var rise: CGFloat = 0
        var glow: CGFloat = 0
        var phase: CGFloat = 0

        init(_ moment: Moment, elapsed: TimeInterval, still: Bool) {
            model = moment.pose.configuration
            guard !still else { return }
            let t = CGFloat(max(0, elapsed))
            if moment.working {
                phase = t * 2 * .pi / 1.55
                let scan = sin(phase)
                let blink = abs(t.truncatingRemainder(dividingBy: 2.7) - 0.75)
                eyes = min(1, blink / 0.095)
                model.gaze = UnitPoint(x: 0.5 + 0.42 * scan, y: 0.68 + 0.25 * cos(phase / 2))
                model.expression = .focused
                model.legArticulation = .init(bendProgress: 0.32 + 0.27 * sin(phase - 1),
                                               weightShift: scan * 0.85)
            } else if moment.celebrates && t < 0.8 {
                let flight = min(1, max(0, (t - 0.12) / 0.38))
                rise = 4 * flight * (1 - flight)
                let crouch = max(0, 1 - abs(t - 0.09) / 0.09)
                let landing = max(0, 1 - abs(t - 0.56) / 0.12)
                let rest = model.legArticulation.bendProgress
                model.legArticulation.bendProgress = min(1, rest * (1 - rise) + 0.58 * crouch + 0.48 * landing)
                glow = max(0, 1 - abs(t - 0.36) / 0.36)
            }
        }
    }

    let moment: Moment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var override
    @Environment(\.scenePhase) private var scene
    @Environment(\.socialHostActive) private var hostActive
    @State private var started = Date()
    @State private var settled = false

    var body: some View {
        let still = reduceMotion || override == true || !SocialShareFeedback.isActive(host: hostActive, scene: scene)
        GeometryReader { bounds in
            let side = min(bounds.size.width, bounds.size.height)
            TimelineView(.animation(minimumInterval: 1.0 / 24, paused: still || settled)) { clock in
                let frame = Frame(moment, elapsed: clock.date.timeIntervalSince(started), still: still || settled)
                artwork(frame, side: side)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .task(id: moment) {
            started = Date()
            settled = !moment.working && !moment.celebrates
            if moment.celebrates {
                do { try await Task.sleep(for: .milliseconds(820)) } catch { return }
                settled = true
            }
        }
    }

    private func artwork(_ frame: Frame, side: CGFloat) -> some View {
        ZStack {
            Circle().fill(Color.mugshotMint.opacity(0.23))
                .frame(width: side * 0.84, height: side * 0.84)
            Ellipse().fill(Color.mugshotSageText.opacity(0.14 - 0.06 * frame.rise))
                .frame(width: side * (0.45 - 0.14 * frame.rise), height: side * 0.05)
                .offset(x: -side * 0.09, y: side * 0.358)
            MugsyModelView(configuration: frame.model, presentation: .init(eyeOpenness: frame.eyes))
                .offset(y: -side * 0.095 * frame.rise)
            if moment.working {
                HStack(spacing: side * 0.028) {
                    ForEach(0..<3) { index in
                        let bounce = max(0, sin(frame.phase - CGFloat(index) * 0.86))
                        Circle().fill(Color.mugshotSageText)
                            .frame(width: side * 0.044, height: side * 0.044)
                            .offset(y: -side * 0.044 * bounce)
                    }
                }
                .padding(.horizontal, side * 0.064).frame(height: side * 0.17)
                .background(Color.foamWhite, in: Capsule())
                .overlay(Capsule().stroke(Color.mugshotMint.opacity(0.8)))
                .offset(x: side * 0.29, y: -side * 0.34)
            } else if frame.glow > 0 {
                Image(systemName: "sparkles")
                    .font(.system(size: side * 0.22, weight: .medium))
                    .foregroundStyle(Color.mugshotSageText).opacity(frame.glow)
                    .offset(x: side * 0.34, y: -side * (0.30 + 0.06 * frame.glow))
            }
        }
        .frame(width: side, height: side)
    }
}
#endif
