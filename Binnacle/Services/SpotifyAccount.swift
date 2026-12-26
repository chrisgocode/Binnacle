import AuthenticationServices
import CryptoKit
import SwiftUI

/// Signs in to Spotify with PKCE, so there's no client secret, and keeps the access token fresh.
@MainActor final class SpotifyAccount: NSObject {
    static let redirect = "binnacle-spotify://callback"
    private static let scopes = [
        "user-read-playback-state", "user-modify-playback-state", "user-read-currently-playing",
        "playlist-read-private", "playlist-read-collaborative", "user-library-read", "user-library-modify",
    ]

    enum Problem: Error {
        case badClientID
        case cancelled
        /// Spotify no longer accepts the saved sign-in.
        case expired
        case unavailable
    }

    private struct Tokens: Codable {
        var access: String
        var refresh: String
        var expires: Date
    }

    private let clientID: () -> String
    private var tokens: Tokens?
    private var browser: ASWebAuthenticationSession?
    /// Shared by every request that finds the token expired, so it's refreshed once.
    private var refreshing: Task<String, Error>?

    init(clientID: @escaping () -> String) {
        self.clientID = clientID
        if let saved = Keychain.get("spotify") {
            tokens = try? JSONDecoder().decode(Tokens.self, from: saved)
        }
        super.init()
    }

    var signedIn: Bool { tokens != nil }

    func signOut() {
        tokens = nil
        Keychain.set(nil, "spotify")
    }

    /// Makes the next request fetch a new access token.
    func expireToken() { tokens?.expires = .distantPast }

    // MARK: Sign in

    /// Returns false if the user closed the page.
    func signIn() async throws -> Bool {
        let id = clientID()
        guard id.count == 32, id.allSatisfy(\.isHexDigit) else { throw Problem.badClientID }
        let verifier = Self.randomText()
        let state = Self.randomText()
        var page = URLComponents(string: "https://accounts.spotify.com/authorize")!
        page.queryItems = [
            .init(name: "client_id", value: id),
            .init(name: "response_type", value: "code"),
            .init(name: "redirect_uri", value: Self.redirect),
            .init(name: "state", value: state),
            .init(name: "scope", value: Self.scopes.joined(separator: " ")),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "code_challenge", value: Self.challenge(verifier)),
        ]

        guard let callback = await openBrowser(page.url!) else { return false }
        let reply = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard reply.first(where: { $0.name == "state" })?.value == state,
            let code = reply.first(where: { $0.name == "code" })?.value
        else { throw Problem.cancelled }

        try await requestTokens([
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Self.redirect,
            "client_id": id,
            "code_verifier": verifier,
        ])
        return true
    }

    private func openBrowser(_ page: URL) async -> URL? {
        await withCheckedContinuation { continuation in
            let session = ASWebAuthenticationSession(url: page, callbackURLScheme: "binnacle-spotify") { url, _ in
                continuation.resume(returning: url)
            }
            session.presentationContextProvider = self
            browser = session
            session.start()
        }
    }

    nonisolated static func challenge(_ verifier: String) -> String {
        base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    private nonisolated static func base64url(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func randomText() -> String {
        base64url(SymmetricKey(size: .init(bitCount: 512)).withUnsafeBytes { Data($0) })
    }

    // MARK: Tokens

    func accessToken() async throws -> String {
        guard let tokens else { throw Problem.expired }
        if tokens.expires > .now { return tokens.access }
        if let refreshing { return try await refreshing.value }

        let task = Task { () throws -> String in
            try await requestTokens([
                "grant_type": "refresh_token",
                "refresh_token": tokens.refresh,
                "client_id": clientID(),
            ])
            return self.tokens?.access ?? ""
        }
        refreshing = task
        defer { refreshing = nil }
        return try await task.value
    }

    private struct TokenReply: Decodable {
        let accessToken: String
        let expiresIn: Double
        let refreshToken: String?
    }

    private func requestTokens(_ form: [String: String]) async throws {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let unreserved = CharacterSet.alphanumerics.union(.init(charactersIn: "-._~"))
        let fields = form.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: unreserved)!)" }
        request.httpBody = Data(fields.joined(separator: "&").utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            let refused = String(decoding: data, as: UTF8.self).contains("invalid_grant")
            if refused { signOut() }
            throw refused ? Problem.expired : Problem.unavailable
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let reply = try decoder.decode(TokenReply.self, from: data)
        let fresh = Tokens(
            access: reply.accessToken,
            // Spotify sometimes rotates the refresh token; when it doesn't, the old one stays valid.
            refresh: reply.refreshToken ?? tokens?.refresh ?? "",
            expires: .now.addingTimeInterval(reply.expiresIn - 60)
        )
        tokens = fresh
        Keychain.set(try? JSONEncoder().encode(fresh), "spotify")
    }
}

extension SpotifyAccount: ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            return scenes.compactMap(\.keyWindow).first ?? ASPresentationAnchor()
        }
    }
}
