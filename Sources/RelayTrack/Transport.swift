import Foundation

struct HTTPResult {
    let status: Int
    let data: Data
}
protocol RelayTransport {
    func send(_ request: URLRequest) async throws -> HTTPResult
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
final class HTTPTransport: RelayTransport {
    private let session: URLSession
    init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForResource = 30
        session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }
    func send(_ request: URLRequest) async throws -> HTTPResult {
        do {
            let (bytes, response) = try await session.bytes(for: request)
            defer { bytes.task.cancel() }
            guard let http = response as? HTTPURLResponse else { throw RelayError.invalidResponse }
            var data = Data()
            for try await byte in bytes {
                guard data.count < 16384 else { throw RelayError.invalidResponse }
                data.append(byte)
            }
            return HTTPResult(status: http.statusCode, data: data)
        } catch let error as RelayError { throw error }
        catch { throw RelayError.network }
    }
    deinit { session.invalidateAndCancel() }
}
