import SwiftUI

enum MugsyCatalogRendering: String, CaseIterable, Identifiable {
    case native
    case artwork

    var id: String { rawValue }
    var title: String { self == .native ? "Native character" : "Generated artwork" }
}

/// Choose code-native geometry for product motion, or its named generated
/// artwork for a static illustration. Both use the same typed pose contract.
struct MugsyCatalogView: View {
    let pose: MugsyCatalogPose
    var rendering: MugsyCatalogRendering = .native
    /// Compact avatar slots already reserve their complete image bounds.
    /// Keep the full alpha-registered character visible without catalog margins.
    var fillsArtworkFrame = false

    var body: some View {
        Group {
            switch rendering {
            case .native:
                MugsyModelView(configuration: pose.configuration)
            case .artwork:
                GeometryReader { proxy in
                    let bounds = pose.artworkBounds
                    let occupancy: CGFloat = fillsArtworkFrame ? 1 : 0.84
                    let side = min(proxy.size.width / bounds.width, proxy.size.height / bounds.height) * occupancy
                    Image(pose.assetName)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: side, height: side)
                        .position(
                            x: proxy.size.width / 2 + (0.5 - bounds.midX) * side,
                            y: proxy.size.height / 2 + (0.5 - bounds.midY) * side
                        )
                }
                .clipped()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(pose.configuration.accessibilityLabel)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
