import SwiftUI

/// An action in the app or share sheet. The default bar can report a
/// tappable button even when a touch 21 points from its center misses.
struct MugshotToolbarAction<Content: View>: ToolbarContent {
    let placement: ToolbarItemPlacement
    @ViewBuilder let content: () -> Content

    var body: some ToolbarContent {
        let item = ToolbarItem(placement: placement) {
            content()
                .buttonStyle(MugshotToolbarButtonStyle())
        }
        if #available(iOS 26.0, *) {
            // The shared background constrains the hit area to 36 points.
            item.sharedBackgroundVisibility(.hidden)
        } else {
            item
        }
    }
}

private struct MugshotToolbarButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.mugshotSageText)
            .frame(minWidth: 56, minHeight: 44)
            .fixedSize()
            .contentShape(Rectangle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.65 : 1) : 0.45)
    }
}
