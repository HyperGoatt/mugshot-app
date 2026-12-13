import CoreLocation
import SwiftUI

struct MapDiscoveryScopeMenu: View {
    @Binding var selection: MapDiscoveryScope
    let isAuthenticated: Bool

    var body: some View {
        Menu {
            ForEach(MapDiscoveryScope.available(isAuthenticated: isAuthenticated)) { scope in
                Button {
                    selection = scope
                    MugshotAnalytics.shared.capture(.discovery(
                        action: .scopeSelected,
                        source: scope == .forYou ? .forYou : .appleSearch,
                        surface: .map,
                        rankingVersion: scope == .forYou ? ForYouRankingConfiguration.v1.version : nil,
                        cafeID: nil
                    ))
                } label: {
                    Label(scope.rawValue, systemImage: scope.icon)
                }
            }
        } label: {
            Image(systemName: selection.icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(.mugshotSageText)
                .frame(width: 52, height: 52)
                .contentShape(Circle())
                .background(Color.foamWhite, in: Circle())
                .shadow(color: DesignSystem.cardShadow.color, radius: 8, y: 3)
        }
        .accessibilityIdentifier("map.discovery.scope")
        .accessibilityLabel("Map view: \(selection.rawValue)")
        .accessibilityHint("Shows map view choices")
    }
}

struct ForYouRecommendationCard: View {
    let recommendation: ForYouRecommendation
    let walkingMinutes: Int?
    let onOpen: () -> Void
    let onDirections: () -> Void
    let onWantToTry: () -> Void

    private var distanceText: String? {
        guard let meters = recommendation.distanceMeters else { return nil }
        let formatter = MeasurementFormatter()
        formatter.unitStyle = .short
        formatter.unitOptions = .naturalScale
        formatter.numberFormatter.maximumFractionDigits = 1
        return formatter.string(from: Measurement(value: meters, unit: UnitLength.meters))
    }

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(recommendation.candidate.name)
                            .font(.system(textSize.isAccessibilitySize ? .body : .title3, design: .serif))
                            .foregroundStyle(Color.espressoBrown)
                        if !travelSummary.isEmpty {
                            Text(travelSummary)
                                .font(.footnote)
                                .foregroundStyle(Color.roastBrown)
                        }
                        Label(recommendation.reason, systemImage: evidenceIcon)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.mugshotSageText)
                        if !practicalTags.isEmpty {
                            Text(practicalTags.joined(separator: " · "))
                                .font(.footnote)
                                .foregroundStyle(Color.roastBrown)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.roastBrown)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("map.forYou.card")
            .accessibilityHint("Shows cafe details")

            let row = textSize >= .xxLarge
                ? AnyLayout(VStackLayout(spacing: 6))
                : AnyLayout(HStackLayout(spacing: 8))
            row {
                Button(action: onDirections) {
                    Label("Directions", systemImage: "arrow.turn.up.right")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())

                let saved = recommendation.candidate.isWantToTry
                Button(action: onWantToTry) {
                    Label(saved ? "Saved" : "Want to Try", systemImage: saved ? "bookmark.fill" : "bookmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(saved ? .isSelected : [])
                .accessibilityHint(saved ? "Removes from Want to Try" : "Adds to Want to Try")
            }
        }
        .padding(16)
        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: DesignSystem.Radius.card))
        .shadow(color: DesignSystem.cardShadow.color, radius: 8, y: 3)
    }

    private var travelSummary: String {
        [
            recommendation.candidate.availability == .verifiedOpen ? "Open" : nil,
            distanceText,
            walkingMinutes.map { "\($0) min walk" }
        ]
        .compactMap { $0 }
        .joined(separator: " · ")
    }

    private var evidenceIcon: String {
        switch recommendation.evidence.first?.kind {
        case .friendVisit: "person.crop.circle.fill"
        case .wantToTry: "bookmark.fill"
        case .practicalFit: "checkmark.seal.fill"
        case .drinkMatch: "cup.and.saucer.fill"
        case .publicList: "list.bullet.rectangle"
        case .publicMugshot: "camera.fill"
        case .nearby, .none: "location.fill"
        }
    }

    private var practicalTags: [String] {
        let labels: [String: String] = [
            "quiet": "Quiet",
            "wifi": "Wi-Fi",
            "outlets": "Outlets",
            "work_study": "Good for work",
            "table_space": "Table space",
            "accessible": "Accessible",
            "group_friendly": "Group friendly",
            "calm": "Calm"
        ]
        return recommendation.evidence
            .filter { $0.kind == .practicalFit }
            .flatMap(\.tags)
            .compactMap { labels[$0] }
            .reduce(into: [String]()) { result, label in
                if !result.contains(label) { result.append(label) }
            }
            .prefix(3)
            .map { $0 }
    }
}

struct ForYouListSheet: View {
    @Environment(\.dismiss) private var dismiss
    let recommendations: [ForYouRecommendation]
    let isStillLearning: Bool
    let onSelect: (ForYouRecommendation) -> Void

    private var grouped: [(ForYouSection, [ForYouRecommendation])] {
        ForYouSection.allCases.compactMap { section in
            let rows = recommendations.filter { $0.section == section }
            return rows.isEmpty ? nil : (section, rows)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if isStillLearning {
                    Section {
                        StillLearningDiscoveryView()
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                            .listRowBackground(Color.clear)
                    }
                }

                ForEach(grouped, id: \.0.id) { section, rows in
                    Section(section.title) {
                        ForEach(rows) { recommendation in
                            Button {
                                dismiss()
                                DispatchQueue.main.async {
                                    onSelect(recommendation)
                                }
                            } label: {
                                ForYouRecommendationRow(recommendation: recommendation)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if recommendations.isEmpty {
                    ContentUnavailableView(
                        "No picks here yet",
                        systemImage: "map",
                        description: Text("Move the map or search a city to explore nearby cafes.")
                    )
                    .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.creamWhite)
            .tint(.mugshotSageText)
            .navigationTitle("For You")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                MugshotToolbarAction(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("map.forYou.list")
    }
}

private struct ForYouRecommendationRow: View {
    let recommendation: ForYouRecommendation

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: recommendation.candidate.isWantToTry ? "bookmark.fill" : "mappin")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Color.mugshotSageText)
                .frame(width: 24)
                .accessibilityLabel(recommendation.candidate.isWantToTry ? "Saved" : "Cafe")

            VStack(alignment: .leading, spacing: 4) {
                Text(recommendation.candidate.name)
                    .font(.headline)
                    .foregroundColor(.espressoBrown)
                Text(recommendation.reason)
                    .font(.subheadline)
                    .foregroundColor(.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.roastBrown)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 5)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }
}

struct StillLearningDiscoveryView: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(.mugshotSageText)
                .frame(width: 36, height: 36)
                .background(Color.mugshotMint.opacity(0.32), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text("Mugshot is still learning your taste")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.espressoBrown)
                Text("Nearby cafes are ready now. Your picks get more personal as you log Mugshots and save places.")
                    .font(.footnote)
                    .foregroundColor(.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
