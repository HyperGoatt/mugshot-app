import CoreLocation
import Foundation

/// Only the public listing can identify a Places request. A remote UUID, a
/// personal pin, a notes field and an arbitrary website are never identifiers.
struct CafePlaceTarget: Hashable {
    let name: String
    let address: String
    let latitude: Double
    let longitude: Double
    let googleID: String?

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    init?(cafe: Cafe) {
        guard let point = cafe.location, Self.valid(point),
              let display = cafe.name.remoteTrimmedNonEmpty,
              let street = cafe.address.remoteTrimmedNonEmpty else { return nil }
        let catalogID = cafe.googlePlaceID?.remoteTrimmedNonEmpty.flatMap(Self.placeID)
        guard catalogID != nil || cafe.appleMapsPlaceID?.remoteTrimmedNonEmpty != nil else { return nil }
        googleID = catalogID
        name = display
        address = street
        latitude = point.latitude
        longitude = point.longitude
    }

    private static func valid(_ point: CLLocationCoordinate2D) -> Bool {
        CLLocationCoordinate2DIsValid(point) && (point.latitude != 0 || point.longitude != 0)
    }

    private static func placeID(_ value: String) -> String? {
        guard value.utf8.count <= 512, !value.isEmpty,
              value.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0)
                  || (48...57).contains($0) || $0 == 45 || $0 == 95 }) else { return nil }
        return value
    }

    /// A reverse lookup may return a nearby business or a building. No
    /// component content is presented until the response proves its identity.
    func matches(name candidate: String?, address street: String?,
                 coordinate point: CLLocationCoordinate2D, id: String?) -> Bool {
        guard let id, Self.placeID(id) != nil else { return false }
        if let googleID { return googleID == id }
        guard let candidate = candidate?.remoteTrimmedNonEmpty, Self.valid(point),
              CafeIdentity.normalizedName(name) == CafeIdentity.normalizedName(candidate),
              !CafeIdentity.normalizedName(name).isEmpty,
              CLLocation(latitude: latitude, longitude: longitude)
                  .distance(from: CLLocation(latitude: point.latitude, longitude: point.longitude)) <= 50
        else { return false }
        guard let street else { return false }
        return Self.sameStreet(address, street)
    }

    /// Preserve a query when a save or a catalog refresh only reformats the
    /// same storefront. A different ID, street or location starts fresh.
    func sameListing(as other: Self) -> Bool {
        guard googleID == other.googleID,
              CafeIdentity.normalizedName(name) == CafeIdentity.normalizedName(other.name),
              Self.sameStreet(address, other.address) else { return false }
        return CLLocation(latitude: latitude, longitude: longitude)
            .distance(from: CLLocation(latitude: other.latitude, longitude: other.longitude)) <= 15
    }

    private static func sameStreet(_ lhs: String, _ rhs: String) -> Bool {
        let aliases = ["street": "st", "avenue": "ave", "boulevard": "blvd", "highway": "hwy",
                       "road": "rd", "lane": "ln", "drive": "dr", "place": "pl", "court": "ct",
                       "north": "n", "south": "s", "east": "e", "west": "w",
                       "suite": "unit", "ste": "unit", "shop": "unit", "apt": "unit"]
        func parts(_ address: String) -> (street: [String], unit: String?) {
            let text = address.replacingOccurrences(of: "#", with: " unit ")
            let tokens = CafeIdentity.normalizedName(text).split(separator: " ").map { aliases[String($0)] ?? String($0) }
            let unit = tokens.firstIndex(of: "unit").flatMap { tokens.dropFirst($0 + 1).first }
            let firstLine = String(text.prefix { $0 != "," && !$0.isNewline })
            let street = CafeIdentity.normalizedName(firstLine).split(separator: " ")
                .map { aliases[String($0)] ?? String($0) }.prefix { $0 != "unit" }
            return (Array(street), unit)
        }
        let a = parts(lhs)
        let b = parts(rhs)
        guard a.street.count >= 2, a.street == b.street,
              a.street.contains(where: { $0.contains(where: \.isNumber) }) else { return false }
        return a.unit == b.unit
    }

    func listingURL(verifiedID: String?) -> URL? {
        var url = URLComponents(string: "https://www.google.com/maps/search/")
        var fields = [URLQueryItem(name: "api", value: "1"),
                      URLQueryItem(name: "query", value: [name, address].joined(separator: ", "))]
        if let id = (verifiedID ?? googleID).flatMap(Self.placeID) {
            fields.append(URLQueryItem(name: "query_place_id", value: id))
        }
        url?.queryItems = fields
        let escapedQuery = url?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        url?.percentEncodedQuery = escapedQuery
        return url?.url
    }
}
