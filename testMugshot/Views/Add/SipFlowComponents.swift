import SwiftUI

struct SipFlowTitle<Trailing: View>: View {
    let title: String
    let trailing: Trailing
    let identifier: String?
    @Environment(\.dynamicTypeSize) private var textSize

    init(_ title: String, identifier: String? = nil, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.identifier = identifier
        self.trailing = trailing()
    }

    var body: some View {
        let stacked = textSize >= .xxLarge && Trailing.self != EmptyView.self
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 4))
        layout {
            Text(title)
                .mugshotDisplay(size: 35)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Color.espressoBrown)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(identifier ?? "mugshot.screen.title.\(title.lowercased())")
            if !stacked { Spacer(minLength: 0) }
            trailing
        }
        .frame(maxWidth: .infinity, minHeight: 45, alignment: .leading)
        .padding(.horizontal, 16)
    }
}

struct SipFlowStartHeader: View {
    let count: Int
    let onResume: () -> Void
    @State private var showsDraftInfo = false

    var body: some View {
        SipFlowTitle("Log a Sip") {
            if count > 0 {
                Button(action: onResume) {
                    Label(count == 1 ? "Resume draft" : "Resume draft (\(count))",
                          systemImage: "clock.arrow.circlepath")
                        .font(.footnote.weight(.semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("logASipV3.resumeDraft")
                .buttonStyle(.plain)
                .foregroundStyle(Color.mugshotSageText)
            } else {
                Button { showsDraftInfo = true } label: {
                    Label("Auto-saves drafts", systemImage: "arrow.triangle.2.circlepath")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.mugshotSageText)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("logASipV3.draftInfo")
                .buttonStyle(.plain)
                .sheet(isPresented: $showsDraftInfo) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Your drafts").mugshotDisplay(size: 28)
                                .accessibilityAddTraits(.isHeader)
                            Text("Mugshot saves your edits on this device as you go. Close a sip and choose to keep the draft to pick it up here later.")
                                .foregroundStyle(Color.roastBrown)
                            Button("Keep going") { showsDraftInfo = false }
                                .buttonStyle(PrimaryButtonStyle())
                        }
                        .padding(16)
                        .padding(.top, 10)
                    }
                    .presentationDetents([.height(250), .medium, .large])
                    .presentationBackground(Color.creamWhite)
                    .presentationDragIndicator(.visible)
                }
            }
        }
    }
}

struct SipFlowContextPicker: View {
    @Binding var draft: SipDraft
    @Environment(\.dynamicTypeSize) private var textSize

    private func icon(_ option: JournalEntryContext) -> String {
        switch option {
        case .cafe: "storefront.fill"
        case .home, .recipe: "house.fill"
        case .elsewhere: "mappin.and.ellipse"
        }
    }

    var body: some View {
        let stacked = textSize >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 2))
        let selection = draft.context == .recipe ? JournalEntryContext.home : draft.context
        layout {
            ForEach([JournalEntryContext.cafe, .home, .elsewhere], id: \.self) { option in
                let selected = selection == option
                Button {
                    guard !selected else { return }
                    MugshotHaptic.softImpact.play()
                    draft.selectV3Context(option)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: icon(option)).accessibilityHidden(true)
                        Text(option.rawValue)
                            .lineLimit(stacked ? nil : 1)
                            .minimumScaleFactor(0.8)
                    }
                    .font(.subheadline.weight(selected ? .semibold : .medium))
                    .foregroundStyle(selected ? Color.espressoBrown : Color.roastBrown)
                    .frame(maxWidth: .infinity, minHeight: stacked ? 44 : 38)
                    .background(selected ? Color.mugshotMint : Color.clear, in: Capsule())
                    .padding(.vertical, stacked ? 0 : 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("logASipV3.context.\(option.rawValue.lowercased())")
            }
        }
        .padding(.horizontal, 3)
        .padding(.vertical, stacked ? 3 : 0)
        .background(Color.sandBeige, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

struct SipFlowTile: View {
    let systemImage: String
    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 21, weight: .medium))
            .foregroundStyle(Color.mugshotSageText)
            .frame(width: 43, height: 43)
            .background(Color.mugshotMint.opacity(0.22), in: RoundedRectangle(cornerRadius: 14))
            .accessibilityHidden(true)
    }
}

struct SipFlowProgress: View {
    let number: Int
    let count: Int

    var body: some View {
        HStack(spacing: 5) {
            ForEach(1...count, id: \.self) { i in
                Capsule()
                    .fill(i == number ? Color.mugshotSageText : i < number ? Color.mugshotMint : Color.sandBeige)
                    .frame(width: 20, height: 6)
            }
            Text("\(number) of \(count)")
                .padding(.leading, 6)
                .foregroundStyle(Color.mugshotSageText)
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(number) of \(count)")
    }
}

extension View {
    func sipFlowCard(radius: CGFloat = 19) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Color.foamWhite)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.roastBrown.opacity(0.10), lineWidth: 0.75))
            .shadow(color: Color.espressoBrown.opacity(0.07), radius: 6, y: 3)
    }
}

struct SipFlowStepPicker: View {
    let step: SipV3ComposerStep
    let elsewhere: Bool
    let onSelect: (SipV3ComposerStep) -> Void

    private func label(_ choice: SipV3ComposerStep) -> (String, String) {
        switch choice {
        case .setup: ("Log a Sip", "camera")
        case .sip: ("How was the sip?", "cup.and.saucer.fill")
        case .context: elsewhere ? ("How was the setting?", "mappin.and.ellipse") : ("How was the cafe?", "storefront.fill")
        case .publish: ("Review Mugshot", "checkmark.circle")
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Log a Sip").mugshotDisplay(size: 28).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(SipV3ComposerStep.allCases) { choice in
                        let current = choice == step
                        let available = SipV3ComposerStep.allCases.prefix(through: SipV3ComposerStep.allCases.firstIndex(of: step) ?? 0).contains(choice)
                        let item = label(choice)
                        Button { onSelect(choice) } label: {
                            HStack(spacing: 12) {
                                SipFlowTile(systemImage: item.1)
                                Text(item.0).font(.body.weight(.medium))
                                Spacer()
                                if available {
                                    Image(systemName: current ? "checkmark" : "chevron.right")
                                        .foregroundStyle(Color.mugshotSageText)
                                }
                            }
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!available)
                        .accessibilityAddTraits(current ? .isSelected : [])
                    }
                }
                .sipFlowCard()
                Text("Jump back to edit a step. Your changes stay with this sip.")
                    .font(.footnote)
                    .foregroundStyle(Color.roastBrown)
                Button("Keep going") { onSelect(step) }
                    .buttonStyle(PrimaryButtonStyle())
            }
            .padding(16)
            .padding(.top, 8)
        }
    }
}
