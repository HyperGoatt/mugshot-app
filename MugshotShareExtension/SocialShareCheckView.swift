#if DEBUG
import SwiftUI

/// An explicit diagnostic session intercepts the sheet before maps, OCR,
/// external processing or either inbox. It cannot save any library items.
struct SocialShareCheckView: View {
    let input: SocialShareInput
    let session: SocialShareCheck.Session
    let close: () -> Void
    @State private var record: SocialShareCheck.Record
    @State private var receipt = UUID()
    @State private var error: String?
    @State private var finished = false

    init(input: SocialShareInput, session: SocialShareCheck.Session, close: @escaping () -> Void) {
        self.input = input
        self.session = session
        self.close = close
        var value = SocialShareCheck.Record(observation: input.observation)
        #if targetEnvironment(simulator)
        value.origin = .fixture
        #endif
        _record = State(initialValue: value)
    }

    private var facts: SocialShareObservation { record.observation }
    private var title: String {
        if facts.multipleLinks { return "Several links arrived" }
        if facts.incomplete { return "Part of the share arrived" }
        if facts.url || facts.platform != nil {
            if facts.textSize == .none, facts.imageCount + facts.movieCount + facts.audioCount == 0 {
                return "Only a link arrived"
            }
            return facts.textSize == .none ? "A link with media offered" : "A link with text"
        }
        return facts.textSize == .none ? "Check the attachments" : "Text arrived"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(title).font(.system(.title2, design: .serif, weight: .bold))
                        .accessibilityIdentifier("shareCheck.title")
                    VStack(alignment: .leading, spacing: 10) {
                        LabeledContent("Link", value: facts.platform.map { $0.rawValue + (facts.shortLink ? " · Short" : "") } ?? (facts.url ? "Other" : "Unconfirmed"))
                        LabeledContent("Text beyond links", value: textSize)
                        LabeledContent("Media offered", value: "\(facts.imageCount) images · \(facts.movieCount) videos · \(facts.audioCount) audio")
                        if !input.caption.isEmpty {
                            DisclosureGroup("Compare with the caption") {
                                Text(input.caption).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }.padding().background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 16))
                    Text("A preview can count as media. Check only posts you have permission to test.")
                        .font(.footnote).foregroundStyle(Color.roastBrown)
                    VStack(alignment: .leading, spacing: 6) {
                        #if !targetEnvironment(simulator)
                        picker("Shared from", selection: $record.origin)
                        #endif
                        picker("Post type", selection: $record.example)
                        picker("Caption in the app", selection: $record.display)
                        picker("What came through", selection: $record.caption)
                        Toggle("Repeat of a previous test", isOn: $record.repeated)
                            .frame(minHeight: 44)
                    }
                    Text("Only these choices, file types, counts and text size ranges stay on this phone. The post, link and words stay out of the report. Nothing goes into your library.")
                        .font(.footnote).foregroundStyle(Color.roastBrown)
                    if let error { Text(error).accessibilityLabel("Share check failed. " + error) }
                }
                .padding(18)
            }
            .safeAreaInset(edge: .bottom) {
                Button("Record check", action: recordObservation)
                    .buttonStyle(RecipeActionStyle())
                    .accessibilityIdentifier("shareCheck.record")
                    .disabled(finished)
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(Color.creamWhite)
            }
            .background(Color.creamWhite)
            .navigationTitle("Share check")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: close) } }
        }
        .preferredColorScheme(.light)
        .foregroundStyle(Color.espressoBrown)
        .tint(Color.mugshotSageText)
    }

    private var textSize: String {
        switch facts.textSize {
        case .none: "None"
        case .short: "1–120 characters"
        case .medium: "121–1,000 characters"
        case .long: "Over 1,000 characters"
        }
    }

    private func picker<T: CaseIterable & RawRepresentable & Hashable>(_ label: String, selection: Binding<T>) -> some View where T.RawValue == String {
        LabeledContent(label) {
            Picker(label, selection: selection) {
                ForEach(Array(T.allCases), id: \.self) { value in Text(value.rawValue).tag(value) }
            }.labelsHidden()
        }
        .frame(minHeight: 44)
    }

    private func recordObservation() {
        guard !finished else { return }
        do {
            guard let store = SocialShareCheck.shared else { throw RecipeImportError.unavailable }
            try store.record(record, id: receipt, session: session)
            finished = true
            close()
        } catch {
            self.error = "This check couldn’t be recorded. Start a new test session in Mugshot."
        }
    }
}
#endif
