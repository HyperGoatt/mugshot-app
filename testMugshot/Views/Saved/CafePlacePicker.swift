import CoreLocation
import GooglePlacesSwift
import SwiftUI

/// No MapKit fields or device position are sent on the user's behalf.
/// Creating a new request is an explicit action, never a keystroke.
struct CafePlacePicker: View {
    var hidden = false
    var onUndo: (() -> Void)? = nil
    var isHidden: (String) -> Bool = { _ in false }
    let onSelection: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var submitted: String?
    @State private var attempt = UUID()
    @State private var status: String?
    @FocusState private var editing: Bool

    static func query(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return (3...160).contains(value.count) ? value : nil
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                if hidden {
                    HStack {
                        Label("Location hidden on this device.", systemImage: "checkmark.circle")
                            .font(.subheadline)
                        Spacer()
                        if let onUndo {
                            Button("Undo", action: onUndo)
                                .frame(minWidth: 44, minHeight: 44)
                                .accessibilityLabel("Undo hiding location")
                        }
                    }
                    .foregroundStyle(Color.mugshotSageText)
                }
                Text("Which location?")
                    .font(.system(.title, design: .serif))
                Text("Enter the cafe name and street or city. Google receives your search when you submit it. Check the address before choosing.")
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
                HStack(spacing: 8) {
                    TextField("Cafe name and location", text: $input)
                        .focused($editing)
                        .textContentType(.none)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit(search)
                        .padding(.leading, 14)
                        .accessibilityIdentifier("cafe.place.query")
                    Button(action: search) {
                        Image(systemName: "magnifyingglass").frame(width: 46, height: 46)
                    }
                    .accessibilityLabel("Search Google Maps")
                    .disabled(Self.query(input) == nil || !CafePlaces.enabled)
                }
                .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 16))
                if let status {
                    Text(status).font(.subheadline).foregroundStyle(Color.roastBrown)
                }
                if let submitted, Self.query(input) == submitted, CafePlaces.enabled {
                    results(for: submitted, token: attempt)
                        .id(attempt)
                } else {
                    Spacer()
                }
            }
            .frame(maxWidth: 620, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 18)
            .foregroundStyle(Color.espressoBrown)
            .tint(.mugshotSageText)
            .background(Color.creamWhite)
            .navigationTitle("Find on Google")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onChange(of: input) { _, _ in
                if submitted != nil {
                    submitted = nil
                    attempt = UUID()
                }
                status = nil
            }
        }
        .presentationDetents([.large])
    }

    private func search() {
        guard let value = Self.query(input), CafePlaces.enabled else { return }
        editing = false
        status = nil
        attempt = UUID()
        submitted = value
    }

    private func results(for value: String, token: UUID) -> some View {
        // Google's documented neutral bias for a text-only UI Kit search.
        let request = SearchByTextRequest(
            textQuery: value, placeProperties: [.placeID],
            locationBias: CircularCoordinateRegion(center: .init(latitude: 0, longitude: 0), radius: 0),
            maxResultCount: 5, isOpenNow: false, rankPreference: .relevance
        )
        return PlaceSearchView(
            request: .constant(.searchByText(request)),
            configuration: .init(content: [.address(), .type()], theme: CafePlaces.theme, selectable: true)
        )
        .onLoad { places in
            guard attempt == token else { return }
            status = places.isEmpty ? "No results. Try the street and city." : nil
        }
        .onRequestError { _ in
            guard attempt == token else { return }
            status = "Google couldn’t load locations. Search again to retry."
        }
        .onPlaceSelected { place in
            guard attempt == token, submitted == value else { return }
            guard let id = place.placeID.flatMap(CafePlaceTarget.placeID) else {
                status = "This listing has no usable ID. Choose another location."
                return
            }
            guard !isHidden(id) else {
                status = "You hid this location. Choose a different listing."
                return
            }
            attempt = UUID()
            submitted = nil
            onSelection(id)
            dismiss()
        }
    }
}
