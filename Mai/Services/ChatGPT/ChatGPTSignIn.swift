import AuthenticationServices
import CryptoKit
import Foundation
import Security
import UIKit

/// The OAuth conversation with OpenAI: asking, trading the code for tokens, renewing and revoking.
/// https://developers.openai.com/siwc/token-sharing-open-source/sign-in
struct ChatGPTSignIn: Sendable {
    /// Where OpenAI lives. A debug build can point at the fake one in `research/chatgpt`.
    struct Servers: Sendable {
        var issuer = "https://auth.openai.com"
        var api = "https://api.openai.com/v1"
    }

    struct Tokens: Decodable, Sendable {
        let access_token: String
        let refresh_token: String?
        let id_token: String?
        let expires_in: Double?
        let scope: String?
    }

    /// Who signed in, from an ID token that has been checked.
    struct Identity: Equatable, Sendable {
        let subject: String
        let name: String
        let email: String
    }

    /// Made fresh for every attempt.
    struct Attempt: Sendable {
        let state = Self.random(), nonce = Self.random(), verifier = Self.random()

        var challenge: String { Data(SHA256.hash(data: Data(verifier.utf8))).base64URL }

        private static func random() -> String {
            Data(SymmetricKey(size: .bits256).withUnsafeBytes(Array.init)).base64URL
        }
    }

    /// The client ID for a first sign-in. OpenAI answers with one that belongs to this listener.
    static let newClient = "dynamic_agent_client"
    static let planScope = "chatgpt.tokens.use.direct"
    private static let resource = "https://api.openai.com/v1"

    var servers = Servers()
    var session = URLSession.shared

    func page(for attempt: Attempt, client: String?, host: String, address: String, hint: (token: String, email: String)?, asksAgain: Bool) -> URL {
        var fields = [
            "client_id": client ?? Self.newClient, "ext_agent_host_id": host, "response_type": "code", "redirect_uri": address,
            "scope": "openid profile email offline_access resource.invoke \(Self.planScope)", "resource": Self.resource,
            "state": attempt.state, "nonce": attempt.nonce, "code_challenge_method": "S256", "code_challenge": attempt.challenge
        ]
        if client == nil { fields["agent_name_hint"] = "Juju" }
        if let hint {
            fields["id_token_hint"] = hint.token
            fields["login_hint"] = hint.email
        }
        if asksAgain { fields["prompt"] = "consent" }
        return URL(string: servers.issuer + "/api/accounts/authorize?" + Self.form(fields))!
    }

    func trade(code: String, attempt: Attempt, client: String, address: String) async throws -> Tokens {
        try await tokens(["grant_type": "authorization_code", "client_id": client, "code": code, "code_verifier": attempt.verifier,
                          "redirect_uri": address, "resource": Self.resource])
    }

    func renew(_ token: String, client: String) async throws -> Tokens {
        try await tokens(["grant_type": "refresh_token", "client_id": client, "refresh_token": token, "resource": Self.resource])
    }

    /// OpenAI says yes even when the token was dead already.
    func revoke(_ token: String, client: String) async throws {
        let place = try await directory().revocation_endpoint
        _ = try await post(place, ["token": token, "token_type_hint": "refresh_token", "client_id": client])
    }

    // MARK: - Checking who it is

    func identity(in token: String, client: String, nonce: String, now: Date = Date()) async throws -> Identity {
        let keys = try await get(directory().jwks_uri)
        return try Self.identity(in: token, keys: keys["keys"]?.list ?? [], issuer: servers.issuer, client: client, nonce: nonce, now: now)
    }

    static func identity(in token: String, keys: [JSON], issuer: String, client: String, nonce: String, now: Date) throws -> Identity {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, let header = Data(base64URL: parts[0]).flatMap({ try? JSONDecoder().decode(JSON.self, from: $0) }),
              let claims = Data(base64URL: parts[1]).flatMap({ try? JSONDecoder().decode(JSON.self, from: $0) }),
              let signature = Data(base64URL: parts[2]),
              header["alg"]?.text == "RS256", let kid = header["kid"]?.text,
              let key = keys.first(where: { $0["kid"]?.text == kid && $0["kty"]?.text == "RSA" }).flatMap(publicKey),
              SecKeyVerifySignature(key, .rsaSignatureMessagePKCS1v15SHA256, Data("\(parts[0]).\(parts[1])".utf8) as CFData, signature as CFData, nil)
        else { throw ChatGPTProblem.unexpected }

        let audience = claims["aud"]?.text.map { [$0] } ?? claims["aud"]?.list.compactMap(\.text) ?? []
        let expiry = claims["exp"]?.int ?? 0
        guard claims["iss"]?.text == issuer, audience.contains(client),
              audience.count == 1 || claims["azp"]?.text == client,
              Double(expiry) > now.timeIntervalSince1970 - 60, claims["nonce"]?.text == nonce,
              let subject = claims["sub"]?.text, !subject.isEmpty else { throw ChatGPTProblem.unexpected }
        return Identity(subject: subject, name: claims["name"]?.text ?? "", email: claims["email"]?.text ?? "")
    }

