import SwiftUI

/// The same score and visual hierarchy are used before and after a save.
struct SipReviewReceipt: View {
    let sip: Double
    let context: Double?
    let contextName: String
    let score: Double
    var sipCriteria: [SipRatingCriterionSnapshot] = []
    var contextCriteria: [SipRatingCriterionSnapshot] = []
    var edit: (() -> Void)?

    @State private var expanded = false
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        expanded.toggle()
                    }
                } label: {
                    let stack = textSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                        : AnyLayout(HStackLayout(spacing: 7))
                    stack {
                        MugshotScoreStamp(size: 50)
                        Text("Mugshot score")
                            .font(.system(.title3, design: .serif))
                            .tracking(-0.6)
                            .multilineTextAlignment(.leading)
                        Image(systemName: "info.circle")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Color.mugshotSageText)
                        if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
                        if score > 0 {
                            Text(score, format: .number.precision(.fractionLength(1)))
                                .font(.system(.largeTitle, design: .serif))
                                .fixedSize()
                                .foregroundStyle(Color.mugshotSageText)
                        } else {
                            Text("Unrated").font(.subheadline)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("See what shaped this")
                .accessibilityValue(score > 0 ? "Mugshot score \(score.formatted(.number.precision(.fractionLength(1))))" : "Unrated")
                if expanded {
                    Text(explanation)
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 16).padding(.bottom, 14)
                }
            }
            .background(Color.mugshotMint.opacity(0.38))
            .overlay(alignment: .bottom) {
                Rectangle().fill(.clear).frame(height: 1)
                    .overlay {
                        GeometryReader { bounds in
                            Path { line in
                                line.move(to: .zero)
                                line.addLine(to: CGPoint(x: bounds.size.width, y: 0))
                            }
                            .stroke(Color.mugshotSage.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        }
                    }
                    .overlay(alignment: .leading) { notch.offset(x: -8) }
                    .overlay(alignment: .trailing) { notch.offset(x: 8) }
            }
            VStack(spacing: 0) {
                ratingRow("Sip", icon: "cup.and.saucer.fill", value: sip, criteria: sipCriteria)
                if let context {
                    Divider()
                    ratingRow(contextName, icon: contextName == "Cafe" ? "storefront.fill" : "mappin.and.ellipse",
                              value: context, criteria: contextCriteria)
                }
            }
            .padding(.horizontal, 16)
        }
        .foregroundStyle(Color.espressoBrown)
        .sipReviewCard()
    }

    private var notch: some View {
        Circle().fill(Color.creamWhite).frame(width: 16, height: 16)
    }

    private var explanation: String {
        if score <= 0 { return "You saved this sip without a rating." }
        guard context != nil else { return "The sip rating is the Mugshot score for this entry." }
        return "The sip and \(contextName.lowercased()) ratings count equally. Their average is rounded to one decimal place."
    }

    private func ratingRow(_ title: String, icon: String, value: Double, criteria: [SipRatingCriterionSnapshot]) -> some View {
        let rated = criteria.filter { $0.score > 0 }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                if !textSize.isAccessibilitySize {
                    Image(systemName: icon)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(width: 34, height: 34)
                        .background(Color.mugshotMint.opacity(0.22), in: RoundedRectangle(cornerRadius: 11))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.body.weight(.semibold))
                    if !expanded && !rated.isEmpty {
                        Text(rated.map(\.name).joined(separator: " · "))
                            .font(.footnote)
                            .foregroundStyle(Color.roastBrown)
                            .lineLimit(textSize.isAccessibilitySize ? nil : 1)
                    }
                }
                Spacer(minLength: 0)
                if value > 0 {
                    Text(value, format: .number.precision(.fractionLength(1)))
                        .font(.body.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
                        .fixedSize()
                }
                if let edit {
                    Button(action: edit) {
                        Image(systemName: "pencil")
                            .foregroundStyle(Color.mugshotSageText)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Edit \(title.lowercased()) rating")
                    .buttonStyle(.plain)
                    .padding(.horizontal, -10)
                }
            }
            .frame(minHeight: 44)
            if expanded {
                ForEach(rated.indices, id: \.self) { index in
                    let choice = rated[index]
                    Text("\(choice.name) · \(choice.score, format: .number.precision(.fractionLength(1)))")
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 7)
    }
}

extension View {
    func sipReviewCard(radius: CGFloat = 19) -> some View {
        self.background(Color.foamWhite)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.roastBrown.opacity(0.10), lineWidth: 0.75))
            .shadow(color: Color.espressoBrown.opacity(0.065), radius: 7, y: 3)
    }
}

struct SipReviewNotes: View {
    let drink: String
    let place: String
    let contextTitle: String
    let audience: VisitVisibility
    @State private var expanded = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    expanded.toggle()
                }
            } label: {
                let layout = textSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                    : AnyLayout(HStackLayout(spacing: 6))
                layout {
                    Image(systemName: "book").foregroundStyle(Color.mugshotSageText)
                    Text("Your journal").font(.system(.title2, design: .serif))
                    if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
                    Label(audience == .private ? "Only you" : audience.rawValue,
                          systemImage: audience == .private ? "lock.fill" : "person.2.fill")
                        .font(.footnote).foregroundStyle(Color.roastBrown)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            .accessibilityIdentifier("logASipV3.review.journal")
            if expanded {
                entry("Sip", drink)
                entry(contextTitle, place)
            }
        }
        .foregroundStyle(Color.espressoBrown)
    }

    @ViewBuilder private func entry(_ title: String, _ note: String) -> some View {
        if let text = note.remoteTrimmedNonEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
                Text(text).font(.system(.title3, design: .serif)).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 12)
            .overlay(alignment: .leading) { Rectangle().fill(Color.mugshotMint).frame(width: 2) }
        }
    }
}

/// The draft can contain newly picked UIImages with no file or remote URL yet.
struct SipReviewPhotoViewer: View {
    let images: [UIImage]
    let order: [Int]
    @Binding var selection: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text("\((order.firstIndex(of: selection) ?? 0) + 1) of \(order.count)")
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.medium))
                            .frame(width: 44, height: 44)
                            .background(Color.black.opacity(0.25), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close photo viewer")
                    Spacer()
                }
            }
            .frame(minHeight: 60)
            .padding(.horizontal, 16)
            TabView(selection: $selection) {
                ForEach(order, id: \.self) { index in
                    if images.indices.contains(index) {
                        Image(uiImage: images[index])
                            .resizable()
                            .scaledToFit()
                            .accessibilityLabel("Photo \((order.firstIndex(of: index) ?? 0) + 1) of \(order.count)")
                            .tag(index)
                    }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: order.count > 1 ? .automatic : .never))
        }
        .foregroundStyle(Color.creamWhite)
        .background(Color.espressoBrown.ignoresSafeArea())
    }
}
