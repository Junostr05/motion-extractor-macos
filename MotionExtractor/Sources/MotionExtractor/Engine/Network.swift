import Foundation

/// The only two things the app ever fetches: release information and downloads.
/// No cookies, no cache, no user data, a generic user agent.
enum Network {
    static let userAgent = "MotionExtractor"

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpAdditionalHeaders = ["User-Agent": userAgent]
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration)
    }()

    struct HTTPError: LocalizedError {
        let status: Int
        var errorDescription: String? { L("The server answered with status \(status).") }
    }

    static func get(_ url: URL) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(from: url)
        let http = response as? HTTPURLResponse
        guard let http, (200..<300).contains(http.statusCode) else { throw HTTPError(status: http?.statusCode ?? 0) }
        return (data, http)
    }

    static func download(_ url: URL, to destination: URL,
                         progress: @escaping @Sendable (Double) -> Void) async throws {
        let observer = DownloadProgress(progress)
        let (file, response) = try await session.download(from: url, delegate: observer)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(status) else { throw HTTPError(status: status) }
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: file, to: destination)
    }

    private final class DownloadProgress: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let report: @Sendable (Double) -> Void
        private var observation: NSKeyValueObservation?
        init(_ report: @escaping @Sendable (Double) -> Void) { self.report = report }
        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
            observation = task.progress.observe(\.fractionCompleted) { [report] progress, _ in
                report(progress.fractionCompleted)
            }
        }
    }
}
