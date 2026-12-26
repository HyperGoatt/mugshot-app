#if DEBUG
@preconcurrency import AVFoundation
import Foundation
import ImageIO
import Speech
import UniformTypeIdentifiers

/// Reads only local files, including a bounded temporary copy for a new public share.
/// No playlist, remote reference, speech service or model download.
enum SocialMovieReader {
    private static let localDurationLimit: Double = 120

    /// A recipe may finish with a short list of amounts or the batch yield.
    /// Include the end of a longer clip without increasing the frame budget.
    static func sampleTimes(for seconds: Double) throws -> [Double] {
        guard seconds.isFinite, seconds > 0, seconds <= localDurationLimit else {
            throw RecipeImportError.unsupported
        }
        let count = min(45, Int(ceil(seconds)))
        guard count > 1 else { return [0] }
        // Audio can extend just past a whole second while the last frame
        // ends earlier. Leave a quarter-second margin for every duration.
        let last = seconds - 0.25
        return (0..<count).map { Double($0) * last / Double(count - 1) }
    }

    struct Result: Sendable {
        var evidence: [SocialEvidence] = []
        var incomplete = false
        var images: [Int: Data] = [:]
        var framesDecoded = 0
        var speechUnavailable = false
    }

    static func read(_ url: URL) async throws -> Result {
        try await read(url, includeImages: false)
    }

    static func read(_ url: URL, includeImages: Bool) async throws -> Result {
        try await read(url, includeImages: includeImages, publicPost: false)
    }

    static func readPost(_ url: URL, lookForTitle: Bool = false) async throws -> Result {
        try await read(url, includeImages: false, publicPost: true, lookForTitle: lookForTitle)
    }

    static func postTimes(for seconds: Double, lookForTitle: Bool) throws -> [Double] {
        let times = try sampleTimes(for: seconds)
        guard times.count > 24 else { return times }
        // A city-tagged clip may introduce the shop only in a short title.
        // Keep the first frame, then sample mid-second to avoid title
        // transitions. Spread the remaining budget through the last frame.
        let opening: [Double] = lookForTitle ? [0, 0.5, 1.5, 2.5, 3.5, 4.5] : []
        let start = lookForTitle ? 5.5 : 0
        let end = seconds - 0.25
        let remaining = 24 - opening.count
        return opening + (0..<remaining).map {
            start + (end - start) * Double($0) / Double(remaining - 1)
        }
    }

