import SwiftUI
import UIKit

/// The renderer receives only aggregate counts and a date range. Personal text,
/// identity and media cannot accidentally enter the exported view.
struct WeeklyPourKeepsakeCard: View {
    let summary: WeeklyPourShareSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                Text("Mugshot").font(.system(.title2, design: .serif))
                Spacer(minLength: 4)
                Text("THE WEEKLY POUR").font(.system(size: 9, weight: .bold)).tracking(1.4)
            }
            Rectangle().fill(Color.mugshotLine).frame(height: 1)
            HStack(spacing: 8) {
                Text("The little things,\nfreshly remembered.")
                    .font(.system(size: 27, weight: .regular, design: .serif)).tracking(-0.4)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                MugsyCatalogView(pose: .journalKeeper, rendering: .artwork)
                    .frame(width: 90, height: 112).accessibilityHidden(true)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(summary.momentCount)").font(.system(size: 52, weight: .regular, design: .serif))
                Text(summary.momentCount == 1 ? "moment kept" : "moments kept").font(.subheadline)
            }
            HStack(spacing: 14) {
                if summary.cafeCount > 0 {
                    Label("\(summary.cafeCount) \(summary.cafeCount == 1 ? "cafe" : "cafes")", systemImage: "mappin")
                }
                if summary.homeCount > 0 { Label("\(summary.homeCount) at home", systemImage: "house") }
            }.font(.caption).foregroundStyle(Color.roastBrown)
            Rectangle().fill(Color.mugshotLine).frame(height: 1)
            Text("\(summary.window.title) · \(summary.window.yearLabel)")
                .font(.caption.weight(.medium)).foregroundStyle(Color.roastBrown)
        }
        .padding(22).foregroundStyle(Color.espressoBrown)
        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.mugshotLine, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// Preview the same typography and line wrapping used by ImageRenderer. The
/// owner can also read every count in Dynamic Type below the printed artwork.
struct WeeklyPourCardPreview: View {
    let summary: WeeklyPourShareSummary
    let width: CGFloat
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let scale = max(0, min(1, width / 340))
        VStack(spacing: 16) {
            WeeklyPourKeepsakeCard(summary: summary)
                .frame(width: 340)
                .environment(\.dynamicTypeSize, .large)
                .scaleEffect(scale)
                .frame(width: 340 * scale)
                .accessibilityHidden(textSize.isAccessibilitySize)
            if textSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(summary.window.title) · \(summary.window.yearLabel)")
                    Text("\(summary.momentCount) \(summary.momentCount == 1 ? "moment" : "moments") kept")
                    if summary.cafeCount > 0 {
                        Text("\(summary.cafeCount) \(summary.cafeCount == 1 ? "cafe" : "cafes")")
                    }
                    if summary.homeCount > 0 { Text("\(summary.homeCount) at home") }
                }
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct WeeklyPourSharePreview: View {
    let story: WeeklyPourStory
    let canShare: () -> Bool
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var authModel: AppAuthModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var includePrivate = false
    @State private var activity: WeeklyPourActivityPayload?
    @State private var renderFailed = false
    private var summary: WeeklyPourShareSummary { story.shareSummary(includePrivate: includePrivate) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                GeometryReader { geometry in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            if story.privateCount > 0 {
                                Toggle("Include private counts", isOn: $includePrivate)
                                    .font(.body)
                                    .tint(.mugshotSageText)
                                    .frame(minHeight: 44)
                                    .accessibilityHint("Includes counts from your private memories on this card.")
                                    .accessibilityIdentifier("weeklyPour.includePrivate")
                            }
                            Text(summary.momentCount == 0
                                 ? "All sips this week are private. Include their counts to make a card."
                                 : "This card includes \(summary.momentCount) \(summary.momentCount == 1 ? "moment" : "moments"). Check the preview before sharing.")
                                .font(.subheadline)
                                .foregroundStyle(Color.roastBrown)
                                .fixedSize(horizontal: false, vertical: true)
                            Text("Only dates and counts appear here. Photos, place names, captions and notes stay in your Journal.")
                                .font(.subheadline)
                                .foregroundStyle(Color.roastBrown)
                                .fixedSize(horizontal: false, vertical: true)
                            WeeklyPourCardPreview(summary: summary, width: geometry.size.width - 32)
                                .accessibilityIdentifier("weeklyPour.shareCard")
                        }
                        .padding(16)
                        .frame(maxWidth: 500)
                        .frame(maxWidth: .infinity)
                    }
                }
                if renderFailed {
                    Text("The card couldn’t be prepared. Try sharing again.")
                        .font(.subheadline).foregroundStyle(Color.roastBrown)
                        .accessibilityIdentifier("weeklyPour.shareError")
                        .padding(.horizontal, 16)
                }
                Button(action: prepareShare) {
                    ViewThatFits(in: .horizontal) {
                        Label("Share image", systemImage: "square.and.arrow.up").fixedSize()
                        Text("Share")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(summary.momentCount == 0)
                .accessibilityLabel("Share image")
                .accessibilityIdentifier("weeklyPour.shareImage")
                .padding(.horizontal, 16).padding(.vertical, 10)
                .frame(maxWidth: 500)
            }
            .background(Color.creamWhite).foregroundStyle(Color.espressoBrown)
            .navigationTitle("Your share card").navigationBarTitleDisplayMode(.inline)
            .toolbar { MugshotToolbarAction(placement: .cancellationAction) { Button("Done") { dismiss() } } }
            .sheet(item: $activity) { payload in
                WeeklyPourActivityView(payload: payload)
            }
            .onChange(of: includePrivate) { _, _ in activity = nil; renderFailed = false }
            .onChange(of: authModel.authenticatedUser?.id) { _, _ in
                if !canShare() { activity = nil; dismiss() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .mugshotSafetyAccessChanged)) { _ in
                activity = nil; dismiss()
            }
        }
        .preferredColorScheme(.light)
    }

    @MainActor private func prepareShare() {
        guard canShare(), scenePhase == .active, summary.momentCount > 0, activity == nil else { return }
        renderFailed = false
        let renderer = ImageRenderer(content: WeeklyPourKeepsakeCard(summary: summary)
            .frame(width: 340).padding(20).background(Color.creamWhite)
            .environment(\.dynamicTypeSize, .large).environment(\.colorScheme, .light))
        renderer.scale = 3
        renderer.isOpaque = true
        guard let image = renderer.uiImage, canShare() else { renderFailed = true; return }
        activity = WeeklyPourActivityPayload(image: image)
    }
}

private struct WeeklyPourActivityPayload: Identifiable {
    let id = UUID()
    let image: UIImage
}

private struct WeeklyPourActivityView: UIViewControllerRepresentable {
    let payload: WeeklyPourActivityPayload
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [payload.image], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
