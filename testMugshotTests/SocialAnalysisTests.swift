#if DEBUG
import Foundation
import Testing
@testable import testMugshot

struct SocialAnalysisTests {
    @Test func localReadingIncludesTheEndOfALongerRecipeWithoutGrowingTheRequest() throws {
        for duration in [0.15, 1.001, 8.0, 10.007, 30.1, 91.17, 120.0] {
            let times = try SocialMovieReader.sampleTimes(for: duration)
            #expect(times.first == 0)
            #expect(times.count <= 45)
            #expect(times == times.sorted())
            #expect(times.allSatisfy { $0 >= 0 && $0 < duration })
            let last = try #require(times.last)
            #expect(duration - last <= 1)
            if duration > 1 { #expect(duration - last >= 0.249) }
        }
        for invalid in [Double.nan, .infinity, -.infinity, -1, 0, 120.001] {
            #expect(throws: RecipeImportError.self) { try SocialMovieReader.sampleTimes(for: invalid) }
        }
        let input = SocialReadingInput.build(evidence: [
            .init(kind: .speech, position: 91, text: "A late instruction"),
            .init(kind: .frame, position: 119, text: "The final amounts")
        ], images: [119: Data([1])])
        #expect(input.isEmpty)
    }

    @Test func aMinuteOfEvidenceFitsOneBoundedRequestWithoutLinksOrHandles() throws {
        let frames = (0..<45).map {
            SocialEvidence(kind: .frame, position: $0, text: "Frame \($0) 15 ml syrup @creator https://example.org/a?token=private")
        }
        let input = SocialReadingInput.build(evidence: frames + [
            .init(kind: .speech, position: 46, text: "Stir it into milk")
        ], images: [1: Data([1]), 14: Data([2]), 27: Data([3]), 40: Data([4])])
        #expect(input.count <= 24)
        #expect(input.compactMap(\.jpeg).count == 4)
        #expect(input.contains { $0.kind == "speech" })
        #expect(!input.contains { $0.text.contains("example") || $0.text.contains("@creator") || $0.text.contains("private") })
        #expect(input.map { $0.text.utf8.count }.reduce(0, +) <= 8_192)
        #expect(input.map(\.position) == input.map(\.position).sorted())
    }

    @Test func missingTextStillAllowsVisualAnalysisAndOnlyFourSmallImagesCanLeave() {
        let images = Dictionary(uniqueKeysWithValues: (0..<10).map { ($0, Data([$0 == 1 ? 1 : 2])) })
        let input = SocialReadingInput.build(evidence: [], images: images)
        #expect(input.count == 4)
        #expect(input.allSatisfy { $0.kind == "frame" && $0.text.isEmpty && $0.jpeg != nil })
        let huge = SocialReadingInput.build(evidence: [], images: [0: Data(count: 300_000), -1: Data([1]), 91: Data([1])])
        #expect(huge.isEmpty)
    }

    @Test func rawEvidenceDoesNotPersistOnTheTicket() throws {
        let evidence = [SocialEvidence(kind: .speech, position: 0, text: "sensitive excerpt")]
        let input = SocialReadingInput.build(evidence: evidence, images: [:])
        #expect(input.first?.text == "sensitive excerpt")
        let ticket = SocialTicket(owner: "guest", source: "", findings: .init())
        let stored = try JSONEncoder().encode(ticket)
        #expect(!String(decoding: stored, as: UTF8.self).contains("sensitive excerpt"))
    }
}
#endif
