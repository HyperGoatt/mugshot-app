#if DEBUG
import Foundation
import CryptoKit

/// Categorical provenance only. No post text, thumbnails or transcript in a receipt.
struct SocialImportEvidence: Codable, Equatable, Sendable {
    enum Source: String, Codable, Sendable {
        case caption, video, frames, photos, details, partial
        var label: String {
            switch self {
            case .caption: "Creator caption"
            case .video: "Video checked"
            case .frames: "Video frames checked"
            case .photos: "Photos checked"
            case .details: "Post details"
            case .partial: "Partial read"
            }
        }
    }
    let source: Source
    let tagged: Bool
    var channels: [String]?
    // Never persist this write precondition in the receipt or an export.
    var packetProof: Data?
    private enum CodingKeys: String, CodingKey { case source, tagged, channels }
    init(_ reading: SocialPostReader.Reading) {
        packetProof = reading.packetProof
        channels = reading.observedChannels
        switch reading.stage {
        case .caption, .captionOnly: source = .caption
        case .video: source = .video
        case .frames: source = .frames
        case .photos: source = .photos
        case .details: source = .details
        case .partial: source = .partial
        }
        tagged = reading.findings.cafes.contains { $0.tag != nil }
    }

    var summary: String {
        var labels = [source.label]
        if tagged || channels?.contains("location") == true { labels.append("Location tag") }
        if channels?.contains("caption") == true, source != .caption { labels.append("Caption") }
        if channels?.contains("speech") == true { labels.append("Speech") }
        if channels?.contains("subtitle") == true { labels.append("Subtitles") }
        if channels?.contains("frame") == true, source != .frames { labels.append("Frames") }
        if channels?.contains("slide") == true, source != .photos { labels.append("Photos") }
        if channels?.contains("description") == true { labels.append("Image description") }
        return labels.joined(separator: " · ")
    }
}

/// Keep the account choice outside individual tickets. Revocation cannot make a prior
/// share eligible again, even after re-enabling imports for the same account.
struct SocialAssistState: Codable, Equatable, Sendable {
    enum Job: String, Codable, Sendable {
        case ready, processing, checked, limited, unavailable
        var pending: Bool { self == .ready || self == .processing }
    }
    var version: UUID?
    var revoking: UUID?
    var choseDevice = false

    static func read(in directory: URL, owner: String) -> Self {
        guard owner.hasPrefix("user."),
              let bytes = try? Data(contentsOf: directory.appendingPathComponent("assisted.preference")),
              let state = try? JSONDecoder().decode(Self.self, from: bytes),
              state.version == nil || (state.revoking == nil && !state.choseDevice) else { return Self() }
        return state
    }

    /// Bind the completing read to its own evidence. The extension may be
    /// terminated between staging a packet and updating its ticket revision.
    static func proof(_ evidence: [SocialReadingInput]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        return Data(SHA256.hash(data: try encoder.encode(evidence)))
    }

    static func packet(_ id: UUID, in directory: URL) -> URL {
        directory.appendingPathComponent(id.uuidString + ".evidence")
    }

    struct Packet: Codable, Sendable {
        let version: Int
        let action: String
        let owner: UUID
        let job: UUID
        let consentVersion: UUID
        let evidence: [SocialReadingInput]

        static func load(_ ticket: SocialTicket, in directory: URL) throws -> Packet {
            guard let version = ticket.assistVersion,
                  SocialAssistState.read(in: directory, owner: ticket.owner).version == version
            else { throw RecipeImportError.changedAccount }
            let url = SocialAssistState.packet(ticket.id, in: directory)
            try SocialFiles.validateFile(url, limit: 1_100_000)
            let packet = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
            guard packet.version == 2, packet.action == "enqueue", packet.job == ticket.assistJob,
                  packet.owner == ticket.assistOwner, packet.consentVersion == version,
                  Date().timeIntervalSince(ticket.created) < 86_400,
                  (1...24).contains(packet.evidence.count) else { throw RecipeImportError.unavailable }
            return packet
        }
    }
}

extension SocialTicket {
    var assistOwner: UUID? { owner.hasPrefix("user.") ? UUID(uuidString: String(owner.dropFirst(5))) : nil }
    /// The local request starts before a short link is expanded. Only a
    /// verified canonical destination can name a paid job. Separate local
    /// tickets (including on another device) reuse the same server fence.
    var assistJob: UUID? { findings.credit.flatMap(jobForPost) }

