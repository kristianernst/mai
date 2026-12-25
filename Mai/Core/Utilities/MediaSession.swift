import Foundation

extension URLSession {
    /// Keep library, search, artwork and lyrics responses out of the system
    /// disk cache. Mai owns the lifetime of its song index and memory caches.
    static let maiMedia: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        return URLSession(configuration: config, delegate: MediaRedirects(), delegateQueue: nil)
    }()
}

private final class MediaRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        // A proxy can serve different listeners under the same hostname.
        // Authenticated bridge API calls expect a direct response.
        let authenticated = task.originalRequest?.value(forHTTPHeaderField: "X-Mai-Token") != nil
        completionHandler(authenticated ? nil : request)
    }
}
