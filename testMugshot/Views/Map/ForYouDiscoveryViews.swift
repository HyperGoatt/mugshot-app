import CoreLocation
import SwiftUI

private extension MapDiscoveryScope {
    @MainActor
    func select(in selection: Binding<Self>) {
        selection.wrappedValue = self
        MugshotAnalytics.shared.capture(.discovery(
            action: .scopeSelected,
            source: self == .forYou ? .forYou : .appleSearch,
            surface: .map,
            rankingVersion: self == .forYou ? ForYouRankingConfiguration.v1.version : nil,
            cafeID: nil
        ))
    }
}

struct MapDiscoveryScopeMenu: View {
    @Binding var selection: MapDiscoveryScope
    let isAuthenticated: Bool
    var showsPills = false
    var savedCategory: SavedCafeCategory? = nil
    var didChoose: (() -> Void)? = nil

    var body: some View {
        Menu {
            ForEach(MapDiscoveryScope.available(isAuthenticated: isAuthenticated)) { scope in
                Button {
                    didChoose?()
                    scope.select(in: $selection)
                } label: {
                    Label(scope.rawValue, systemImage: scope.icon)
                }
            }
        } label: {
            Image(systemName: showsPills || savedCategory != nil ? "slider.horizontal.3" : selection.icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(.mugshotSageText)
                .frame(width: 52, height: 52)
                .contentShape(Circle())
                .background(Color.foamWhite, in: Circle())
                .shadow(color: DesignSystem.cardShadow.color, radius: 8, y: 3)
        }
        .accessibilityIdentifier("map.discovery.scope")
        .accessibilityLabel("Map view: \(savedCategory?.rawValue ?? selection.rawValue)")
        .accessibilityHint("Shows map view choices")
    }
}

struct MapDiscoveryScopePills: View {
    @Binding var selection: MapDiscoveryScope
    let isAuthenticated: Bool
    let reduceMotion: Bool

    private var choices: [MapDiscoveryScope] {
        // Keep the default Visited scope within reach beside discovery.
        let order: [MapDiscoveryScope] = [.forYou, .all, .visited, .favorites, .wantToTry, .friends]
        let available = MapDiscoveryScope.available(isAuthenticated: isAuthenticated)
        return order.filter { available.contains($0) }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(choices) { scope in
                        pill(scope).id(scope)
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollClipDisabled()
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: selection, initial: true) { previous, current in
                guard choices.contains(current) else { return }
                // Minimal travel keeps the adjacent options in context.
                withAnimation(previous == current || reduceMotion ? nil : DesignSystem.Motion.base) {
                    proxy.scrollTo(current)
                }
            }
        }
    }

    private func pill(_ scope: MapDiscoveryScope) -> some View {
        let active = scope == selection
        return Button {
            guard !active || scope == .all else { return }
            scope.select(in: $selection)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: scope.icon)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(active ? Color.espressoBrown : .mugshotSageText)
                Text(scope.rawValue)
                    .font(.subheadline.weight(active ? .semibold : .medium))
            }
            .foregroundStyle(active ? Color.espressoBrown : .roastBrown)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(active ? Color.mugshotMint : .foamWhite, in: Capsule())
            .shadow(color: Color.espressoBrown.opacity(0.13), radius: 5, y: 2)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show \(scope.rawValue)")
        .accessibilityHint(scope.explanation)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("map.scope.\(scope)")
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
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        if textSize < .xxLarge {
                            MapExplorerImage()
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(recommendation.candidate.name)
                                .mugshotDisplay(size: 22)
                                .foregroundStyle(Color.espressoBrown)
                            if !travelSummary.isEmpty {
                                Text(travelSummary)
                                    .font(.footnote)
                                    .foregroundStyle(Color.roastBrown)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.roastBrown)
                            .accessibilityHidden(true)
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
                        .foregroundStyle(Color.espressoBrown)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Color.mugshotMint, in: Capsule())
                        .contentShape(Rectangle())
                }

                let saved = recommendation.candidate.isWantToTry
                Button(action: onWantToTry) {
                    Label(saved ? "Saved" : "Want to Try", systemImage: saved ? "bookmark.fill" : "bookmark")
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(saved ? Color.mugshotMint.opacity(0.22) : .foamWhite, in: Capsule())
                        .overlay(Capsule().stroke(Color.mugshotLine))
                        .contentShape(Rectangle())
                }
                .accessibilityAddTraits(saved ? .isSelected : [])
                .accessibilityHint(saved ? "Removes from Want to Try" : "Adds to Want to Try")
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.plain)
        }
        .padding(14)
        .cardStyle(radius: DesignSystem.Radius.heroCard)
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
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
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
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 5, leading: 0, bottom: 5, trailing: 0))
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
            .listStyle(.insetGrouped)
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
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: recommendation.candidate.isWantToTry ? "bookmark.fill" : "mappin")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Color.mugshotSageText)
                .frame(width: textSize.isAccessibilitySize ? 24 : 38, height: 38)
                .background(textSize.isAccessibilitySize ? Color.clear : Color.mugshotMint.opacity(0.28), in: Circle())
                .accessibilityLabel(recommendation.candidate.isWantToTry ? "Saved" : "Cafe")

            VStack(alignment: .leading, spacing: 4) {
                Text(recommendation.candidate.name)
                    .mugshotDisplay(size: 20)
                    .foregroundColor(.espressoBrown)
                    .fixedSize(horizontal: false, vertical: true)
                Text(recommendation.reason)
                    .font(.subheadline)
                    .foregroundColor(.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.roastBrown)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 48)
        .padding(12)
        .cardStyle(radius: DesignSystem.Radius.heroCard, shadow: DesignSystem.subtleShadow)
        .contentShape(Rectangle())
    }
}

struct StillLearningDiscoveryView: View {
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if textSize < .xxLarge {
                MapExplorerImage()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Mugshot is still learning your taste")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.espressoBrown)
                Text("Your picks get more personal as you log sips and save cafes.")
                    .font(.footnote)
                    .foregroundColor(.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .cardStyle(radius: DesignSystem.Radius.heroCard)
    }
}

private struct MapExplorerImage: View {
    var body: some View {
        Image(MugsyCatalogPose.mapExplorer.assetName)
            .resizable()
            .scaledToFit()
            .frame(width: 48, height: 48)
            .accessibilityHidden(true)
    }
}
