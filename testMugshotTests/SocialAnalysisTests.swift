#if DEBUG
import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import testMugshot

struct SocialAnalysisTests {
    @Test func aPublicPostKeepsLateInstructionsAndEvidenceFromEveryAvailableChannel() throws {
        let frames = (0..<182).map { SocialEvidence(kind: .frame, position: $0, text: "Menu \($0)") }
        let late: [SocialEvidence] = [
            .init(kind: .frame, position: 565, text: "A captioned still.", isSupportingDetail: true),
            .init(kind: .speech, position: 420, text: "Froth the milk.", channel: .timed),
            .init(kind: .frame, position: 565, text: "15 ml maple syrup"),
            .init(kind: .speech, position: 599, text: "Stir to finish.", channel: .spoken),
            .init(kind: .speech, position: 595, text: "Never publish this track.", channel: .noticeOnly),
            .init(kind: .speech, position: 601, text: "Past the duration limit.")
        ]
        let input = SocialReadingInput.publicPost(
            caption: "Snowdrop Latte @handle\nhttps://example.org/p?q=token\ninstagram.com\n\(UUID().uuidString)",
            location: "Snowdrop Cafe, Beacon", media: frames + late,
            images: [565: Data([1]), 600: Data(count: 200_000), 601: Data([2])], slides: false)
        #expect(input.contains { $0.kind == "speech" && $0.position == 599 })
        #expect(input.contains { $0.kind == "description" && $0.text == "A captioned still." && $0.jpeg == nil })
        #expect(input.contains { $0.kind == "subtitle" && $0.position == 420 })
        #expect(input.contains { $0.kind == "location" && $0.text == "Snowdrop Cafe, Beacon" })
        #expect(input.contains { $0.kind == "caption" && $0.text == "Snowdrop Latte" })
        #expect(input.contains { $0.jpeg == Data([1]) && $0.text == "15 ml maple syrup" })
        #expect(!input.contains { $0.text.contains("track") || $0.position > 600 })
        #expect(input.compactMap(\.jpeg).count == 1)
        #expect(input.count <= 24)
        #expect(input.map(\.position) == input.map(\.position).sorted())
        let roundTrip = try JSONDecoder().decode([SocialReadingInput].self, from: JSONEncoder().encode(input))
        #expect(input == roundTrip)
    }

    @Test func visualSamplesDropRepeatedCardsButKeepChangedAmountsAndClosingFrames() throws {
        let context = try #require(CGContext(data: nil, width: 1024, height: 576, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: 0.4, green: 0.9, blue: 0.5, alpha: 1)
        context.fill(CGRect(x: 22, y: 30, width: 100, height: 180))
        let card = try #require(context.makeImage())
        var samples = SocialMovieReader.ImageSamples()
        samples.consider(card, text: "1.5 ml syrup", position: 0, progress: 0)
        samples.consider(card, text: "1.5 ml syrup", position: 230, progress: 0.38)
        #expect(samples.images.keys.sorted() == [0])
        samples.consider(card, text: "15 ml syrup", position: 230, progress: 0.38)
        samples.consider(card, text: "Stir", position: 345, progress: 0.57)
        samples.consider(card, text: "15 ml honey", position: 390, progress: 0.65)
        samples.consider(card, text: "Finish", position: 599, progress: 0.999)
        #expect(samples.images.keys.sorted() == [0, 230, 390, 599])
        for bytes in samples.images.values {
            #expect((1...196_608).contains(bytes.count))
            let source = try #require(CGImageSourceCreateWithData(bytes as CFData, nil))
            let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(max(decoded.height, decoded.width) <= 768)
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            #expect(properties?[kCGImagePropertyGPSDictionary] == nil)
        }
    }

    @Test func publicSlidesPreserveOrderingAndRespectTheByteBudget() {
        let recipe = String(repeating: "20 ml syrup\n", count: 120)
        let slides = (1...10).map { SocialEvidence(kind: .slide, position: $0, text: "Part \($0)\n\(recipe)") }
        let photos = Dictionary(uniqueKeysWithValues: (1...10).map { ($0, Data([UInt8($0)])) })
        let input = SocialReadingInput.publicPost(caption: "", location: nil, media: slides, images: photos, slides: true)
        #expect(input.allSatisfy { $0.kind == "slide" && $0.text.utf8.count <= 1024 })
        #expect(input.compactMap(\.jpeg).count == 4)
        #expect(input.contains { $0.position == 10 && $0.jpeg == Data([10]) })
        #expect(input.reduce(0) { $0 + $1.text.utf8.count } <= 8192)
        #expect(input.count <= 24)
    }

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
