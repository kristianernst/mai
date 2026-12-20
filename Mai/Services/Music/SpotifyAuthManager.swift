import AuthenticationServices
import CryptoKit
import Foundation
import UIKit

/// Minimal secret storage abstraction so `SpotifyAuthManager` uses `KeychainStore` in production
/// and an isolated in-memory store in unit tests.
protocol SecretStore: Sendable {
    func save(_ value: String, for key: String)
    func load(for key: String) -> String
    func delete(for key: String)
}

struct KeychainSecretStore: SecretStore {
    func save(_ value: String, for key: String) { KeychainStore.save(value, for: key) }
    func load(for key: String) -> String { KeychainStore.load(for: key) }
    func delete(for key: String) { KeychainStore.delete(for: key) }
}

/// Official Spotify OAuth 2.0 PKCE flow directly on iOS — zero backend or client secret needed.
/// Includes CSRF `state` verification and coalesced single-flight token refresh to prevent
/// concurrent rotating-token revocation.
@MainActor
final class SpotifyAuthManager: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let redirectURI = "mai://spotify-callback"
    private static let scopes = [
        "user-read-recently-played",
        "user-library-read",
        "user-library-modify",
        "user-read-playback-state",
        "user-modify-playback-state",
        "user-read-currently-playing"
    ].joined(separator: " ")

    private let session: URLSession
    private let secrets: any SecretStore
    private var authSession: ASWebAuthenticationSession?
    private var inFlightRefresh: Task<String, Error>?

    init(session: URLSession = .shared, secrets: any SecretStore = KeychainSecretStore()) {
        self.session = session
        self.secrets = secrets
        super.init()
    }

    var isConnected: Bool {
        !secrets.load(for: "spotify_refresh_token").isEmpty ||
        !secrets.load(for: "spotify_access_token").isEmpty
    }

    func disconnect() {
        inFlightRefresh?.cancel()
        inFlightRefresh = nil
        secrets.delete(for: "spotify_access_token")
        secrets.delete(for: "spotify_refresh_token")
        secrets.delete(for: "spotify_token_expiry")
    }

    func authorize(clientID: String) async throws {
        let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw MaiError.missingConfiguration("Add your Spotify Client ID from developer.spotify.com first.")
        }

        let verifier = generateCodeVerifier()
        let challenge = generateCodeChallenge(from: verifier)
        let expectedState = UUID().uuidString

        var components = URLComponents(string: "https://accounts.spotify.com/authorize")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: trimmed),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "scope", value: Self.scopes),
            URLQueryItem(name: "state", value: expectedState)
        ]

        guard let authURL = components.url else {
            throw MaiError.networkFailure("Invalid Spotify authorization URL.")
        }

        let callbackURL: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: authURL,
                callbackURLScheme: "mai"
            ) { url, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let url {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(throwing: MaiError.networkFailure("Spotify sign-in was cancelled."))
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.authSession = session
            session.start()
        }

        let queryItems = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let returnedState = queryItems.first(where: { $0.name == "state" })?.value
        guard returnedState == expectedState else {
            throw MaiError.networkFailure("Spotify OAuth state mismatch.")
        }
        guard let code = queryItems.first(where: { $0.name == "code" })?.value else {
            throw MaiError.networkFailure("Spotify did not return an authorization code.")
        }

        try await exchangeCode(code, verifier: verifier, clientID: trimmed)
    }

    func validAccessToken(clientID: String, forceRefresh: Bool = false) async throws -> String {
        if !forceRefresh {
            let accessToken = secrets.load(for: "spotify_access_token")
            let expiryRaw = Double(secrets.load(for: "spotify_token_expiry")) ?? 0
            if !accessToken.isEmpty && Date().timeIntervalSince1970 < (expiryRaw - 60) {
                return accessToken
            }
        }

        if let existing = inFlightRefresh {
            return try await existing.value
        }

        let refreshToken = secrets.load(for: "spotify_refresh_token")
        guard !refreshToken.isEmpty else {
            throw MaiError.notAuthenticated(.spotify)
        }

        let task = Task<String, Error> { @MainActor in
            defer { self.inFlightRefresh = nil }
            return try await self.refreshAccessToken(refreshToken: refreshToken, clientID: clientID)
        }
        inFlightRefresh = task
        return try await task.value
    }

    // MARK: - Token Exchange

    private func exchangeCode(_ code: String, verifier: String, clientID: String) async throws {
        var req = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let body = [
            "client_id": clientID,
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Self.redirectURI,
            "code_verifier": verifier
        ]
        req.httpBody = formEncoded(body)

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw MaiError.networkFailure("Spotify token exchange failed.")
        }

        let payload = try JSONDecoder().decode(TokenPayload.self, from: data)
        persist(payload)
    }

    private func refreshAccessToken(refreshToken: String, clientID: String) async throws -> String {
        var req = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let body = [
            "client_id": clientID,
            "grant_type": "refresh_token",
            "refresh_token": refreshToken
        ]
        req.httpBody = formEncoded(body)

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw MaiError.notAuthenticated(.spotify)
        }

        let payload = try JSONDecoder().decode(TokenPayload.self, from: data)
        persist(payload)
        return payload.accessToken
    }

    private func persist(_ payload: TokenPayload) {
        secrets.save(payload.accessToken, for: "spotify_access_token")
        if let refresh = payload.refreshToken, !refresh.isEmpty {
            secrets.save(refresh, for: "spotify_refresh_token")
        }
        let expiry = Date().timeIntervalSince1970 + Double(payload.expiresIn)
        secrets.save(String(expiry), for: "spotify_token_expiry")
    }

    // MARK: - PKCE Helpers

    private func generateCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 64)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URLEncodedString()
    }

    private func generateCodeChallenge(from verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64URLEncodedString()
    }

    private func formEncoded(_ dict: [String: String]) -> Data? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")
        let joined = dict.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return joined.data(using: .utf8)
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let windowScenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let activeScene = windowScenes.first(where: { $0.activationState == .foregroundActive })
            ?? windowScenes.first(where: { $0.activationState == .foregroundInactive })
            ?? windowScenes.first
        if let scene = activeScene {
            if let keyWindow = scene.windows.first(where: \.isKeyWindow) {
                return keyWindow
            }
            if let firstWindow = scene.windows.first {
                return firstWindow
            }
            return UIWindow(windowScene: scene)
        }
        preconditionFailure("No active UIWindowScene available for Spotify authentication.")
    }
}

private struct TokenPayload: Decodable {
    let accessToken: String
    let refreshToken: String?
    let expiresIn: Int

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
    }
}

private extension Data {
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