    /// Security wants the two numbers of an RSA key in DER.
    private static func publicKey(_ key: JSON) -> SecKey? {
        guard let modulus = key["n"]?.text.flatMap(Data.init(base64URL:)), let exponent = key["e"]?.text.flatMap(Data.init(base64URL:)) else { return nil }
        func field(_ tag: UInt8, _ content: Data) -> Data {
            let size = content.count
            let length: [UInt8] = size < 128 ? [UInt8(size)] : size < 256 ? [0x81, UInt8(size)] : [0x82, UInt8(size >> 8), UInt8(size & 0xff)]
            return Data([tag] + length) + content
        }
        func integer(_ bytes: Data) -> Data { field(0x02, (bytes.first ?? 0) >= 0x80 ? Data([0]) + bytes : bytes) }
        let attributes = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic] as CFDictionary
        return SecKeyCreateWithData(field(0x30, integer(modulus) + integer(exponent)) as CFData, attributes, nil)
    }

    // MARK: - Requests

    private struct Directory: Decodable { let issuer, jwks_uri, revocation_endpoint: String }

    private func directory() async throws -> Directory {
        let (data, response) = try await session.data(from: URL(string: servers.issuer + "/.well-known/openid-configuration")!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw OpenAIFailure(status: (response as? HTTPURLResponse)?.statusCode) }
        let directory = try JSONDecoder().decode(Directory.self, from: data)
        // It may only point back at OpenAI itself.
        guard directory.issuer == servers.issuer, [directory.jwks_uri, directory.revocation_endpoint].allSatisfy({ $0.hasPrefix(servers.issuer + "/") })
        else { throw ChatGPTProblem.unexpected }
        return directory
    }

    private func tokens(_ fields: [String: String]) async throws -> Tokens {
        try JSONDecoder().decode(Tokens.self, from: await post(servers.issuer + "/api/accounts/oauth/token", fields))
    }

    private func get(_ address: String) async throws -> JSON {
        let (data, response) = try await session.data(from: URL(string: address)!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw OpenAIFailure(status: (response as? HTTPURLResponse)?.statusCode) }
        return try JSONDecoder().decode(JSON.self, from: data)
    }

    private func post(_ address: String, _ fields: [String: String]) async throws -> Data {
        var request = URLRequest(url: URL(string: address)!)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(Self.form(fields).utf8)
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode
        guard status == 200 else {
            let failure = OpenAIFailure(status: status, body: try? JSONDecoder().decode(JSON.self, from: data))
            OpenAIResponses.log.error("sign-in refused status=\(status ?? 0) code=\(failure.code ?? "none", privacy: .public)")
            throw failure
        }
        return data
    }

    private static let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static func form(_ fields: [String: String]) -> String {
        fields.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: plain) ?? "")" }.joined(separator: "&")
    }
}

/// OpenAI's page in the system's own browser sheet, where someone may be signed in already.
@MainActor
final class ChatGPTPage: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var sheet: ASWebAuthenticationSession?

    /// Returns when the page has led back to Mai, and throws `CancellationError` when it was closed.
    func open(_ url: URL, callback: LoopbackCallback) async throws {
        let returning = Task {
            for await _ in NotificationCenter.default.notifications(named: UIApplication.willEnterForegroundNotification).map({ _ in () }) {
                await callback.reopen()
            }
        }
        defer { returning.cancel(); sheet = nil }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            let sheet = ASWebAuthenticationSession(url: url, callback: .customScheme("mai")) { _, error in
                switch error {
                case nil: done.resume()
                case let error as ASWebAuthenticationSessionError where error.code == .canceledLogin: done.resume(throwing: CancellationError())
                case let error?: done.resume(throwing: error)
                }
            }
            sheet.presentationContextProvider = self
            self.sheet = sheet
            sheet.start()
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes[0]
        return scene.keyWindow ?? UIWindow(windowScene: scene)
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    }

    init?(base64URL text: String) {
        let plain = text.replacing("-", with: "+").replacing("_", with: "/")
        self.init(base64Encoded: plain + String(repeating: "=", count: (4 - plain.count % 4) % 4))
    }
}