    func jobForPost(_ credit: SocialPreviewCredit) -> UUID? {
        guard let actor = assistOwner, credit.valid(for: source),
              let destination = SocialPostLink(credit.canonical) else { return nil }
        let identity = ["social-read.v2", actor.uuidString, destination.identity, credit.handle]
            .joined(separator: "\n")
        var bytes = Array(SHA256.hash(data: Data(identity.utf8)).prefix(16))
        // UUIDv8 application-defined payload, RFC 9562 variant.
        bytes[6] = 0x80 | (bytes[6] & 0x0f)
        bytes[8] = 0x80 | (bytes[8] & 0x3f)
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    var awaitingAssist: Bool { assistState?.pending == true }
    var processingImport: Bool { awaitingAssist || media != nil || checkingConfirmedRecipe }
}

extension RecipeInbox {
    func assistPreference(_ owner: String) throws -> SocialAssistState {
        try socialDirectory(owner: owner) { SocialAssistState.read(in: $0, owner: owner) }
    }

    func setAssist(_ state: SocialAssistState, owner: String) throws {
        try socialDirectory(owner: owner) { directory in
            guard owner.hasPrefix("user."), UUID(uuidString: String(owner.dropFirst(5))) != nil,
                  state.version == nil || (!state.choseDevice && state.revoking == nil)
            else { throw RecipeImportError.changedAccount }
            let files = FileManager.default
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(state).write(to: directory.appendingPathComponent("assisted.preference"),
                                                   options: [.atomic, .completeFileProtection])
            if state.version == nil {
                for url in try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                    where url.pathExtension == "evidence" {
                    try? files.removeItem(at: url)
                }
            }
        }
    }

    func stageEvidence(_ evidence: [SocialReadingInput], for ticket: SocialTicket, credit: SocialPreviewCredit) throws {
        guard let version = ticket.assistVersion, let owner = ticket.assistOwner,
              let job = ticket.jobForPost(credit), ticket.findings.credit == nil || ticket.findings.credit == credit,
              ticket.readOnDevice == true, ticket.media == .preview, (1...24).contains(evidence.count),
              Date().timeIntervalSince(ticket.created) < 86_400 else { throw RecipeImportError.unavailable }
        let payload = SocialAssistState.Packet(version: 2, action: "enqueue", owner: owner,
                                               job: job, consentVersion: version, evidence: evidence)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        let bytes = try encoder.encode(payload)
        guard bytes.count <= 1_100_000 else { throw RecipeImportError.tooLarge }
        try socialDirectory(owner: ticket.owner, fromShare: true) { directory in
            guard try SocialFiles.read(ticket.id, in: directory, owner: ticket.owner) == ticket,
                  SocialAssistState.read(in: directory, owner: ticket.owner).version == version else {
                throw RecipeImportError.changedAccount
            }
            var url = SocialAssistState.packet(ticket.id, in: directory)
            try bytes.write(to: url, options: [.atomic, .completeFileProtection])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
        }
    }

    func evidenceDelivery(for ticket: SocialTicket) -> SocialDeviceReader.EvidenceDelivery? {
        guard SocialTicket.analysisPilot, let version = ticket.assistVersion,
              (try? assistPreference(ticket.owner))?.version == version else { return nil }
        return { parts, credit in
            guard !Task.isCancelled else { return }
            try? stageEvidence(parts, for: ticket, credit: credit)
        }
    }

    func finishAssistedSheet(_ ticket: SocialTicket, rejected: SocialReader.Rejections) throws -> SocialTicket {
        try replaceSocial(ticket, rejected: rejected, requiringStage: true)
    }

    func assistPacket(_ ticket: SocialTicket) throws -> (SocialAssistState.Packet, URL) {
        try socialDirectory(owner: ticket.owner, fromShare: true) { directory in
            guard ticket.awaitingAssist,
                  try SocialFiles.read(ticket.id, in: directory, owner: ticket.owner) == ticket else {
                throw RecipeImportError.changedAccount
            }
            return (try SocialAssistState.Packet.load(ticket, in: directory),
                    SocialAssistState.packet(ticket.id, in: directory))
        }
    }
}
#endif
