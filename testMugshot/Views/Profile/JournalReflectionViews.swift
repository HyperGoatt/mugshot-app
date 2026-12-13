import SwiftUI
import UIKit

struct JournalReflectionsSection: View {
    let entries: [JournalEntryProjection]
    let peopleByPeriod: [JournalReflectionPeriod: [JournalPeopleCount]]
    let onSelect: (JournalReflectionSummary) -> Void

    private var monthly: JournalReflectionSummary {
        JournalReflectionEngine.summary(
            for: .month,
            entries: entries,
            people: peopleByPeriod[.month] ?? []
        )
    }

    private var yearly: JournalReflectionSummary {
        JournalReflectionEngine.summary(
            for: .year,
            entries: entries,
            people: peopleByPeriod[.year] ?? []
        )
    }

    private var milestones: [JournalMilestone] {
        JournalReflectionEngine.milestones(entries: entries)
    }

    private var yearCurrentlyMatchesMonth: Bool {
        monthly.entryCount > 0 && monthly.entryCount == yearly.entryCount
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Reflections")
                    .mugshotDisplay(size: 28)
                    .foregroundColor(.espressoBrown)
                Text("Memory and learning—not a consumption scorecard.")
                    .font(.system(size: 13))
                    .foregroundColor(.secondaryText)
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    reflectionCard(monthly, matchesCurrentMonth: false)
                    reflectionCard(yearly, matchesCurrentMonth: yearCurrentlyMatchesMonth)
                }
                .padding(.horizontal, 16)
            }

            if let milestone = milestones.first {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(milestone.title)
                            .font(.system(size: 14, weight: .bold))
                        Text(milestone.detail)
                            .font(.system(size: 12))
                            .foregroundColor(.secondaryText)
                    }
                } icon: {
                    Image(systemName: milestone.systemImage)
                        .foregroundColor(.mugshotSage)
                }
                .foregroundColor(.espressoBrown)
                .padding(14)
                .cardStyle()
                .padding(.horizontal, 16)
            }
        }
    }

    private func reflectionCard(
        _ reflection: JournalReflectionSummary,
        matchesCurrentMonth: Bool
    ) -> some View {
        Button { onSelect(reflection) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reflection.period.title.uppercased())
                            .font(.system(size: 11, weight: .bold))
                            .tracking(0.8)
                            .foregroundColor(.mugshotSage)
                        Text(periodRange(reflection))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.tertiaryText)
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.tertiaryText)
                }
                Text(reflection.headline)
                    .font(.system(size: 18, weight: .bold, design: .serif))
                    .foregroundColor(.espressoBrown)
                    .lineLimit(3)
                HStack(spacing: 12) {
                    Label(MugshotCount.sips(reflection.entryCount), systemImage: "cup.and.saucer.fill")
                    if reflection.cafeCount > 0 {
                        Label(MugshotCount.cafes(reflection.cafeCount), systemImage: "mappin.circle.fill")
                    }
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.secondaryText)
                if matchesCurrentMonth {
                    Text("All of this year’s sips are from this month so far.")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.mugshotSage)
                        .lineLimit(2)
                }
            }
            .frame(width: 250, height: 154, alignment: .topLeading)
            .padding(15)
            .cardStyle()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(reflection.period.title) reflection, \(MugshotCount.sips(reflection.entryCount))")
    }

    private func periodRange(_ reflection: JournalReflectionSummary) -> String {
        if reflection.period == .month {
            return reflection.startDate.formatted(.dateTime.month(.wide).year())
        }
        let effectiveEnd = min(Date(), reflection.endDate.addingTimeInterval(-1))
        let start = reflection.startDate.formatted(.dateTime.month(.abbreviated))
        let end = effectiveEnd.formatted(.dateTime.month(.abbreviated).year())
        return "\(start)–\(end)"
    }
}

struct JournalReflectionDetailView: View {
    let reflection: JournalReflectionSummary
    let entries: [JournalEntryProjection]
    let milestones: [JournalMilestone]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var shareItems: [Any] = []
    @State private var showsShareSheet = false

