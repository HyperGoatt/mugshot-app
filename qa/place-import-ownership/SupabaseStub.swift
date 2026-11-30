// This module supplies only the SDK error used by the production coordinator.
// The standalone regression never loads credentials or opens a connection.
@_exported import Combine

public struct PostgrestError: Error {
    public let code: String?
}
