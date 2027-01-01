import Foundation
#if DEBUG
import CryptoKit
import MapKit
import SwiftUI
#endif

enum CafePlacePilot {
    static func verifiedID(for cafe: Cafe) -> String? {
        #if DEBUG
        return reviewed.resolve(apple: cafe.appleMapsPlaceID, remote: cafe.remoteCafeId)
        #else
        return nil
        #endif
    }

    #if DEBUG
    static let reviewed = CafePilotLinks(Bundle.main.object(forInfoDictionaryKey: "MUGSHOT_PILOT_LINKS") as? String)
    #endif
}

#if DEBUG
/// Device-specific verification snapshot. Keep raw catalog keys and search
/// inputs out of the app. A server decision always takes precedence.
struct CafePilotLinks {
    private let byIdentity: [String: String]

    static func digest(_ identity: String) -> String {
        SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    init(_ value: String?, now: Date = Date()) {
        let parts = (value ?? "").split(separator: ",", omittingEmptySubsequences: false)
        guard let header = parts.first, let timestamp = TimeInterval(header),
              (0...30 * 86400).contains(now.timeIntervalSince1970 - timestamp) else {
            byIdentity = [:]
            return
        }
        var entries = [String: String]()
        var conflicts = Set<String>()
        for part in parts.dropFirst() {
            let fields = part.split(separator: ":", omittingEmptySubsequences: false)
            guard fields.count == 2, fields[0].count == 64, fields[0].allSatisfy(\.isHexDigit),
                  let id = CafePlaceTarget.placeID(String(fields[1])) else { continue }
            let key = String(fields[0])
            if let existing = entries[key], existing != id { conflicts.insert(key) }
            entries[key] = id
        }
        byIdentity = entries.filter { !conflicts.contains($0.key) }
    }

    func resolve(apple: String?, remote: UUID?) -> String? {
        let a = apple?.remoteTrimmedNonEmpty.flatMap { byIdentity[Self.digest("apple:" + $0)] }
        let r = remote.flatMap { byIdentity[Self.digest("cafe:" + $0.uuidString.lowercased())] }
        if let a, let r { return a == r ? a : nil }
        return apple?.remoteTrimmedNonEmpty == nil ? r : a
    }
}

/// A development-only way to visit real Apple listings in the normal cafe sheet.
/// Resolving a listing never adds it to a collection or creates a visit.
struct CafePlaceTour: View {
    struct Stop: Identifiable {
        let id: String
        let title: String
        let address: String
        let number: String
    }

    static let stops = [
        Stop(id: "IAE3D4D1C087C6B6B", title: "Aviano Coffee",
             address: "244 Detroit St, Denver, CO", number: "244"),
        Stop(id: "I8F70206B7DA3ED80", title: "Olive & Finch",
             address: "1552 E 17th Ave, Denver, CO", number: "1552"),
        Stop(id: "I49D0BE70577EEA65", title: "Walnut Cafe",
             address: "3073 Walnut St, Boulder, CO", number: "3073"),
        Stop(id: "I319B4647AEE9470E", title: "Coava Coffee Roasters",
             address: "1300 SE Grand Ave, Portland, OR", number: "1300"),
        Stop(id: "I252C27C2DF9EBD89", title: "Thump Coffee",
             address: "25 NW Minnesota Ave, Bend, OR", number: "25"),
        Stop(id: "I824F78E329D0F075", title: "Doppio Coffee",
             address: "310 Oak St, Hood River, OR", number: "310")
    ]
    @ObservedObject var dataManager: DataManager
    @EnvironmentObject private var authModel: AppAuthModel
    @Environment(\.dismiss) private var dismiss
    @State private var presented: Cafe?
    @State private var selected: Stop?
    @State private var failed = false

    init(dataManager: DataManager, initial: Int? = nil) {
        self.dataManager = dataManager
        if let initial, Self.stops.indices.contains(initial) {
            _selected = State(initialValue: Self.stops[initial])
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Cafe field trip")
                        .font(.system(.largeTitle, design: .serif))
                    Text("These stops were outside Mugshot’s catalog when selected. Close a card to try another spot.")
                        .foregroundStyle(Color.roastBrown)
                    ForEach(Self.stops) { stop in
                        Button { selected = stop } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "cup.and.saucer.fill").foregroundStyle(Color.mugshotSageText)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(stop.title).font(.headline)
                                    Text(stop.address).font(.subheadline).foregroundStyle(Color.roastBrown)
                                }
                                Spacer()
                                if selected?.id == stop.id { ProgressView() }
                                else { Image(systemName: "chevron.right").font(.caption) }
                            }
                            .multilineTextAlignment(.leading)
                            .padding(16)
                            .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 18))
                        }
                        .disabled(selected != nil)
                    }
                    if failed { Text("Couldn’t confirm this Apple Maps location. Try again.") }
                }
                .foregroundStyle(Color.espressoBrown)
                .padding(20)
            }
            .background(Color.creamWhite)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task(id: selected?.id) {
                guard let stop = selected else { return }
                failed = false
                defer { if !Task.isCancelled { selected = nil } }
                do {
                    guard let id = MKMapItem.Identifier(rawValue: stop.id) else { failed = true; return }
                    let place = try await MKMapItemRequest(mapItemIdentifier: id).mapItem
                    guard !Task.isCancelled else { return }
                    guard place.identifier == id, let name = place.name,
                          CafeIdentity.normalizedName(name) == CafeIdentity.normalizedName(stop.title),
                          place.placemark.subThoroughfare == stop.number,
                          let coordinate = place.placemark.location?.coordinate else { failed = true; return }
                    presented = dataManager.appData.cafes.first { $0.appleMapsPlaceID == stop.id } ??
                        Cafe(name: stop.title, location: coordinate, address: stop.address,
                             appleMapsPlaceID: stop.id, placeCategory: "Coffee shop")
                } catch { if !Task.isCancelled { failed = true } }
            }
            .sheet(item: $presented) { cafe in
                CafeDetailView(cafe: cafe, dataManager: dataManager).environmentObject(authModel)
            }
        }
        .tint(.mugshotSageText)
        .preferredColorScheme(.light)
    }
}
#endif
