import SwiftUI

/// The page count, explanation and actions all come from the same live step.
/// Keep the navigation outside the scrollable copy except at accessibility sizes.
struct MugshotFirstLaunchArtworkView: View {
    let step: MugshotFirstLaunchStep
    let onContinue: () -> Void
    let onSkipToAccountSetup: () -> Void
    let onCreateAccount: () -> Void
    let onSignIn: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 760 && proxy.size.width > proxy.size.height
                && !typeSize.isAccessibilitySize
            let small = proxy.size.height < 720
            let scrollActions = typeSize.isAccessibilitySize || proxy.size.height < 520 || proxy.size.width >= 700
            VStack(spacing: 0) {
                header
                ScrollView {
                    let layout = wide ? AnyLayout(HStackLayout(spacing: 44))
                                      : AnyLayout(VStackLayout(alignment: .leading, spacing: small ? 16 : 24))
                    layout {
                        scene(height: sceneHeight(in: proxy.size, wide: wide))
                        VStack(alignment: .leading, spacing: 12) {
                            Text(step.title)
                                .mugshotDisplay(size: small ? 31 : 36)
                                .accessibilityAddTraits(.isHeader)
                            explanation
                            if wide || scrollActions {
                                actions.padding(.top, 12)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, small ? 12 : 20)
                    .frame(minHeight: proxy.size.width >= 700 ? max(0, proxy.size.height - 80) : 0)
                }
                .scrollBounceBehavior(.basedOnSize)
                if !wide && !scrollActions {
                    actions.padding(.vertical, 8)
                }
            }
            .padding(.horizontal, small ? 20 : 24)
            .frame(maxWidth: wide ? 1060 : 582)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(Color.espressoBrown)
        .background(Color.creamWhite.ignoresSafeArea())
    }

    @ViewBuilder
    private var explanation: some View {
        if step == .friends {
            VStack(alignment: .leading, spacing: 10) {
                Label(MugshotFirstLaunchStep.privateExplanation, systemImage: "lock")
                Label(MugshotFirstLaunchStep.friendsExplanation, systemImage: "person.2")
                Label(MugshotFirstLaunchStep.everyoneExplanation, systemImage: "globe")
            }
            .labelStyle(.titleAndIcon)
            .font(.body)
            .foregroundStyle(Color.roastBrown)
        } else {
            Text(step.message)
                .font(.body)
                .foregroundStyle(Color.roastBrown)
                .lineSpacing(2)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Step \(step.number) of \(MugshotFirstLaunchStep.allCases.count)")
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(Color.roastBrown)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if !step.isAuthenticationStep {
                Button(action: onSkipToAccountSetup) {
                    Text("Skip")
                        .font(.body.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(Color.mugshotSageText)
                .accessibilityHint("Go to account setup")
                .accessibilityIdentifier("mugshot.firstLaunch.skip")
            }
        }
        .frame(minHeight: 44)
        .padding(.top, 4)
    }

    private func sceneHeight(in size: CGSize, wide: Bool) -> CGFloat {
        if typeSize.isAccessibilitySize { return 136 }
        if wide { return min(510, size.height * 0.68) }
        let fraction: CGFloat = step == .friends ? 0.27 : 0.42
        return min(size.height * fraction, size.width, 508)
    }

    private func scene(height: CGFloat) -> some View {
        let size = min(210, height * 0.55)
        return Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .overlay {
                if let photo = step.photo {
                    Image(photo)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color.sandBeige
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.heroCard))
            .overlay(alignment: step.photo == nil ? .center : .bottomLeading) {
                let side = step.photo == nil ? height : size
                Image(step.pose.assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: side, height: side)
                    .offset(x: step.photo == nil ? 0 : -side * 0.08,
                            y: step.photo == nil ? 0 : side * 0.24)
            }
            .padding(.bottom, step.photo == nil ? 0 : size * 0.16)
            .accessibilityHidden(true)
    }

    private var actions: some View {
        VStack(spacing: 6) {
            if step.isAuthenticationStep {
                Button(action: onCreateAccount) {
                    Text("Create account").frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("mugshot.firstLaunch.createAccount")
                Button(action: onSignIn) {
                    Text("Sign in").frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("mugshot.firstLaunch.signIn")
            } else {
                Button(action: onContinue) {
                    Text("Continue").frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("mugshot.firstLaunch.continue")
                Button(action: onSkipToAccountSetup) {
                    Text("Skip to account setup")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("mugshot.firstLaunch.accountSetup")
            }
        }
    }
}

private extension MugshotFirstLaunchStep {
    var photo: String? {
        switch self {
        case .welcome: "V3OrangeCreamsicleSquare"
        case .map, .googleMaps: "V3QuietCafeCorner"
        case .feed: "V3OrangeCitrusDetail"
        case .friends, .saved: nil
        case .journal: "V3CreamyLatte"
        case .add: "V3OrangeCreamsicleHeroV2"
        }
    }

    var pose: MugsyCatalogPose {
        switch self {
        case .welcome: .welcomeWave
        case .map: .mapExplorer
        case .feed: .takeawayCompanion
        case .friends: .friendsHello
        case .saved: .wishlistKeeper
        case .journal: .journalKeeper
        case .googleMaps: .helpfulGuide
        case .add: .cameraCompanion
        }
    }
}

#if DEBUG
#Preview("First launch") {
    MugshotFirstLaunchArtworkView(
        step: .welcome,
        onContinue: {},
        onSkipToAccountSetup: {},
        onCreateAccount: {},
        onSignIn: {}
    )
}
#endif