    private var periodEntries: [JournalEntryProjection] {
        entries
            .filter { $0.date >= reflection.startDate && $0.date < reflection.endDate }
            .sorted { $0.date < $1.date }
    }

    private var photoEntries: [JournalEntryProjection] {
        Array(periodEntries.filter { $0.summary.visit.posterPhotoURL?.remoteTrimmedNonEmpty != nil }.prefix(10))
    }

    private var activeDayCount: Int {
        Set(periodEntries.map { Calendar.current.startOfDay(for: $0.date) }).count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    hero
                    if !photoEntries.isEmpty { photoStory }
                    shareSection
                    Divider()
                    rhythmPanel
                    memoryHighlights
                    if !reflection.people.isEmpty {
                        Divider()
                        peoplePanel
                    }
                    if let caffeine = reflection.caffeine {
                        Divider()
                        caffeinePanel(caffeine)
                    }
                    if !milestones.isEmpty {
                        Divider()
                        milestonePanel
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 32)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .background(Color.creamWhite)
            .navigationTitle(reflection.period == .month ? "Monthly reflection" : "Yearly reflection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                MugshotToolbarAction(placement: .automatic) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showsShareSheet) {
                JournalReflectionActivityView(activityItems: shareItems)
            }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(periodLabel)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.mugshotSageText)
            Text(reflection.headline)
                .mugshotDisplay(size: 33)
                .foregroundStyle(Color.espressoBrown)
                .accessibilityAddTraits(.isHeader)
            if let average = reflection.averageRating {
                Text("You rated your sips \(average.formatted(.number.precision(.fractionLength(1)))) stars on average.")
                    .font(.body)
                    .foregroundStyle(Color.roastBrown)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var shareSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if reflection.entryCount > 0 {
                Text("The card shows the \(reflection.period.rawValue), counts and favorite drink. Private sips can shape these details. Photos, tagged people, captions and notes stay off the card.")
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: prepareShare) {
                Label("Share this reflection", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(reflection.entryCount == 0)
            .accessibilityHint("Opens sharing options. Private sips can affect totals and the favorite drink.")
        }
    }

    private var photoStory: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(reflection.photoCount) \(reflection.photoCount == 1 ? "photo" : "photos")")
                .font(.headline)
                .foregroundStyle(Color.espressoBrown)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(photoEntries) { entry in
                        JournalPhotoCaption(entry: entry)
                    }
                }
            }
        }
    }

    private var rhythmPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(rhythmHeadline)
                .mugshotDisplay(size: 23)
                .foregroundStyle(Color.espressoBrown)
                .accessibilityAddTraits(.isHeader)
            if let change = reflection.ratingChange, abs(change) >= 0.1 {
                Text("Your average rating was \(abs(change).formatted(.number.precision(.fractionLength(1)))) \(change > 0 ? "higher" : "lower") than the previous \(reflection.period.rawValue).")
                    .font(.body)
                    .foregroundStyle(Color.roastBrown)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var rhythmHeadline: String {
        if activeDayCount > 0 {
            return "You kept memories from \(activeDayCount) \(activeDayCount == 1 ? "day" : "days")."
        }
        if reflection.entryCount > 0 {
            return "\(MugshotCount.sips(reflection.entryCount)) remembered."
        }
        return "Your first sip can start this \(reflection.period.rawValue)’s story."
    }

    private var periodLabel: String {
        reflection.period == .month
            ? reflection.startDate.formatted(.dateTime.month(.wide).year())
            : reflection.startDate.formatted(.dateTime.year())
    }

    private var memoryHighlights: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your coffee story")
                .mugshotDisplay(size: 23)
                .accessibilityAddTraits(.isHeader)
                .foregroundColor(.espressoBrown)
            reflectionRow("Sips remembered", "\(reflection.entryCount)", "cup.and.saucer.fill")
            reflectionRow("Cafes explored", "\(reflection.cafeCount)", "map.fill")
            reflectionRow("Home experiments", "\(reflection.homeExperimentCount)", "house.fill")
            reflectionRow("Recipes practiced", "\(reflection.recipeCount)", "book.pages.fill")
            reflectionRow("Meaningful memories", "\(reflection.meaningfulMemoryCount)", "heart.text.square.fill")
            if let favoriteCafe = reflection.favoriteCafe {
                reflectionRow("Cafe in your sip story", favoriteCafe, "sparkles")
            }
            if !reflection.neighborhoods.isEmpty {
                reflectionRow("Places explored", reflection.neighborhoods.joined(separator: " · "), "mappin.and.ellipse")
            }
        }
    }

    private var peoplePanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("People in your coffee story")
                .mugshotDisplay(size: 23)
                .accessibilityAddTraits(.isHeader)
                .foregroundColor(.espressoBrown)
            Text("Only you can see these counts. They come from the people currently tagged in your Mugshots.")
                .font(.subheadline)
                .foregroundColor(.secondaryText)

            ForEach(reflection.people.prefix(3)) { person in
                HStack(spacing: 10) {
                    MugshotAvatar(
                        name: person.personLabel,
                        size: 38,
                        imageURL: person.avatarURL
                    )
                    .accessibilityHidden(true)
                    Text("\(MugshotCount.sips(person.sipCount)) with \(person.personLabel)")
                        .font(.body.weight(.medium))
                        .foregroundColor(.espressoBrown)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .accessibilityIdentifier("journal.reflection.people")
    }

    private func caffeinePanel(_ caffeine: JournalCaffeineEstimate) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Caffeine estimate")
                .mugshotDisplay(size: 23)
                .accessibilityAddTraits(.isHeader)
                .foregroundColor(.espressoBrown)
            Text("About \(caffeine.roundedTotal) mg estimated caffeine")
                .font(.headline)
                .foregroundColor(.espressoBrown)
            Text(caffeine.totalEntries == 1 && caffeine.coveredEntries == 1
                 ? "Based on 1 sip" : caffeine.coverageText)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.mugshotSageText)
            Text("Calculated from traditional preparation averages (\(caffeine.referenceVersions.joined(separator: ", "))) using parser \(caffeine.parserVersions.joined(separator: ", ")). Unknown drinks are excluded. This is a personal journal estimate. It does not provide medical guidance.")
                .font(.subheadline)
                .foregroundColor(.secondaryText)
        }
    }

    private var milestonePanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Personal milestones")
                .mugshotDisplay(size: 23)
                .accessibilityAddTraits(.isHeader)
                .foregroundColor(.espressoBrown)
            ForEach(milestones) { milestone in
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(milestone.title).font(.headline)
                        Text(milestone.detail).font(.subheadline).foregroundColor(.secondaryText)
                    }
                } icon: {
                    Image(systemName: milestone.systemImage).foregroundColor(.mugshotSageText)
                }
            }
        }
    }

    @MainActor
    private func prepareShare() {
        let card = JournalReflectionShareCard(reflection: reflection)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 2
        let caption = "My \(periodLabel) coffee reflection in Mugshot: \(reflection.headline)."
        if let image = renderer.uiImage {
            shareItems = [image, caption]
        } else {
            shareItems = [caption]
        }
        showsShareSheet = true
    }

    private func reflectionRow(_ title: String, _ value: String, _ icon: String) -> some View {
        let vertical = textSize >= .xxLarge
        let layout = vertical
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return layout {
            Label {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
            } icon: {
                if !vertical {
                    Image(systemName: icon)
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(width: 24)
                }
            }
            .labelStyle(.automatic)
            if !vertical { Spacer(minLength: 0) }
            Text(value)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.espressoBrown)
                .multilineTextAlignment(vertical ? .leading : .trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
struct JournalPeopleRecapPreviewHost: View {
    private let reflection = JournalReflectionSummary(
        period: ProcessInfo.processInfo.arguments.contains("--ui-testing-reflection-year") ? .year : .month,
        startDate: Date(timeIntervalSince1970: 1_775_001_600),
        endDate: Date(timeIntervalSince1970: 1_777_680_000),
        entryCount: 36,
        cafeCount: 9,
        homeExperimentCount: 4,
        recipeCount: 2,
        favoriteDrink: "Cortados",
        favoriteCafe: "Nook Tiny Cafe & Market",
        neighborhoods: ["Charleston", "North Charleston"],
        meaningfulMemoryCount: 24,
        photoCount: 18,
        averageRating: 4.2,
        ratingChange: 0.2,
        caffeine: nil,
        people: [
            JournalPeopleCount(
                accountID: UUID(uuidString: "40000000-0000-4000-8000-000000000001")!,
                displayName: "Amanda",
                username: "amanda",
                avatarURL: nil,
                sipCount: 16,
                latestSharedSipAt: "2026-08-03T14:30:00Z"
            ),
            JournalPeopleCount(
                accountID: UUID(uuidString: "40000000-0000-4000-8000-000000000002")!,
                displayName: "Paul",
                username: "paul",
                avatarURL: nil,
                sipCount: 12,
                latestSharedSipAt: "2026-08-02T14:30:00Z"
            ),
            JournalPeopleCount(
                accountID: UUID(uuidString: "40000000-0000-4000-8000-000000000003")!,
                displayName: "Jake",
                username: "jake",
                avatarURL: nil,
                sipCount: 8,
                latestSharedSipAt: "2026-08-01T14:30:00Z"
            )
        ]
    )

    private var artwork: UIImage? {
        let renderer = ImageRenderer(content: JournalReflectionShareCard(reflection: reflection))
        renderer.scale = 2
        return renderer.uiImage
    }

    var body: some View {
        if ProcessInfo.processInfo.arguments.contains("--ui-testing-reflection-artwork") {
            if let artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 540)
                    .accessibilityLabel("Reflection artwork")
            }
        } else {
            JournalReflectionDetailView(
                reflection: reflection,
                entries: [],
                milestones: []
            )
        }
    }
}
#endif

