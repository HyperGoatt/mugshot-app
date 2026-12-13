import SwiftUI

struct CapturePreferencesView: View {
    @EnvironmentObject private var authModel: AppAuthModel
    @Environment(\.dismiss) private var dismiss

    @Environment(\.dynamicTypeSize) private var textSize
    let allowsSkipping: Bool

    @State private var usualDrinkFamilies: Set<String> = []
    @State private var cafeHomeHabit: String?
    @State private var discoveryIntents: Set<String> = []
    @State private var hasLoaded = false

    private let drinkFamilies = ["Coffee", "Tea", "Matcha", "Other"]
    private let habits = [
        PreferenceOption(id: "cafe", title: "Mostly cafe", icon: "cup.and.saucer.fill"),
        PreferenceOption(id: "home", title: "Mostly Home", icon: "house.fill"),
        PreferenceOption(id: "both", title: "A mix of both", icon: "arrow.left.arrow.right")
    ]
    private let intents = [
        PreferenceOption(id: "nearby", title: "Find nearby cafes", icon: "location.fill"),
        PreferenceOption(id: "friends", title: "Follow friends’ finds", icon: "person.2.fill"),
        PreferenceOption(id: "taste", title: "Understand my taste", icon: "sparkles"),
        PreferenceOption(id: "journal", title: "Remember every sip", icon: "cup.and.saucer.fill"),
        PreferenceOption(id: "home", title: "Improve home brewing", icon: "scalemass.fill")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    header
                    drinkSection
                    Divider()
                    habitSection
                    Divider()
                    discoverySection
                    preferenceImpactPreview

                    if let error = authModel.capturePreferencesError {
                        Text(error)
                            .font(.body.weight(.medium))
                            .foregroundColor(.roastBrown)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel("Preference save error. \(error)")
                    }

                    saveButton

                    if allowsSkipping {
                        Button {
                            Task {
                                if await authModel.skipCapturePreferences() {
                                    MugshotAnalytics.shared.capture(
                                        .capturePreferencesSkipped
                                    )
                                    dismiss()
                                }
                            }
                        } label: {
                            Text("Skip for now")
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .foregroundColor(.roastBrown)
                        .disabled(authModel.isSavingCapturePreferences)
                    }
                }
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 36)
            }
            .background(Color.creamWhite)
            .toolbar {
                if !allowsSkipping {
                    MugshotToolbarAction(placement: .topBarTrailing) {
                        Button("Cancel") { dismiss() }
                    }
                }
            }
        }
        .interactiveDismissDisabled(authModel.isSavingCapturePreferences)
        .onAppear {
            loadStoredPreferences()
            MugshotAnalytics.shared.capture(
                .capturePreferencesViewed(allowsSkipping: allowsSkipping)
            )
            MugshotAnalytics.shared.capture(
                .screenViewed(.capturePreferences, source: .sheet)
            )
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(allowsSkipping ? "Make Mugshot yours" : "Your coffee preferences")
                .mugshotDisplay(size: 30)
                .accessibilityAddTraits(.isHeader)
                .foregroundColor(.espressoBrown)
                .fixedSize(horizontal: false, vertical: true)

            Text("Your choices help shape Your Mix and suggested journal details. Everything here is optional.")
                .font(.body)
                .foregroundColor(.roastBrown)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var drinkSection: some View {
        preferenceSection(title: "What do you drink?", subtitle: "Choose as many as you like.") {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 26), count: textSize.isAccessibilitySize ? 1 : 2),
                alignment: .leading,
                spacing: 2
            ) {
                ForEach(drinkFamilies, id: \.self) { family in
                    optionRow(
                        PreferenceOption(id: family, title: family, icon: drinkIcon(for: family)),
                        isSelected: usualDrinkFamilies.contains(family)
                    ) {
                        toggle(family, in: &usualDrinkFamilies)
                    }
                }
            }
        }
    }

    private var habitSection: some View {
        preferenceSection(title: "Where do you usually sip?", subtitle: "Choose one. Tap it again to clear it.") {
            VStack(spacing: 2) {
                ForEach(habits) { option in
                    optionRow(option, isSelected: cafeHomeHabit == option.id) {
                        cafeHomeHabit = cafeHomeHabit == option.id ? nil : option.id
                    }
                }
            }
        }
    }

    private var discoverySection: some View {
        preferenceSection(title: "What interests you?", subtitle: "Choose as many as you like.") {
            VStack(spacing: 2) {
                ForEach(intents) { option in
                    optionRow(option, isSelected: discoveryIntents.contains(option.id)) {
                        toggle(option.id, in: &discoveryIntents)
                    }
                }
            }
        }
    }

    private var saveButton: some View {
        Button {
            Task {
                let preferences = CapturePreferences(
                    usualDrinkFamilies: Array(usualDrinkFamilies),
                    cafeHomeHabit: cafeHomeHabit,
                    discoveryIntents: Array(discoveryIntents),
                    setupCompletedAt: authModel.capturePreferences.setupCompletedAt
                )
                if await authModel.saveCapturePreferences(preferences) {
                    MugshotAnalytics.shared.capture(
                        .capturePreferencesCompleted(
                            selectedDrinkFamilyCount: usualDrinkFamilies.count,
                            selectedDiscoveryIntentCount: discoveryIntents.count,
                            hasHabit: cafeHomeHabit != nil
                        )
                    )
                    dismiss()
                }
            }
        } label: {
            HStack(spacing: 8) {
                if authModel.isSavingCapturePreferences {
                    ProgressView().tint(.foamWhite)
                }
                Text("Save preferences")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(authModel.isSavingCapturePreferences)
    }

    private func preferenceSection<Content: View>(
        title: String,
        subtitle: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Color.espressoBrown)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(Color.roastBrown)
            content()
        }
    }

    private var preferenceImpactPreview: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Preview", systemImage: impactIcon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.mugshotSageText)
            Text(impactTitle)
                .font(.headline)
                .foregroundStyle(Color.espressoBrown)
            Text(impactMessage)
                .font(.body)
                .foregroundStyle(Color.roastBrown)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
        .accessibilityElement(children: .combine)
    }

    private var impactTitle: String {
        if discoveryIntents.contains("nearby") { return "Find cafes on the Map" }
        if discoveryIntents.contains("friends") { return "Find friends’ picks in Your Mix" }
        if discoveryIntents.contains("taste") { return "See how your taste changes" }
        if discoveryIntents.contains("home") { return "Keep track of home brews" }
        return "Keep a journal of your sips"
    }

    private var impactMessage: String {
        var details: [String] = []
        if !usualDrinkFamilies.isEmpty {
            details.append("Drinks · \(usualDrinkFamilies.sorted().joined(separator: ", "))")
        }
        if let cafeHomeHabit {
            let habit = habits.first(where: { $0.id == cafeHomeHabit })?.title ?? cafeHomeHabit
            details.append(habit)
        }
        return details.isEmpty
            ? "Add drink or location preferences to see them here."
            : details.joined(separator: " · ")
    }

    private var impactIcon: String {
        if discoveryIntents.contains("nearby") { return "map.fill" }
        if discoveryIntents.contains("friends") { return "person.2.fill" }
        if discoveryIntents.contains("taste") { return "sparkles" }
        if discoveryIntents.contains("home") { return "house.fill" }
        return "book.closed.fill"
    }

    private func drinkIcon(for family: String) -> String {
        switch family {
        case "Coffee": return "cup.and.saucer.fill"
        case "Tea": return "mug.fill"
        case "Matcha": return "leaf.fill"
        default: return "ellipsis.circle.fill"
        }
    }

    private func optionRow(_ option: PreferenceOption, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if textSize <= .xLarge {
                    Image(systemName: option.icon)
                        .font(.subheadline)
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(width: 20)
                        .accessibilityHidden(true)
                }
                Text(option.title)
                    .font(.body)
                    .foregroundStyle(Color.espressoBrown)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 6)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func toggle(_ value: String, in values: inout Set<String>) {
        if values.contains(value) {
            values.remove(value)
        } else {
            values.insert(value)
        }
    }

    private func loadStoredPreferences() {
        guard !hasLoaded else { return }
        hasLoaded = true
        usualDrinkFamilies = Set(authModel.capturePreferences.usualDrinkFamilies)
        cafeHomeHabit = authModel.capturePreferences.cafeHomeHabit
        discoveryIntents = Set(authModel.capturePreferences.discoveryIntents)
    }
}

private struct PreferenceOption: Identifiable {
    let id: String
    let title: String
    let icon: String
}