    private static func read(_ url: URL, includeImages: Bool, publicPost: Bool, lookForTitle: Bool = false) async throws -> Result {
        try SocialFiles.validateFile(url, limit: SocialFiles.movieLimit)
        let asset = AVURLAsset(url: url, options: [
            AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue
        ])
        let seconds = try await asset.load(.duration).seconds
        let times = try publicPost ? postTimes(for: seconds, lookForTitle: lookForTitle) : sampleTimes(for: seconds)
        guard !(try await asset.loadTracks(withMediaType: .video)).isEmpty else {
            throw RecipeImportError.unsupported
        }
        let frames = AVAssetImageGenerator(asset: asset)
        frames.appliesPreferredTrackTransform = true
        let side: CGFloat = publicPost ? 864 : 1280
        frames.maximumSize = CGSize(width: side, height: side)
        frames.requestedTimeToleranceBefore = CMTime(seconds: 0.2, preferredTimescale: 600)
        frames.requestedTimeToleranceAfter = frames.requestedTimeToleranceBefore
        var result = Result()
        var seen: Set<String> = []
        var samples = [Int: (position: Int, score: Int, bytes: Data)]()
        for second in times {
            try Task.checkCancellation()
            let time = CMTime(seconds: second, preferredTimescale: 600)
            do {
                let (image, _) = try await frames.image(at: time)
                result.framesDecoded += 1
                let text = try? autoreleasepool(invoking: { try RecipeSourceLoader.recognizedText(in: image) })
                let novel = text.map { seen.insert($0.ingredientKey).inserted } ?? false
                if let text, novel {
                    result.evidence.append(.init(kind: .frame, position: Int(second), text: text))
                }
                if includeImages, second <= 90 {
                    let segment = min(3, Int(4 * second / seconds))
                    let score = novel ? min(text?.count ?? 0, 800) : 0
                    if score > (samples[segment]?.score ?? -1),
                       let bytes = autoreleasepool(invoking: { Self.jpeg(image) }) {
                        samples[segment] = (Int(second), score, bytes)
                    }
                }
            } catch {
                try Task.checkCancellation()
                result.incomplete = true
            }
        }
        try Task.checkCancellation()
        if !(try await asset.loadTracks(withMediaType: .audio)).isEmpty {
            if #available(iOS 26.0, *), let speech = try? await spokenWords(asset) {
                result.evidence.append(contentsOf: speech)
                if publicPost && speech.isEmpty { result.speechUnavailable = true }
            } else if publicPost {
                result.speechUnavailable = true
            } else {
                result.incomplete = true
            }
        }
        try Task.checkCancellation()
        for sample in samples.values { result.images[sample.position] = sample.bytes }
        result.evidence.sort { $0.position < $1.position }
        return result
    }

    /// Render into a fresh bitmap. No movie metadata, GPS, file name or
    /// original attachment goes into this transient, bounded JPEG.
    private static func jpeg(_ image: CGImage) -> Data? {
        let scale = min(1, 768 / Double(max(image.width, image.height)))
        let width = max(1, Int(Double(image.width) * scale))
        let height = max(1, Int(Double(image.height) * scale))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let bytes = NSMutableData()
        guard let bitmap = context.makeImage(),
              let target = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(target, bitmap,
                                   [kCGImageDestinationLossyCompressionQuality: 0.72] as CFDictionary)
        guard CGImageDestinationFinalize(target), bytes.length <= 196_608 else { return nil }
        return bytes as Data
    }

    @available(iOS 26.0, *)
    private static func spokenWords(_ asset: AVAsset) async throws -> [SocialEvidence] {
        guard SpeechTranscriber.isAvailable,
              let language = await SpeechTranscriber.installedLocales.first(where: { $0.language.languageCode == "en" }),
              let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw RecipeImportError.unsupported
        }
        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent("MugshotAudio-" + UUID().uuidString)
        try manager.createDirectory(at: directory, withIntermediateDirectories: false,
                                    attributes: [.protectionKey: FileProtectionType.complete])
        defer { try? manager.removeItem(at: directory) }
        let audio = directory.appendingPathComponent("excerpt.m4a")
        try await export.export(to: audio, as: .m4a)
        try Task.checkCancellation()
        let file = try AVAudioFile(forReading: audio)
        let module = SpeechTranscriber(locale: language, transcriptionOptions: [],
                                       reportingOptions: [], attributeOptions: [])
        let analyzer = SpeechAnalyzer(modules: [module])
        let collect = Task { () throws -> [SocialEvidence] in
            var lines = [SocialEvidence]()
            for try await word in module.results {
                try Task.checkCancellation()
                let start = word.range.start.seconds
                guard start.isFinite, start >= 0, start <= localDurationLimit else { continue }
                lines.append(.init(kind: .speech, position: Int(start), text: String(word.text.characters)))
            }
            return lines
        }
        do {
            guard let end = try await analyzer.analyzeSequence(from: file) else { throw RecipeImportError.unreadable }
            try Task.checkCancellation()
            try await analyzer.finalizeAndFinish(through: end)
            return try await collect.value
        } catch {
            collect.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }
}

extension SocialTicket {
    /// Preserve the original caption results and exclusions. Machine-read
    /// quantities require review even when a caption names the same drink.
    mutating func incorporate(_ result: SocialMovieReader.Result, suggestions: SocialFindings? = nil) {
        let local = SocialReader.read(source: source, caption: "", supplemental: result.evidence)
        var more = suggestions ?? local
        if suggestions != nil {
            // Keep useful local discoveries if a model omitted them. A
            // conflicting local measurement must never be filed silently.
            for draft in local.recipes {
                if let index = more.recipes.firstIndex(where: { $0.drink.name.ingredientKey == draft.drink.name.ingredientKey }) {
                    let proposed = more.recipes[index].drink.items
                    if draft.drink.items.contains(where: { local in
                        local.amount != nil && !proposed.contains {
                            $0.name.ingredientKey == local.name.ingredientKey && $0.quantity == local.quantity
                        }
                    }) {
                        more.recipes[index].warn("Compare the amounts with the original video.")
                    }
                } else { more.recipes.append(draft) }
            }
            for place in local.cafes where !more.cafes.contains(where: {
                $0.name.ingredientKey == place.name.ingredientKey &&
                    ($0.query.ingredientKey == place.query.ingredientKey || (place.city.isEmpty && place.area.isEmpty))
            }) {
                more.cafes.append(place)
                more.incomplete = true
            }
        }
        unavailable = result.evidence.isEmpty && more.isEmpty
        findings.incomplete = findings.incomplete || result.incomplete || more.incomplete || unavailable
        for part in more.recipes {
            if let index = findings.recipes.firstIndex(where: { $0.drink.name.ingredientKey == part.drink.name.ingredientKey }) {
                findings.recipes[index].warn("Compare the video and caption before saving the amounts.")
            } else if findings.recipes.count < 8 {
                findings.recipes.append(part)
            } else { findings.incomplete = true }
        }
        if findings.recipes.count > 1 {
            for index in findings.recipes.indices { findings.recipes[index].multipleFromPost = true }
        }
        for cafe in more.cafes where !findings.cafes.contains(where: { $0.query.ingredientKey == cafe.query.ingredientKey }) {
            if findings.cafes.count < 24 { findings.cafes.append(cafe) }
            else { findings.incomplete = true }
        }
        needsLookup = !findings.cafes.isEmpty
    }
}
#endif