private struct JournalReflectionShareCard: View {
    let reflection: JournalReflectionSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .firstTextBaseline) {
                Text("Mugshot")
                    .font(.system(size: 28, design: .serif))
                Spacer(minLength: 12)
                Text(periodLabel)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.roastBrown)
            }
            Rectangle().fill(Color.mugshotLine).frame(height: 1)

            Spacer(minLength: 0)

            Text(reflection.period == .month ? "MY MONTH IN COFFEE" : "MY YEAR IN COFFEE")
                .font(.system(size: 15, weight: .bold))
                .tracking(1.5)
                .foregroundStyle(Color.mugshotSageText)

            Text(reflection.favoriteDrink ?? reflection.headline)
                .font(.system(size: 52, design: .serif))
                .lineLimit(4)
                .minimumScaleFactor(0.58)
                .layoutPriority(1)

            if reflection.favoriteDrink != nil {
                Text("The drink I came back to most.")
                    .font(.system(size: 21))
                    .foregroundStyle(Color.roastBrown)
            }

            Spacer(minLength: 0)

            HStack(alignment: .bottom, spacing: 12) {
                shareFact("\(reflection.entryCount)", reflection.entryCount == 1 ? "SIP" : "SIPS")
                shareFact("\(reflection.cafeCount)", reflection.cafeCount == 1 ? "CAFE" : "CAFES")
                shareFact("\(reflection.photoCount)", reflection.photoCount == 1 ? "PHOTO" : "PHOTOS")
                MugsyCatalogView(pose: .journalKeeper, rendering: .artwork)
                    .frame(width: 120, height: 128)
            }
        }
        .foregroundStyle(Color.espressoBrown)
        .padding(42)
        .frame(width: 540, height: 675)
        .background(Color.creamWhite)
        .clipped()
    }

    private var periodLabel: String {
        reflection.period == .month
            ? reflection.startDate.formatted(.dateTime.month(.wide).year())
            : reflection.startDate.formatted(.dateTime.year())
    }

    private func shareFact(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(size: 40, design: .serif))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundColor(.espressoBrown)
            Text(label)
                .font(.system(size: 13, weight: .semibold))
                .tracking(0.8)
                .foregroundColor(.roastBrown)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct JournalReflectionActivityView: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
