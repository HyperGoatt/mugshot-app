import MapKit
import SwiftUI

/// A temporary selection, in the order shown in Saved. Resolve IDs against
/// the active library so the map never needs a stored copy of a personal note.
struct SavedMapSelection: Identifiable {
    let id = UUID()
    let ownerID: UUID?
    let category: SavedCafeCategory
    let cafeIDs: [UUID]
    let missingLocations: Int

    static func canPlot(_ cafe: Cafe) -> Bool {
        guard let point = cafe.location else { return false }
        return CLLocationCoordinate2DIsValid(point)
    }

    init?(cafes: [Cafe], category: SavedCafeCategory, ownerID: UUID?) {
        var included = Set<UUID>()
        let matches = cafes.filter { included.insert($0.id).inserted }
        let mapped = matches.filter(Self.canPlot)
        guard !mapped.isEmpty else { return nil }
        self.ownerID = ownerID
        self.category = category
        cafeIDs = mapped.map(\.id)
        missingLocations = matches.count - mapped.count
    }

    func resolve(in library: [Cafe], ownerID: UUID?) -> [Cafe] {
        guard self.ownerID == ownerID else { return [] }
        let current = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return cafeIDs.compactMap { key in
            guard let cafe = current[key], Self.canPlot(cafe) else { return nil }
            if category == .favorites && !cafe.isFavorite { return nil }
            if category == .wantToTry && !cafe.wantToTry { return nil }
            return cafe
        }
    }

    /// Fit only the chosen places, including lists on both sides of the date line.
    static func region(for cafes: [Cafe]) -> MKCoordinateRegion? {
        let points = cafes.filter(canPlot).compactMap(\.location)
        guard let first = points.first else { return nil }
        let latitude = points.map(\.latitude)
        let minLat = latitude.min() ?? first.latitude
        let maxLat = latitude.max() ?? first.latitude
        let longitudes = points.map(\.longitude).sorted()
        var gap = -1.0
        var start = first.longitude
        for (index, longitude) in longitudes.enumerated() {
            let next = index + 1 < longitudes.count ? longitudes[index + 1] : longitudes[0] + 360
            if next - longitude > gap {
                gap = next - longitude
                start = next
            }
        }
        let arc = max(0, 360 - gap)
        var center = start + arc / 2
        if center > 180 { center -= 360 }
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: center),
            // Leave room above and below the pins for search, the Saved
            // summary, the location button and the horizontal cafe cards.
            span: MKCoordinateSpan(
                latitudeDelta: min(180, max(0.014, (maxLat - minLat) * 2.4)),
                longitudeDelta: min(360, max(0.014, arc * 1.7))
            )
        )
    }
}

struct SavedMapBanner: View {
    let selection: SavedMapSelection
    let count: Int
    let back: () -> Void
    let clear: () -> Void
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        HStack(spacing: 9) {
            Button(action: back) {
                Label("Saved", systemImage: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .labelStyle(.titleAndIcon)
                    .padding(.horizontal, 13).frame(minHeight: 44)
                    .background(Color.mugshotMint, in: Capsule())
            }
            .accessibilityLabel("Back to Saved")
            .accessibilityIdentifier("map.saved.back")
            VStack(alignment: .leading, spacing: 1) {
                if !size.isAccessibilitySize {
                    Text(selection.category.rawValue).font(.subheadline.weight(.semibold))
                }
                let places = MugshotCount.cafes(count)
                Text(places)
                    .font(.footnote)
                    .foregroundStyle(Color.roastBrown)
                    .accessibilityIdentifier("map.saved.count")
                if selection.missingLocations > 0 && !size.isAccessibilitySize {
                    Text("\(selection.missingLocations) without a location")
                        .font(.caption).foregroundStyle(Color.roastBrown)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: clear) {
                Image(systemName: "xmark").font(.body.weight(.medium))
                    .frame(width: 44, height: 44)
                    .background(Color.creamWhite, in: Circle())
            }
            .accessibilityIdentifier("map.saved.clear")
            .accessibilityLabel("Clear Saved results")
        }
        .foregroundStyle(Color.espressoBrown)
        .buttonStyle(.plain)
        .padding(7)
        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: Color.espressoBrown.opacity(0.12), radius: 8, y: 3)
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
    }
}

/// Keep the list's sort order. Only the selected place opens a detail sheet.
struct SavedMapCards: View {
    let cafes: [Cafe]
    @ObservedObject var dataManager: DataManager
    let open: (Cafe) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 12) {
                ForEach(cafes) { cafe in
                    Button { open(cafe) } label: {
                        HStack(spacing: 12) {
                            SavedCafeImage(cafe: cafe, dataManager: dataManager, communityImageURL: nil, size: 68)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(cafe.consumerDisplayName)
                                    .mugshotDisplay(size: 20)
                                    .lineLimit(2)
                                if let address = cafe.address.remoteTrimmedNonEmpty {
                                    Text(address).font(.footnote).foregroundStyle(Color.roastBrown).lineLimit(2)
                                }
                            }
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
                        }
                        .frame(maxWidth: .infinity, minHeight: 70)
                        .foregroundStyle(Color.espressoBrown)
                        .padding(12)
                        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
                        .shadow(color: Color.espressoBrown.opacity(0.13), radius: 7, y: 3)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("map.saved.cafe.\(cafe.id.uuidString)")
                    .accessibilityHint("Open cafe details")
                    .containerRelativeFrame(.horizontal) { length, _ in
                        min(390, max(210, length - (cafes.count > 1 ? 28 : 0)))
                    }
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .contentMargins(.vertical, 8, for: .scrollContent)
        .fixedSize(horizontal: false, vertical: true)
    }
}
