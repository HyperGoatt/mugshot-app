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
            if speech.reviewOnly && !publicPost {
                incomplete = true
                return
            }
            if speech.interrupted {
                incomplete = true
                if !publicPost { return }
                notices = notices.including(speech.notices)
            }
            if !publicPost || incomplete || speech.reviewOnly {
                evidence += speech.lines.map {
                    .init(kind: .speech, position: $0.position, text: $0.text, channel: speech.reviewOnly ? .dictation : nil)
                }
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
        var reviewOnly = false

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

    static func readPost(_ url: URL, languageHint: String? = nil, includeImages: Bool = false,
                         progress: SocialDeviceReader.Progress? = nil) async throws -> Result {
        try await read(url, includeImages: includeImages, publicPost: true, languageHint: languageHint, progress: progress)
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
        let timer = SocialReadInterval(.scanning)
        defer { timer.finish() }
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
            // Attachments rank on text length. Public clips rank visual
            // evidence separately and preserve repeated sign positions.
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

    /// An MP4 may carry its own timed subtitle track in addition to
    /// sounds and pixels. Read the text portion only. The two-byte length
    /// excludes styling atoms, which are never evidence of a place or dose.
    static func subtitleText(_ packet: Data) throws -> String {
        guard (2...8192).contains(packet.count) else { throw RecipeImportError.unreadable }
        let count = packet.prefix(2).reduce(0) { ($0 << 8) | Int($1) }
        guard count <= packet.count - 2, count <= 1282 else { throw RecipeImportError.unreadable }
        let payload = packet.dropFirst(2).prefix(count)
        let unicode = payload.starts(with: [0xFE, 0xFF]) || payload.starts(with: [0xFF, 0xFE])
        guard !unicode || count.isMultiple(of: 2),
              let decoded = String(data: payload, encoding: unicode ? .utf16 : .utf8),
              let text = SocialPostHTTP.cueText(decoded.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}")),
                                                preservingLines: true) else {
            throw RecipeImportError.unreadable
        }
        return text
    }

    /// AVFoundation delivers a WebVTT sample as length-prefixed boxes.
    /// Read cue payloads only. Settings, notes and speaker labels can
    /// contain arbitrary words. They must not become a shop or ingredient.
    static func webSubtitle(_ packet: Data, start: Int, end: Int) throws -> [String] {
        guard (8...8192).contains(packet.count), start >= 0, start < end else { throw RecipeImportError.unreadable }
        func boxes(_ data: Data) throws -> [(String, Data)] {
            var parts = [(String, Data)]()
            var rest = data
            while !rest.isEmpty {
                guard rest.count >= 8, parts.count < 16 else { throw RecipeImportError.unreadable }
                let size = rest.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
                guard (8...rest.count).contains(size),
                      let type = String(data: rest.dropFirst(4).prefix(4), encoding: .ascii) else {
                    throw RecipeImportError.unreadable
                }
                parts.append((type, rest.dropFirst(8).prefix(size - 8)))
                rest = rest.dropFirst(size)
            }
            return parts
        }
        let entries = try boxes(packet)
        var lines = [String]()
        for (type, contents) in entries {
            if type == "vtta" { continue }
            if type == "vtte", entries.count == 1, contents.isEmpty { return [] }
            guard type == "vttc" else { throw RecipeImportError.unreadable }
            let fields = try boxes(contents)
            let texts = fields.filter { $0.0 == "payl" }
            guard fields.allSatisfy({ ["iden", "ctim", "sttg", "vsid", "payl"].contains($0.0) }),
                  texts.count == 1, let data = texts.first?.1, data.count <= 640,
                  let body = String(data: data, encoding: .utf8),
                  let text = SocialPostHTTP.webSubtitleText(body, start: start, end: end) else {
                throw RecipeImportError.unreadable
            }
            if !text.isEmpty { lines.append(text) }
        }
        return lines
    }

    /// Preserve one language and never turn chapter names or metadata
    /// into a transcript. A malformed or ambiguous track stays incomplete.
    private static func embeddedCaptions(_ asset: AVAsset, seconds: Double,
                                         language: String?, into lines: inout [SocialEvidence]) async throws {
        let tracks = try await asset.load(.tracks).filter {
            $0.mediaType == .subtitle || $0.mediaType == .text || $0.mediaType.rawValue == "subt"
        }
        guard !tracks.isEmpty else { return }
        guard tracks.count <= 8 else { throw RecipeImportError.tooLarge }
        var captions = [(AVAssetTrack, FourCharCode)]()
        for track in tracks {
            try Task.checkCancellation()
            let formats = try await track.load(.formatDescriptions)
            let codes = Set(formats.map { CMFormatDescriptionGetMediaSubType($0) })
            // A chapter track is often plain text. Only accept the
            // specific WebVTT format outside a subtitle track.
            guard codes.count == 1, let code = codes.first,
                  code == kCMSubtitleFormatType_WebVTT ||
                    (track.mediaType == .subtitle && code == kCMSubtitleFormatType_3GText) else {
                if track.mediaType == .subtitle { throw RecipeImportError.unsupported }
                continue
            }
            captions.append((track, code))
        }
        guard !captions.isEmpty else { return }
        if captions.count > 1 {
            let requested = SocialPublicPost.localeHint(language)?.split(separator: "-").first
            var matching = [(AVAssetTrack, FourCharCode)]()
            for entry in captions {
                let locale = try await entry.0.load(.languageCode)
                if let requested, SocialPublicPost.localeHint(locale)?.split(separator: "-").first == requested {
                    matching.append(entry)
                }
            }
            captions = matching
        }
        guard captions.count == 1, let (track, code) = captions.first else { throw RecipeImportError.unsupported }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        guard reader.canAdd(output) else { throw RecipeImportError.unsupported }
        reader.add(output)
        guard reader.startReading() else { throw RecipeImportError.unreadable }
        defer { if reader.status == .reading { reader.cancelReading() } }
        var packets = 0, bytes = 0, textBytes = 0
        var invalidText = false
        var previous = 0.0
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            packets += 1
            guard packets <= 2056 else { throw RecipeImportError.tooLarge }
            // Boundary markers have no samples and may have invalid times.
            if sample.numSamples == 0 && sample.totalSampleSize == 0 { continue }
            let time = sample.presentationTimeStamp.seconds
            let duration = sample.duration.seconds
            guard sample.numSamples == 1, time.isFinite, time >= previous, time < seconds,
                  duration.isFinite, duration > 0, time + duration <= seconds + 1,
                  let format = sample.formatDescription,
                  CMFormatDescriptionGetMediaSubType(format) == code,
                  let block = sample.dataBuffer else { throw RecipeImportError.unreadable }
            previous = time
            let size = CMBlockBufferGetDataLength(block)
            guard (2...8192).contains(size), size == sample.totalSampleSize,
                  bytes + size <= SocialPostHTTP.Part.subtitles.limit else { throw RecipeImportError.tooLarge }
            bytes += size
            var data = Data(count: size)
            let status = data.withUnsafeMutableBytes { raw -> OSStatus in
                guard let address = raw.baseAddress else { return -1 }
                return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: size, destination: address)
            }
            guard status == noErr else { throw RecipeImportError.unreadable }
            // One malformed cue rules out using this track for proposals.
            // Still check subsequent packets for a privacy or safety notice.
            let cues: [String]
            do {
                if code == kCMSubtitleFormatType_WebVTT {
                    cues = try webSubtitle(data, start: Int((time * 1000).rounded()),
                                           end: Int(((time + duration) * 1000).rounded()))
                    // Simultaneous speakers can disagree. Use the words
                    // for warnings only, never as a single instruction.
                    if cues.count > 1 { invalidText = true }
                } else {
                    cues = [try subtitleText(data)]
                }
            } catch {
                invalidText = true
                continue
            }
            for text in cues where !text.isEmpty {
                textBytes += text.utf8.count + (lines.isEmpty ? 0 : 1)
                guard textBytes <= 24 * 1024, lines.count < 1024 else { throw RecipeImportError.tooLarge }
                lines.append(.init(kind: .speech, position: Int(time), text: text, channel: .timed))
            }
        }
        guard !invalidText, reader.status == .completed else { throw RecipeImportError.unreadable }
    }



    /// Spend the existing 1080-square pixel budget along the long edge
    /// of a full-resolution 16:9 frame. Use the displayed orientation
    /// because the frame generator applies the preferred transform.
    static func recognitionFrameSize(
        publicPost: Bool, videoTracks: Int,
        load: () async throws -> (CGSize, CGAffineTransform, [CMFormatDescription])
    ) async throws -> CGSize {
        try Task.checkCancellation()
        guard publicPost else { return CGSize(width: 1280, height: 1280) }
        let ordinary = CGSize(width: 1080, height: 1080)
        guard videoTracks == 1 else { return ordinary }
        do {
            let (size, transform, formats) = try await load()
            try Task.checkCancellation()
            guard formats.count == 1, let format = formats.first, format.mediaType == .video,
                  format.mediaSubType == .h264 || format.mediaSubType == .hevc,
                  format.extensions[.containsAlphaChannel] == nil,
                  format.extensions[.hasLeftStereoEyeView] == nil, format.extensions[.hasRightStereoEyeView] == nil,
                  format.extensions[.hasAdditionalViews] == nil, format.extensions[.projectionKind] == nil,
                  size.width == CGFloat(format.dimensions.width), size.height == CGFloat(format.dimensions.height),
                  format.presentationDimensions() == size,
                  format.cleanAperture(originIsAtTopLeft: true) == CGRect(origin: .zero, size: size)
            else { return ordinary }
            let long = max(size.width, size.height)
            guard long >= 1440, long * 9 == min(size.width, size.height) * 16,
                  abs(transform.tx) <= long, abs(transform.ty) <= long else { return ordinary }
            // Ignore only the floating-point residue of a right angle.
            let epsilon: CGFloat = 1e-12
            let upright = abs(transform.a) == 1 && transform.a == transform.d &&
                abs(transform.b) < epsilon && abs(transform.c) < epsilon
            let sideways = abs(transform.b) == 1 && transform.b == -transform.c &&
                abs(transform.a) < epsilon && abs(transform.d) < epsilon
            guard upright || sideways else { return ordinary }
            if transform.tx != 0 || transform.ty != 0 {
                let bounds = CGRect(origin: .zero, size: size).applying(transform)
                guard abs(bounds.minX) < 0.000001, abs(bounds.minY) < 0.000001 else { return ordinary }
            }
            let portrait = (size.height > size.width) != sideways
            return portrait ? CGSize(width: 810, height: 1440) : CGSize(width: 1440, height: 810)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Optional sizing information must not prevent a normal read.
            try Task.checkCancellation()
            return ordinary
        }
    }

    /// Keep at most four JPEGs in memory throughout a read. Compare the
    /// low-resolution contrast pattern and the text together. A single
    /// changed measurement makes an otherwise similar card eligible.
    struct ImageSamples {
        private struct Candidate {
            let position: Int
            let detail: [Int]
            let text: String
            let score: Int
            let jpeg: Data
        }
        private var selected = [Int: Candidate]()

        var images: [Int: Data] {
            var output = [Int: Data]()
            for card in selected.values.sorted(by: { $0.score < $1.score }) {
                output[card.position] = card.jpeg
            }
            return output
        }

        mutating func consider(_ image: CGImage, text: String, position: Int, progress: Double) {
            let segment = min(3, Int(progress * 4))
            let label = text.lowercased().recipeTrim
            let detail = SocialMovieReader.detailGrid(image) ?? []
            let total = detail.reduce(0, +)
            var score = min(80, total / 200) + min(120, label.count)
            if label.recipeContains(#"\d\s*(?:ml|mg|g|oz|tsp|tbsp|shots?|cups?)\b"#) { score += 140 }
            if label.recipeContains(#"\b(?:roasters|cafe|coffee|directions|ingredients|correction)\b|📍"#) { score += 90 }
            if !label.isEmpty && (progress <= 0.08 || progress >= 0.92) { score += 40 }
            guard score > (selected[segment]?.score ?? -1) else { return }
            for existing in selected.values where existing.text == label && existing.detail.count == detail.count {
                let delta = detail.indices.reduce(0) { $0 + abs(detail[$1] - existing.detail[$1]) }
                if delta * 12 <= total { return }
            }
            guard let jpeg = SocialMovieReader.jpeg(image) else { return }
            selected[segment] = Candidate(position: position, detail: detail, text: label, score: score, jpeg: jpeg)
        }
    }

    /// The extension, memory-constrained devices and hot devices keep a
    /// single decoder at a time. The app can overlap the separate audio
    /// export with Vision without passing AVFoundation state between tasks.
    private static func overlappingSpeech(_ url: URL, language: String?) async -> Transcript? {
        guard #available(iOS 26.0, *), !Task.isCancelled else { return nil }
        let asset = AVURLAsset(url: url, options: [
            AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue
        ])
        return try? await spokenWords(asset, languageHint: language, limit: SocialPublicPost.maxSeconds,
                                      includeTiming: true)
    }

    private static func read(_ url: URL, includeImages: Bool, publicPost: Bool, languageHint: String? = nil,
                             progress: SocialDeviceReader.Progress? = nil) async throws -> Result {
        try SocialFiles.validateFile(url, limit: SocialFiles.movieLimit)
        let asset = AVURLAsset(url: url, options: [
            AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue
        ])
        let seconds = try await asset.load(.duration).seconds
        let plan = try publicPost ? postTimes(for: seconds) : sampleTimes(for: seconds)
        let videos = try await asset.loadTracks(withMediaType: .video)
        guard let video = videos.first else { throw RecipeImportError.unsupported }
        let times = try await publicPost ? adaptiveTimes(plan, asset: asset, progress: progress) : plan
        let frames = AVAssetImageGenerator(asset: asset)
        frames.appliesPreferredTrackTransform = true
        frames.maximumSize = try await recognitionFrameSize(publicPost: publicPost, videoTracks: videos.count) {
            try await video.load(.naturalSize, .preferredTransform, .formatDescriptions)
        }
        frames.requestedTimeToleranceBefore = CMTime(seconds: publicPost ? 0.08 : 0.2, preferredTimescale: 600)
        frames.requestedTimeToleranceAfter = frames.requestedTimeToleranceBefore
        var result = Result()
        if publicPost {
            var timed = [SocialEvidence]()
            do {
                try await embeddedCaptions(asset, seconds: seconds, language: languageHint, into: &timed)
                result.evidence = timed
            } catch {
                try Task.checkCancellation()
                // A partial track can still contain a privacy request.
                // Never use it to propose a save.
                result.notices = SocialReader.rejections("", timed, fragment: true)
                result.evidence = timed.map { .init(kind: .speech, position: $0.position,
                                                    text: $0.text, channel: .noticeOnly) }
                result.incomplete = true
            }
        }
        let sound = try await hasAudio(result: &result) {
            !(try await asset.loadTracks(withMediaType: .audio)).isEmpty
        }
        let overlap = publicPost && sound && Bundle.main.bundleURL.pathExtension == "app" &&
            ProcessInfo.processInfo.physicalMemory >= 4_000_000_000 &&
            ProcessInfo.processInfo.thermalState == .nominal && !ProcessInfo.processInfo.isLowPowerModeEnabled
        async let transcript = overlap ? overlappingSpeech(url, language: languageHint) : nil
        var seen: Set<String> = []
        let frameTimer = SocialReadInterval(.frames)
        var publicSamples = ImageSamples()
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
                // Only when the foreground host wants a private preview. Reuse
                // existing decodes without changing OCR or enhanced inputs.
                if let capture = SocialPosterSamples.active,
                   index == 0 || index == times.count * 3 / 4 || index == times.count - 1 {
                    capture.offer(image, at: .frame(index))
                }
                let actual = decodedTime.seconds
                let position = Int(actual.isFinite && actual >= 0 && actual <= seconds ? actual : second)
                let prior = result.evidence.count
                let score = try recognizeFrame(at: position, publicPost: publicPost, seen: &seen, result: &result) {
                    try RecipeSourceLoader.recognizedText(in: image, detectLanguage: publicPost)
                }
                if includeImages && publicPost {
                    let text = result.evidence.count > prior ? result.evidence[prior].text : ""
                    autoreleasepool {
                        publicSamples.consider(image, text: text, position: position, progress: second / seconds)
                    }
                } else if includeImages, second <= 90 {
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
        frameTimer.finish()
        await progress?(.frames(done: times.count, total: times.count))
        try Task.checkCancellation()
        if sound {
            await progress?(.speech)
            try Task.checkCancellation()
            let speech: Transcript?
            if overlap {
                speech = await transcript
            } else if #available(iOS 26.0, *) {
                speech = try? await spokenWords(asset, languageHint: languageHint,
                                               limit: publicPost ? SocialPublicPost.maxSeconds : localDurationLimit,
                                               includeTiming: publicPost)
            } else { speech = nil }
            if let speech {
                result.incorporate(speech, publicPost: publicPost)
            } else if publicPost {
                result.speechUnavailable = true
            } else {
                result.incomplete = true
            }
        }
        try Task.checkCancellation()
        if includeImages && publicPost { result.images = publicSamples.images }
        for sample in samples.values { result.images[sample.position] = sample.bytes }
        result.evidence.sort { $0.position < $1.position }
        return result
    }

    /// Render into a fresh bitmap. No movie metadata, GPS, file name or
    /// original attachment goes into this transient, bounded JPEG.
    fileprivate static func jpeg(_ image: CGImage) -> Data? {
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
        let timer = SocialReadInterval(.speech)
        defer { timer.finish() }
        let installed = SpeechTranscriber.isAvailable ? await SpeechTranscriber.installedLocales : []
        try Task.checkCancellation()
        var primary: SpeechTranscriber?
        if let language = speechLocale(languageHint, installed: installed) {
            let module = SpeechTranscriber(locale: language, transcriptionOptions: [],
                                           reportingOptions: [], attributeOptions: includeTiming ?
                                               [.audioTimeRange, .transcriptionConfidence] : [])
            // A listed locale may not have a usable input format.
            // Keep the existing behavior for separately attached movies.
            if !includeTiming { primary = module }
            else if !(await module.availableCompatibleAudioFormats).isEmpty { primary = module }
        }
        try Task.checkCancellation()
        // Only the public reader may use installed local dictation.
        let fallback = includeTiming && primary == nil ?
            speechLocale(languageHint, installed: await DictationTranscriber.installedLocales) : nil
        try Task.checkCancellation()
        var backup: DictationTranscriber?
        if let fallback {
            let module = DictationTranscriber(locale: fallback, contentHints: [], transcriptionOptions: [.punctuation],
                                              reportingOptions: [], attributeOptions: [])
            guard !(await module.availableCompatibleAudioFormats).isEmpty else { throw RecipeImportError.unsupported }
            backup = module
        }
        try Task.checkCancellation()
        guard primary != nil || backup != nil,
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
        if let primary {
            return try await transcribe(file, with: primary, text: { $0.text }, limit: limit, includeTiming: includeTiming)
        }
        guard let backup else { throw RecipeImportError.unsupported }
        var words = try await transcribe(file, with: backup, text: { $0.text }, limit: limit, includeTiming: false)
        words.reviewOnly = true
        return words
    }

    @available(iOS 26.0, *)
    private static func transcribe<Module: SpeechModule>(_ file: AVAudioFile, with module: Module,
                                                        text: @escaping @Sendable (Module.Result) -> AttributedString,
                                                        limit: Double, includeTiming: Bool) async throws -> Transcript {
        let analyzer = SpeechAnalyzer(modules: [module])
        let collect = Task { () -> Transcript in
            var transcript = Transcript()
            do {
                for try await word in module.results {
                    try Task.checkCancellation()
                    let value = text(word)
                    transcript.receive(String(value.characters), final: word.isFinal,
                                       start: word.range.start.seconds, limit: limit,
                                       timing: includeTiming && word.isFinal ? speechTimes(value) : nil)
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

#if DEBUG
/// A foreground reader can borrow at most four small, redrawn images during its
/// own read. Never part of a ticket, assistant payload, analytics or sync.
final class SocialPosterSamples: @unchecked Sendable {
    enum Slot: Hashable, Sendable { case creator, preview, frame(Int), slide(Int) }
    @TaskLocal static var active: SocialPosterSamples?
    private let lock = NSLock()
    private var samples = [Slot: Data]()

    func offer(_ image: CGImage, at slot: Slot) {
        if let jpeg = autoreleasepool(invoking: { SocialMovieReader.jpeg(image) }) { offer(jpeg, at: slot) }
    }

    func offer(_ data: Data, at slot: Slot) {
        guard !data.isEmpty, data.count <= 196_608 else { return }
        lock.lock()
        defer { lock.unlock() }
        guard samples.count < 4, !samples.values.contains(data) else { return }
        samples[slot] = data
    }

    func drain() -> [Slot: Data] {
        lock.lock()
        defer { lock.unlock() }
        let values = samples
        samples.removeAll()
        return values
    }
}
#endif
