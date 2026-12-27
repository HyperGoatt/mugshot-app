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
    private static let regularFrameLimit = 182
    private static let additionalFrameLimit = 10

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
        var notices = SocialReader.Rejections()

        mutating func incorporate(_ speech: Transcript, publicPost: Bool) {
            // Do not expand the inputs to the optional analysis of a
            // supplied file. Only direct reads can use a partial track.
            if speech.interrupted {
                incomplete = true
                if !publicPost { return }
                notices = notices.including(speech.notices)
            }
            if !publicPost || incomplete {
                evidence += speech.lines.map { .init(kind: .speech, position: $0.position, text: $0.text) }
            } else {
                evidence.append(contentsOf: speech.lines)
            }
            if publicPost && speech.lines.isEmpty { speechUnavailable = true }
        }
    }

    struct Transcript: Sendable {
        private(set) var lines = [SocialEvidence]()
        private(set) var notices = SocialReader.Rejections()
        private var remaining = RecipeReader.limit
        var interrupted = false

        mutating func receive(_ text: String, final: Bool, start: Double, limit: Double,
                              timing: [SocialEvidence.WordTime]? = nil) {
            guard final, !text.recipeTrim.isEmpty else { return }
            guard start.isFinite, start >= 0, start <= limit, start <= SocialPublicPost.maxSeconds else {
                interrupted = true
                return
            }
            guard lines.count < SocialEvidence.blockLimit, text.utf8.count <= remaining else {
                // Keep a negative signal from an otherwise valid final
                // utterance, without retaining it or expanding the budget.
                notices = notices.including(SocialReader.rejections(text, [], fragment: true))
                interrupted = true
                return
            }
            remaining -= text.utf8.count
            var line = SocialEvidence(kind: .speech, position: Int(start), text: text)
            if let timing, text.utf8.count <= 900, (3...128).contains(timing.count),
               timing.count == text.split(whereSeparator: \.isWhitespace).count,
               let first = timing.first, let last = timing.last,
               first.start >= start, last.end <= limit, last.end <= SocialPublicPost.maxSeconds,
               timing.allSatisfy({ $0.start.isFinite && $0.end.isFinite && $0.start < $0.end &&
                   (0...1).contains($0.confidence) }),
               zip(timing, timing.dropFirst()).allSatisfy({ $0.end <= $1.start }) {
                line.speechTimes = timing
            }
            lines.append(line)
        }
    }

    static func read(_ url: URL) async throws -> Result {
        try await read(url, includeImages: false)
    }

    static func read(_ url: URL, includeImages: Bool) async throws -> Result {
        try await read(url, includeImages: includeImages, publicPost: false)
    }

    static func readPost(_ url: URL, languageHint: String? = nil, progress: SocialDeviceReader.Progress? = nil) async throws -> Result {
        try await read(url, includeImages: false, publicPost: true, languageHint: languageHint, progress: progress)
    }

    /// Titles, place lists and closing recipe cards can occur with or without
    /// a location tag. Keep both ends dense and spread a fixed maximum cost
    /// through the middle. Attachments keep their separate, smaller limit.
    static func postTimes(for seconds: Double) throws -> [Double] {
        guard seconds.isFinite, seconds > 0, seconds <= SocialPublicPost.maxSeconds else {
            throw RecipeImportError.unsupported
        }
        guard seconds > 1 else { return seconds > 0.75 ? [0, seconds - 0.25] : [0] }
        let end = seconds - 0.25
        if seconds <= 20 {
            let count = min(20, Int(ceil(seconds * 2)))
            return (0..<count).map { end * Double($0) / Double(count - 1) }
        }
        let opening: [Double] = [0, 0.5, 1.5, 2.5, 3.5, 4.5, 5.5]
        let closing = [end - 2, end - 1, end]
        let middle = end - 2 - 5.5
        // Keep the interval at most one second for the first three
        // minutes of runtime. Longer clips still include their whole
        // timeline, with a bounded number of full-size OCR passes.
        let intervals = min(regularFrameLimit + 1 - opening.count - closing.count, Int(ceil(middle)))
        let through = (1..<intervals).map { 5.5 + middle * Double($0) / Double(intervals) }
        return opening + through + closing
    }

    /// Even indexes are the ordinary samples. Odd indexes are probes
    /// halfway between them. Look for a region where detail appeared
    /// and disappeared again. The thumbnail never provides text itself.
    static func selectingDetails(_ times: [Double], contrast: [Int: [Int]]) -> [Double] {
        guard times.count > 10 else { return times }
        var scenes: [(slot: Int, score: Int)] = []
        for i in 0..<(times.count - 1) {
            guard let left = contrast[2 * i], let right = contrast[2 * i + 2],
                  let middle = contrast[2 * i + 1], middle.count == 60,
                  left.count == middle.count, right.count == middle.count else { continue }
            // Replacing one card with another can reduce total contrast
            // even though an entirely new set of words became visible.
            let detail = middle.reduce(0, +)
            guard detail > 650, middle.filter({ $0 > 120 }).count >= 2 else { continue }
            func difference(_ neighbor: [Int]) -> Int {
                middle.indices.reduce(0) { $0 + abs(middle[$1] - neighbor[$1]) }
            }
            let score = min(detail, difference(left), difference(right))
            guard score > 650, score * 5 > detail else { continue }
            scenes.append((i, score))
        }
        var selected = times
        // A higher-contrast midpoint cannot evict a low-contrast sign.
        let limit = min(additionalFrameLimit, max(2, times.count / 6))
        let ranked = scenes.sorted { $0.score == $1.score ? $0.slot < $1.slot : $0.score > $1.score }
        for scene in ranked.prefix(limit) {
            let i = scene.slot
            selected.append((times[i] + times[i + 1]) / 2)
        }
        return selected.sorted()
    }

    /// A small, fixed grid of local contrast values supports light or
    /// dark lettering. It contains no reusable image or recognized text.
    private static func detailGrid(_ image: CGImage) -> [Int]? {
        let width = 72, height = 120
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return withExtendedLifetime(context) {
            var grid = [Int](repeating: 0, count: 60)
            for y in 1..<height {
                for x in 1..<width {
                    let i = y * width + x
                    let value = Int(pixels[i])
                    let edge = max(abs(value - Int(pixels[i - 1])), abs(value - Int(pixels[i - width])))
                    if edge > 22 { grid[(y / 12) * 6 + x / 12] += edge - 22 }
                }
            }
            return grid
        }
    }

    /// Work in small batches so a long clip cannot queue a movie's worth
    /// of thumbnails. Failed probes leave the normal sample plan intact.
    private static func adaptiveTimes(_ times: [Double], asset: AVAsset,
                                      progress: SocialDeviceReader.Progress?) async throws -> [Double] {
        guard times.last ?? 0 > 10 else { return times }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 160, height: 160)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.08, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = generator.requestedTimeToleranceBefore
        defer { generator.cancelAllCGImageGeneration() }
        var probes = [CMTime]()
        var index: [Int64: Int] = [:]
        func enqueue(_ second: Double, at slot: Int) {
            let time = CMTime(seconds: second, preferredTimescale: 600)
            index[time.value] = slot
            probes.append(time)
        }
        for i in times.indices {
            enqueue(times[i], at: 2 * i)
            if i + 1 < times.count && times[i + 1] - times[i] > 0.75 {
                enqueue((times[i] + times[i + 1]) / 2, at: 2 * i + 1)
            }
        }
        guard probes.count > times.count else { return times }
        let deadline = ContinuousClock.now + .seconds(3)
        return try await withTaskCancellationHandler {
            var contrast = [Int: [Int]]()
            scan: for start in stride(from: 0, to: probes.count, by: 24) {
                await progress?(.scanning(done: start, total: probes.count))
                try Task.checkCancellation()
                guard ContinuousClock.now < deadline else { break }
                let batch = Array(probes[start..<min(start + 24, probes.count)])
                for await event in generator.images(for: batch) {
                    try Task.checkCancellation()
                    guard ContinuousClock.now < deadline else { break scan }
                    guard case let .success(time, image, _) = event,
                          let i = index[time.convertScale(600, method: .default).value] else { continue }
                    contrast[i] = autoreleasepool { detailGrid(image) }
                }
            }
            try Task.checkCancellation()
            return selectingDetails(times, contrast: contrast)
        } onCancel: {
            generator.cancelAllCGImageGeneration()
        }
    }

    /// Keep the time of recurring signs for speech alignment. The text
    /// parser deduplicates them separately. A blank image is a normal
    /// observation. An OCR failure cannot count as a complete read.
    static func recognizeFrame(at second: Int, publicPost: Bool, seen: inout Set<String>,
                               result: inout Result, recognize: () throws -> String) throws -> Int {
        do {
            let text = try autoreleasepool(invoking: recognize)
            // Only the attachment path ranks frames for a thumbnail.
            // Public evidence already preserves repeated sign positions.
            if publicPost || seen.insert(text.lowercased()).inserted {
                result.evidence.append(.init(kind: .frame, position: second, text: text))
                return publicPost ? 0 : min(text.count, 800)
            }
            return 0
        } catch RecipeImportError.unreadable {
            return 0
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            result.incomplete = true
            return 0
        }
    }

    private static func read(_ url: URL, includeImages: Bool, publicPost: Bool, languageHint: String? = nil,
                             progress: SocialDeviceReader.Progress? = nil) async throws -> Result {
        try SocialFiles.validateFile(url, limit: SocialFiles.movieLimit)
        let asset = AVURLAsset(url: url, options: [
            AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue
        ])
        let seconds = try await asset.load(.duration).seconds
        let plan = try publicPost ? postTimes(for: seconds) : sampleTimes(for: seconds)
        guard !(try await asset.loadTracks(withMediaType: .video)).isEmpty else {
            throw RecipeImportError.unsupported
        }
        let times = try await publicPost ? adaptiveTimes(plan, asset: asset, progress: progress) : plan
        let frames = AVAssetImageGenerator(asset: asset)
        frames.appliesPreferredTrackTransform = true
        let side: CGFloat = publicPost ? 1080 : 1280
        frames.maximumSize = CGSize(width: side, height: side)
        frames.requestedTimeToleranceBefore = CMTime(seconds: publicPost ? 0.08 : 0.2, preferredTimescale: 600)
        frames.requestedTimeToleranceAfter = frames.requestedTimeToleranceBefore
        var result = Result()
        var seen: Set<String> = []
        var samples = [Int: (position: Int, score: Int, bytes: Data)]()
        for (index, second) in times.enumerated() {
            if index.isMultiple(of: max(1, times.count / 24)) {
                await progress?(.frames(done: index, total: times.count))
            }
            try Task.checkCancellation()
            let time = CMTime(seconds: second, preferredTimescale: 600)
            do {
                let (image, decodedTime) = try await frames.image(at: time)
                result.framesDecoded += 1
                let actual = decodedTime.seconds
                let position = Int(actual.isFinite && actual >= 0 && actual <= seconds ? actual : second)
                let score = try recognizeFrame(at: position, publicPost: publicPost, seen: &seen, result: &result) {
                    try RecipeSourceLoader.recognizedText(in: image, detectLanguage: publicPost)
                }
                if includeImages, second <= 90 {
                    let segment = min(3, Int(4 * second / seconds))
                    if score > (samples[segment]?.score ?? -1),
                       let bytes = autoreleasepool(invoking: { Self.jpeg(image) }) {
                        samples[segment] = (position, score, bytes)
                    }
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
                result.incomplete = true
            }
        }
        await progress?(.frames(done: times.count, total: times.count))
        try Task.checkCancellation()
        if try await hasAudio(result: &result, load: { !(try await asset.loadTracks(withMediaType: .audio)).isEmpty }) {
            await progress?(.speech)
            try Task.checkCancellation()
            if #available(iOS 26.0, *), let speech = try? await spokenWords(
                asset, languageHint: languageHint, limit: publicPost ? SocialPublicPost.maxSeconds : localDurationLimit,
                includeTiming: publicPost) {
                result.incorporate(speech, publicPost: publicPost)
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

    static func hasAudio(result: inout Result, load: () async throws -> Bool) async throws -> Bool {
        do {
            let present = try await load()
            try Task.checkCancellation()
            return present
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            // A missing track is a normal silent film. If track metadata
            // itself failed, retain the visual results for manual review.
            result.incomplete = true
            result.speechUnavailable = true
            return false
        }
    }

    static func speechLocale(_ hint: String?, installed: [Locale]) -> Locale? {
        let requested = Locale(identifier: hint ?? "en")
        // Region spellings can differ between the post and the installed
        // assets. Never feed a known language into a different one.
        return installed.first(where: { $0.identifier(.bcp47) == requested.identifier(.bcp47) })
            ?? installed.first(where: { $0.language.languageCode == requested.language.languageCode })
    }

    /// Keep correspondence only when every spoken word is one timed run.
    /// Missing marks, scripts without token boundaries and short clips
    /// retain the original whole utterance and its timestamp.
    @available(iOS 26.0, *)
    static func speechTimes(_ text: AttributedString) -> [SocialEvidence.WordTime]? {
        let raw = String(text.characters)
        guard raw.utf8.count <= 900, raw.contains(where: { ".!?。！？".contains($0) }) else { return nil }
        let words = raw.split(whereSeparator: \.isWhitespace)
        guard (3...128).contains(words.count) else { return nil }
        var clocks = [SocialEvidence.WordTime]()
        for run in text.runs {
            guard clocks.count < words.count,
                  String(text[run.range].characters).recipeTrim == words[clocks.count],
                  let time = run.audioTimeRange, let confidence = run.transcriptionConfidence else { return nil }
            clocks.append(.init(start: time.start.seconds, end: time.end.seconds, confidence: confidence))
        }
        return clocks.count == words.count ? clocks : nil
    }

    @available(iOS 26.0, *)
    private static func spokenWords(_ asset: AVAsset, languageHint: String?, limit: Double,
                                    includeTiming: Bool) async throws -> Transcript {
        guard SpeechTranscriber.isAvailable else { throw RecipeImportError.unsupported }
        let installed = await SpeechTranscriber.installedLocales
        guard let language = speechLocale(languageHint, installed: installed),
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
                                       reportingOptions: [], attributeOptions: includeTiming ?
                                           [.audioTimeRange, .transcriptionConfidence] : [])
        let analyzer = SpeechAnalyzer(modules: [module])
        let collect = Task { () -> Transcript in
            var transcript = Transcript()
            do {
                for try await word in module.results {
                    try Task.checkCancellation()
                    transcript.receive(String(word.text.characters), final: word.isFinal,
                                       start: word.range.start.seconds, limit: limit,
                                       timing: includeTiming && word.isFinal ? speechTimes(word.text) : nil)
                }
            } catch {
                transcript.interrupted = true
            }
            return transcript
        }
        return try await withTaskCancellationHandler {
            do {
                try Task.checkCancellation()
                guard let end = try await analyzer.analyzeSequence(from: file) else { throw RecipeImportError.unreadable }
                try Task.checkCancellation()
                try await analyzer.finalizeAndFinish(through: end)
                let result = await collect.value
                try Task.checkCancellation()
                return result
            } catch {
                collect.cancel()
                if !Task.isCancelled { await analyzer.cancelAndFinishNow() }
                try Task.checkCancellation()
                guard !(error is CancellationError) else { throw error }
                // A late analyzer failure must not erase finalized cues.
                // Cancellation of the requesting task still discards them.
                var partial = await collect.value
                try Task.checkCancellation()
                guard !partial.lines.isEmpty else { throw error }
                partial.interrupted = true
                return partial
            }
        } onCancel: {
            collect.cancel()
            Task { await analyzer.cancelAndFinishNow() }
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
