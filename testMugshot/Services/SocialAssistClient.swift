#if DEBUG
import Foundation
import Supabase

/// Only the containing app has a Supabase session and can authorize a
/// background transfer, after rechecking the ticket and the signed-in owner.
struct SocialAssistClient {
    struct Request: Encodable, Sendable {
        let version = 2
        enum Action: String, Encodable { case consent, enqueue, status, cancel, ack }
        let action: Action
        let owner: UUID
        let consentVersion: UUID
        var job: UUID?
        var enabled: Bool?
    }

    typealias Reply = SocialJobReply

    typealias Authorize = @MainActor () throws -> URL
    var perform: @MainActor (Request, Authorize?) async throws -> Reply
    var cancelTransfer: @MainActor (UUID?) -> Void = { _ in }

    /// The extension receives a separate, expiring import pass. Only a live
    /// signed-in session with an existing opt-in can renew it.
    @MainActor static func renewSheetAccess(owner: UUID, version: UUID) async throws -> SocialSheetPass {
        struct RequestBody: Encodable {
            let version = 2
            let action = "grant"
            let owner, consentVersion: UUID
        }
        struct Grant: Decodable { let pass: String; let expires: TimeInterval }
        let client = try SupabaseClientProvider.shared.client()
        guard client.auth.currentUser?.id == owner else { throw RecipeImportError.changedAccount }
        let grant: Grant = try await client.functions.invoke("share-social-post", options: FunctionInvokeOptions(
            body: RequestBody(owner: owner, consentVersion: version)))
        try Task.checkCancellation()
        guard client.auth.currentUser?.id == owner else { throw RecipeImportError.changedAccount }
        return SocialSheetPass(owner: owner, version: version, origin: try SupabaseConfiguration.load().url,
                               pass: grant.pass, expires: grant.expires)
    }

    static let configured = Self(perform: { request, authorize in
        guard SocialTicket.analysisPilot else { throw RecipeImportError.unavailable }
        let client = try SupabaseClientProvider.shared.client()
        guard client.auth.currentUser?.id == request.owner else { throw RecipeImportError.changedAccount }
        let response: Reply
        if request.action == .enqueue {
            guard let job = request.job, let authorize else { throw RecipeImportError.missingDetails }
            let session = try await client.auth.session
            let configuration = try SupabaseConfiguration.load()
            guard session.user.id == request.owner, client.auth.currentUser?.id == request.owner,
                  configuration.url.scheme == "https", configuration.url.user == nil,
                  configuration.url.password == nil, configuration.url.query == nil,
                  configuration.url.fragment == nil else { throw RecipeImportError.changedAccount }
            var upload = URLRequest(url: configuration.url.appendingPathComponent("functions/v1/read-social-post"))
            upload.httpMethod = "POST"
            upload.setValue("application/json", forHTTPHeaderField: "Content-Type")
            upload.setValue("Bearer " + session.accessToken, forHTTPHeaderField: "Authorization")
            upload.setValue(configuration.publishableKey, forHTTPHeaderField: "apikey")
            try Task.checkCancellation()
            let url = try authorize()
            let bytes = try await SocialImportTransfer.shared.upload(upload, job: job, file: url)
            response = try JSONDecoder().decode(Reply.self, from: bytes)
        } else {
            response = try await client.functions.invoke("read-social-post", options: FunctionInvokeOptions(body: request))
        }
        try Task.checkCancellation()
        guard client.auth.currentUser?.id == request.owner else { throw RecipeImportError.changedAccount }
        return response
    }, cancelTransfer: { SocialImportTransfer.shared.cancel($0) })
}

/// Delegate transfers are file-backed so iOS can continue an accepted upload.
/// On process death the original private packet is retried under the same job
/// UUID. The server has one reservation per job and rejects changed evidence.
final class SocialImportTransfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let identifier = (Bundle.main.bundleIdentifier ?? "mugshot") + ".social-import.v2"
    @MainActor static let shared = SocialImportTransfer()
    @MainActor private var finish: (() -> Void)?
    @MainActor private var active = [Int: Upload]()
    private struct Upload {
        let task: URLSessionUploadTask
        let continuation: CheckedContinuation<Data, Error>
        var bytes = Data()
    }

    @MainActor private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        config.timeoutIntervalForResource = 120
        config.httpMaximumConnectionsPerHost = 1
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    @MainActor func reconnect(_ handler: @escaping () -> Void) {
        finish = handler
        _ = session
    }

    @MainActor func upload(_ request: URLRequest, job: UUID, file: URL) async throws -> Data {
        let task = session.uploadTask(with: request, fromFile: file)
        task.taskDescription = job.uuidString
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                active[task.taskIdentifier] = Upload(task: task, continuation: continuation)
                if Task.isCancelled { task.cancel() } else { task.resume() }
            }
        } onCancel: {
            task.cancel()
        }
    }

    @MainActor func cancel(_ job: UUID?) {
        for transfer in active.values where job == nil || transfer.task.taskDescription == job?.uuidString {
            transfer.task.cancel()
        }
        session.getAllTasks { tasks in
            for task in tasks where job == nil || task.taskDescription == job?.uuidString { task.cancel() }
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        MainActor.assumeIsolated {
            guard let size = active[dataTask.taskIdentifier]?.bytes.count else { return }
            guard data.count <= 262_144 - size else { dataTask.cancel(); return }
            active[dataTask.taskIdentifier]?.bytes.append(data)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        MainActor.assumeIsolated {
            guard let upload = active.removeValue(forKey: task.taskIdentifier) else { return }
            if let error { upload.continuation.resume(throwing: error) }
            else if (task.response as? HTTPURLResponse)?.statusCode == 200 {
                upload.continuation.resume(returning: upload.bytes)
            } else { upload.continuation.resume(throwing: RecipeImportError.unavailable) }
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        MainActor.assumeIsolated {
            let handler = finish
            finish = nil
            handler?()
        }
    }
}
#endif
