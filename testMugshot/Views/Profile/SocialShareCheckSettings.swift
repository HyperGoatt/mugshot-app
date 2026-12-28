#if DEBUG
import SwiftUI

/// Available only in the existing Developer area of a development build.
struct SocialShareCheckSettings: View {
    @State private var report: SocialShareCheck.Summary?
    @State private var error: String?
    @State private var clearing = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Form {
            Section {
                Text("See what arrives when you share from TikTok or Instagram.")
                    .font(.headline)
                Text("For 30 minutes, sharing to Mugshot opens a check instead of saving. Only use posts you have permission to test.")
                Text("Record a check to keep the counts and your choices here. The report excludes links, captions, images, videos and account details.")
                    .font(.callout).foregroundStyle(Color.roastBrown)
            }
            if let report {
                Section {
                    if report.active {
                        LabeledContent("Checks end", value: report.session.start.addingTimeInterval(1800), format: .dateTime.hour().minute())
                        Button("Finish and resume normal sharing") {
                            update { try $0.finish(report.session) }
                        }.accessibilityIdentifier("social.checkFinish")
                    } else {
                        Label("Normal sharing is back on", systemImage: "checkmark.circle")
                    }
                    LabeledContent("Recorded", value: String(report.entries))
                    LabeledContent("Only a link", value: String(report.linkOnly))
                    LabeledContent("Text beyond a link", value: String(report.withText))
                    LabeledContent("Media offered", value: String(report.withMedia))
                    Text("One share can include both text and media. An image may be a preview.")
                        .font(.footnote)
                } header: { Text("This session") }
                Section {
                    LabeledContent("Reported native shares", value: String(report.nativeCount))
                    LabeledContent("Reported repeats", value: String(report.repeats))
                    ForEach([SocialShareCheck.Origin.tiktok, .instagram], id: \.self) { source in
                        DisclosureGroup(source.rawValue) {
                            ForEach(SocialShareCheck.Example.allCases.filter { $0 != .unknown }, id: \.self) { kind in
                                let count = report.counts[source.rawValue + "/" + kind.rawValue] ?? 0
                                LabeledContent(kind.rawValue, value: String(count)).font(.callout)
                            }
                        }
                    }
                    Text("Use two distinct authorized posts of each type per app. Repeats, unclassified examples, pasted links, files and simulator checks do not count toward the 24.")
                        .font(.footnote)
                } header: { Text("Coverage") }
                Section {
                    Button("Clear checks", role: .destructive) { clearing = true }
                        .accessibilityIdentifier("social.checkClear")
                } footer: {
                    Text("Checks are temporary. Mugshot clears them on the next launch after 24 hours or when you clear them.")
                }
            } else {
                Section {
                    Button("Start 30-minute check") {
                        update { try $0.configure(["--check-social-shares"]) }
                    }.accessibilityIdentifier("social.checkBegin")
                }
            }
            if let error { Section { Text(error) } }
        }
        .navigationTitle("Share check")
        .tint(Color.mugshotSageText)
        .scrollContentBackground(.hidden).background(Color.creamWhite)
        .confirmationDialog("End the check and erase this session’s counts?", isPresented: $clearing,
                            titleVisibility: .visible) {
            Button("Clear checks", role: .destructive) { update { try $0.configure(["--end-share-check"]) } }
            Button("Cancel", role: .cancel) {}
        }
        .task(id: phase == .active ? (report?.active == true ? "running" : "open") : "away") {
            guard phase == .active else { return }
            update()
            if let report, report.active {
                let remaining = report.session.start.addingTimeInterval(1800).timeIntervalSinceNow
                do { try await Task.sleep(for: .seconds(max(0, remaining))) } catch { return }
                update()
            }
        }
    }

    private var check: SocialShareCheck? {
        #if targetEnvironment(simulator)
        let prefix = "--ui-testing-share-check="
        if MugshotLaunchEnvironment.isUITesting,
           let value = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix(prefix) }),
           let key = UUID(uuidString: String(value.dropFirst(prefix.count))) {
            return SocialShareCheck(root: FileManager.default.temporaryDirectory
                .appendingPathComponent("ShareCheck-" + key.uuidString))
        }
        #endif
        return SocialShareCheck.shared
    }

    private func update(_ change: (SocialShareCheck) throws -> Void = { _ in }) {
        do {
            guard let store = check else { throw RecipeImportError.unavailable }
            try change(store)
            report = try store.summary()
            error = nil
        } catch {
            self.error = "Couldn’t open the share check. Try again."
        }
    }
}
#endif
