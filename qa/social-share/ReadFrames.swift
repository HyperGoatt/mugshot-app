// Compile on the Mac for the optional development reader. Preserve the
// position of every frame, including frames with no text.
import Foundation
import Vision
import CryptoKit

// Keys and the bounded reply arrive only over the private process pipe.
// The developer transfer carries the sealed result, never a raw transcript.
private struct Reply: Decodable {
    let session: UUID
    let slot: Int
    let key: Data
    let body: Data
}

private struct SharedPacket: Decodable {
    let session: UUID
    let name: String
    let key: Data
    let body: Data
}

if CommandLine.arguments.count == 2, let mode = CommandLine.arguments.last,
   mode == "--open-request" || mode == "--seal-shared" {
    let input = FileHandle.standardInput.readDataToEndOfFile()
    guard input.count <= 180_000,
          let packet = try? JSONDecoder().decode(SharedPacket.self, from: input),
          packet.key.count == 32, packet.name.utf8.count <= 128 else { exit(2) }
    let key = SymmetricKey(data: packet.key)
    let context = Data("MugshotReader-v2/\(packet.session.uuidString)/\(packet.name)".utf8)
    if mode == "--open-request" {
        guard packet.name.hasSuffix(".ask"), (29...540).contains(packet.body.count),
              let bytes = try? AES.GCM.open(AES.GCM.SealedBox(combined: packet.body), using: key,
                                            authenticating: context) else { exit(2) }
        FileHandle.standardOutput.write(bytes)
    } else {
        guard packet.name.hasSuffix(".box") || packet.name.hasSuffix(".failed"),
              (1...131_072).contains(packet.body.count),
              let sealed = try? AES.GCM.seal(packet.body, using: key, authenticating: context).combined else { exit(2) }
        FileHandle.standardOutput.write(sealed)
    }
    exit(0)
}

if CommandLine.arguments.dropFirst() == ["--seal"] {
    let input = FileHandle.standardInput.readDataToEndOfFile()
    guard input.count <= 180_000,
          let reply = try? JSONDecoder().decode(Reply.self, from: input),
          (0..<24).contains(reply.slot), reply.key.count == 32, (1...131_072).contains(reply.body.count) else { exit(2) }
    let context = Data("MugshotReader-v1/\(reply.session.uuidString)/\(reply.slot)".utf8)
    guard let sealed = try? AES.GCM.seal(reply.body, using: SymmetricKey(data: reply.key),
                                         authenticating: context).combined else { exit(2) }
    FileHandle.standardOutput.write(sealed)
    exit(0)
}

let files = CommandLine.arguments.dropFirst()
guard (1...36).contains(files.count) else { exit(2) }
let result = try files.map { file in
    try autoreleasepool {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.customWords = ["espresso", "latte", "matcha", "tbsp", "tsp", "ml", "oz", "fl oz"]
        try VNImageRequestHandler(url: URL(fileURLWithPath: file)).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}
FileHandle.standardOutput.write(try JSONEncoder().encode(result))
