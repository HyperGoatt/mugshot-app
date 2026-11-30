#if DEBUG
import SwiftUI
import UserNotifications
import CoreGraphics

/// A local creative review surface. Preview actions never write Activity,
/// change reminder consent, contact a sender, or emit fixture analytics.
struct MugsyReminderStudioView: View {
    var onClose: (() -> Void)? = nil
    @EnvironmentObject private var authModel: AppAuthModel
    @State private var query = ""
    @State private var family = ""
    @State private var theme = ""
    @State private var occasionOnly = false
    @State private var region = "US"
    @State private var fixtureDate = Date(timeIntervalSince1970: 1_798_804_800)
    @State private var message: String?
    @State private var previewing = false
    @State private var previewIDs: [String] = []
    private let bank = MugsyNotificationCopyCatalog.load(version: 2)
    private let calendar = MugsyOccasionCatalog.load()

    init(onClose: (() -> Void)? = nil) { self.onClose = onClose }

    private var activeIDs: Set<String> {
        Set(calendar?.matching(date: fixtureDate, regionCode: region.isEmpty ? nil : region).map(\.id) ?? [])
    }
    private var filtered: [MugsyNotificationCopyTemplate] {
        (bank?.templates ?? []).filter {
            ((family.isEmpty && $0.family != .weeklyPour && $0.family != .onThisDay) || $0.family.rawValue == family)
                && (theme.isEmpty || $0.theme == theme)
                && (!occasionOnly || $0.occasionID.map { activeIDs.contains($0) } == true)
                && (query.isEmpty || "\($0.title) \($0.body) \($0.angle ?? "") \($0.theme ?? "")".localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                Text("A little personality, every time.")
                    .font(.system(.title2, design: .serif)).foregroundStyle(Color.espressoBrown)
                Text("Browse reviewed copy and try a local notification on this iPhone. Local previews test presentation, not APNs delivery. Tapping a preview returns to the app without creating Activity or opening a memory.")
                    .font(.caption).foregroundStyle(Color.roastBrown)
                if let bank {
                    let reflections = bank.templates.filter { $0.family == .weeklyPour || $0.family == .onThisDay }.count
                    Text("\(bank.templates.count - reflections) logging nudges · \(reflections) reflections")
                        .font(.headline).accessibilityIdentifier("mugsy.studio.bankCount")
                } else {
                    Text("The reviewed message bank is unavailable in this build.")
                        .foregroundStyle(Color.roastBrown)
                }
                GroupBox("Browse the bank") {
                    VStack(spacing: 12) {
                        Picker("Moment", selection: $family) {
                            Text("Logging reminders").tag("")
                            ForEach(MugsyNotificationFamily.allCases, id: \.rawValue) { Text($0.rawValue.replacingOccurrences(of: "_", with: " ").capitalized).tag($0.rawValue) }
                        }
                        Picker("Theme", selection: $theme) {
                            Text("Every theme").tag("")
                            ForEach(Array(Set(bank?.templates.compactMap(\.theme) ?? [])).sorted(), id: \.self) { Text($0.replacingOccurrences(of: "_", with: " ").capitalized).tag($0) }
                        }
                    }
                }
                GroupBox("Holiday preview") {
                    VStack(alignment: .leading, spacing: 12) {
                        DatePicker("Preview date", selection: $fixtureDate, displayedComponents: .date)
                            .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
                            .accessibilityIdentifier("mugsy.studio.previewDate")
                        Picker("Preview region", selection: $region) {
                            Text("United States").tag("US")
                            Text("Global dates only").tag("")
                        }
                        Toggle("Show date-matched messages", isOn: $occasionOnly)
                            .accessibilityIdentifier("mugsy.studio.occasionFilter")
                        Text(calendar?.matching(date: fixtureDate, regionCode: region.isEmpty ? nil : region).map(\.label).joined(separator: ", ").nilIfEmpty ?? "No reviewed occasion for this date and region.")
                            .font(.caption).foregroundStyle(Color.roastBrown)
                        Text("Changes this preview only.").font(.caption).foregroundStyle(Color.secondaryText)
                    }
                }
                if let message { Text(message).font(.callout).foregroundStyle(Color.roastBrown).accessibilityIdentifier("mugsy.studio.previewStatus") }
                Text("\(filtered.count) messages").font(.caption).foregroundStyle(Color.secondaryText)
                ForEach(filtered) { template in
                    HStack(alignment: .center, spacing: 14) {
                        MugsyCatalogView(pose: MugsyCatalogPose(rawValue: template.pose) ?? .helpfulGuide,
                            rendering: .artwork, fillsArtworkFrame: true)
                            .frame(width: 68, height: 84).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(template.title).font(.headline).foregroundStyle(Color.espressoBrown)
                            Text(template.body).font(.subheadline).foregroundStyle(Color.roastBrown)
                            Text([template.theme, template.angle, template.occasionID].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption2).foregroundStyle(Color.secondaryText)
                            Button("Preview on this iPhone") { Task { await preview(template) } }
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
                                .frame(minHeight: 44).disabled(previewing)
                                .accessibilityIdentifier("mugsy.studio.preview.\(template.id)")
                        }
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 18))
                    .accessibilityIdentifier("mugsy.studio.message.\(template.id)")
                }
            }.padding(20)
        }
        .background(Color.creamWhite).navigationTitle("Mugsy Reminder Studio")
        .navigationBarTitleDisplayMode(.inline).searchable(text: $query, prompt: "Find a message, angle or theme")
        .toolbar {
            if let onClose {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { cancelPreviews(); onClose() }.accessibilityIdentifier("mugsy.studio.done")
                }
            }
        }
        .onChange(of: authModel.authenticatedUser?.id) { _, _ in cancelPreviews() }
        .onDisappear { cancelPreviews() }
    }

    @MainActor private func preview(_ template: MugsyNotificationCopyTemplate) async {
        guard !previewing, !MugshotLaunchEnvironment.isUITesting,
              let owner = authModel.authenticatedUser?.id else { message = "Sign in to preview a notification on this iPhone."; return }
        previewing = true; defer { previewing = false }
        let center = UNUserNotificationCenter.current()
        do {
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined { _ = try await center.requestAuthorization(options: [.alert]) }
            guard authModel.authenticatedUser?.id == owner else { return }
            let permission = await center.notificationSettings()
            guard permission.authorizationStatus == .authorized || permission.authorizationStatus == .provisional else {
                message = "Allow notifications in iOS Settings to try this preview."; return
            }
            let content = UNMutableNotificationContent()
            content.title = template.title; content.body = template.body
            content.subtitle = "Mugsy Studio preview"
            content.interruptionLevel = .passive
            content.userInfo = ["mugsy_studio_preview": true, "studio_owner_id": owner.uuidString.lowercased()]
            if let plugins = Bundle.main.builtInPlugInsURL,
               let bundle = Bundle(url: plugins.appendingPathComponent("MugshotNotificationService.appex")),
               let source = bundle.url(forResource: template.asset, withExtension: "png") {
                let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MugsyStudio-" + UUID().uuidString, isDirectory: true)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let file = directory.appendingPathComponent("mugsy.png")
                try FileManager.default.copyItem(at: source, to: file)
                var options: [AnyHashable: Any] = [:]
                if let rect = MugsyNotificationAttachmentPolicy.thumbnailClippingRect(for: template.asset) {
                    options[UNNotificationAttachmentOptionsThumbnailClippingRectKey] = CGRectCreateDictionaryRepresentation(rect)
                }
                content.attachments = [try UNNotificationAttachment(identifier: "mugsy-studio", url: file, options: options)]
            }
            guard authModel.authenticatedUser?.id == owner else { return }
            let id = "mugsy-studio-" + UUID().uuidString
            try await center.add(.init(identifier: id, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)))
            previewIDs.append(id)
            if authModel.authenticatedUser?.id != owner { cancelPreviews(); return }
            message = "Preview scheduled. Your reminder choices are unchanged."
        } catch { message = "The preview couldn’t be scheduled. Please try again." }
    }

    private func cancelPreviews() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: previewIDs)
        center.removeDeliveredNotifications(withIdentifiers: previewIDs)
        previewIDs = []
    }
}

private extension String { var nilIfEmpty: String? { isEmpty ? nil : self } }
#endif
