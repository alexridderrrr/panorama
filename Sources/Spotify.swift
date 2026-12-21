import AppKit
import AuthenticationServices
import CryptoKit
import Security
import SwiftUI

/// Un titre à venir, ou trouvé par la recherche.
struct Song: Identifiable, Equatable {
    var id: String          // adresse Spotify, ou identifiant dans Musique
    var title: String, artist: String
    var cover: URL?
}

/// Compte Spotify de l'utilisateur, relié avec son propre identifiant d'app (Client ID).
/// Spotify ne donne la file d'attente que par son API web : AppleScript ne la connaît pas.
@MainActor
final class SpotifyAccount: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    static let scheme = "panorama", redirect = "panorama://spotify"
    static let scopes = "user-read-playback-state"

    @Published private(set) var isConnected: Bool
    @Published private(set) var problem: String?
    private var token = "", expires = Date.distantPast
    private var session: ASWebAuthenticationSession?

    override init() {
        isConnected = UserDefaults.standard.string(forKey: "spotifyClient") != nil && UserDefaults.standard.bool(forKey: "spotifyConnected")
        super.init()
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { NSApp.keyWindow ?? NSWindow() }

    /// Ouvre la page de Spotify. Le mot de passe reste chez Spotify, Panorama ne reçoit qu'un jeton de lecture.
    func connect(client: String) {
        let client = client.trimmingCharacters(in: .whitespacesAndNewlines)
        problem = nil
        let verifier = Self.random(), state = Self.random()
        var parts = URLComponents(string: "https://accounts.spotify.com/authorize")!
        parts.queryItems = [
            .init(name: "client_id", value: client), .init(name: "response_type", value: "code"),
            .init(name: "redirect_uri", value: Self.redirect), .init(name: "scope", value: Self.scopes),
            .init(name: "state", value: state), .init(name: "code_challenge_method", value: "S256"),
            .init(name: "code_challenge", value: Self.encode(Data(SHA256.hash(data: Data(verifier.utf8))))),
        ]
        guard let url = parts.url else { return }
        let session = ASWebAuthenticationSession(url: url, callback: .customScheme(Self.scheme)) { [weak self] answer, _ in
            let items = answer.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
            let code = items.first { $0.name == "code" }?.value, returned = items.first { $0.name == "state" }?.value
            Task { @MainActor in
                guard let self else { return }
                guard let code, returned == state else {
                    self.problem = L("La connexion n’a pas abouti.")
                    return
                }
                let done = await self.exchange(["grant_type": "authorization_code", "code": code, "redirect_uri": Self.redirect,
                                                "client_id": client, "code_verifier": verifier])
                if done {
                    UserDefaults.standard.set(client, forKey: "spotifyClient")
                    UserDefaults.standard.set(true, forKey: "spotifyConnected")
                    self.isConnected = true
                } else { self.problem = L("Spotify a refusé la connexion. Vérifiez le Client ID.") }
            }
        }
        session.presentationContextProvider = self
        self.session = session
        session.start()
    }

    func disconnect() {
        Secret.save(nil)
        UserDefaults.standard.set(false, forKey: "spotifyConnected")
        (token, expires, isConnected) = ("", .distantPast, false)
    }

    /// Les titres qui suivent, dans l'ordre réel de Spotify, lecture aléatoire comprise.
    func upcoming() async -> [Song]? {
        struct Answer: Decodable { var queue: [Item] }
        guard let data = await get("me/player/queue", [:]) else { return nil }
        return (try? JSONDecoder().decode(Answer.self, from: data))?.queue.prefix(5).map(\.song)
    }

    func search(_ text: String) async -> [Song] {
        struct Answer: Decodable { struct Page: Decodable { var items: [Item] }; var tracks: Page }
        guard let data = await get("search", ["q": text, "type": "track", "limit": "6"]) else { return [] }
        return (try? JSONDecoder().decode(Answer.self, from: data))?.tracks.items.map(\.song) ?? []
    }

    /// Un titre, ou un épisode de podcast.
    private struct Item: Decodable {
        struct Named: Decodable { var name: String }
        struct Cover: Decodable { var url: String }
        struct Album: Decodable { var images: [Cover]? }
        var uri: String, name: String
        var artists: [Named]?, album: Album?, show: Named?, images: [Cover]?
        var song: Song {
            Song(id: uri, title: name, artist: artists?.map(\.name).joined(separator: ", ") ?? show?.name ?? "",
                 cover: (album?.images ?? images)?.last.flatMap { URL(string: $0.url) })
        }
    }

    private func get(_ path: String, _ query: [String: String]) async -> Data? {
        guard isConnected, await refreshIfNeeded() else { return nil }
        var parts = URLComponents(string: "https://api.spotify.com/v1/\(path)")!
        if !query.isEmpty { parts.queryItems = query.map { .init(name: $0.key, value: $0.value) } }
        var request = URLRequest(url: parts.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (data, answer) = try? await URLSession.shared.data(for: request) else { return nil }
        let status = (answer as? HTTPURLResponse)?.statusCode ?? 0
        problem = switch status {
        case 403: L("Spotify refuse l’accès : le propriétaire de l’app doit avoir Premium.")
        case 429: L("Trop de demandes à Spotify. La suite s’affichera au prochain titre.")
        default: nil
        }
        return status == 200 ? data : nil
    }

    private func refreshIfNeeded() async -> Bool {
        if Date() < expires { return true }
        guard let client = UserDefaults.standard.string(forKey: "spotifyClient"), let refresh = Secret.load() else {
            disconnect()
            return false
        }
        return await exchange(["grant_type": "refresh_token", "refresh_token": refresh, "client_id": client])
    }

    private func exchange(_ fields: [String: String]) async -> Bool {
        struct Answer: Decodable { var access_token: String, expires_in: Double, refresh_token: String? }
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        request.httpBody = Data(fields.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: safe) ?? "")" }
            .joined(separator: "&").utf8)
        guard let (data, answer) = try? await URLSession.shared.data(for: request) else { return false }
        guard let result = try? JSONDecoder().decode(Answer.self, from: data) else {
            // Jeton refusé (accès retiré dans Spotify) : il faut se reconnecter.
            if (answer as? HTTPURLResponse)?.statusCode == 400, fields["grant_type"] == "refresh_token" { disconnect() }
            return false
        }
        token = result.access_token
        expires = Date().addingTimeInterval(result.expires_in - 60)
        if let refresh = result.refresh_token { Secret.save(refresh) }
        return true
    }

    private static func random() -> String { encode(Data((0..<48).map { _ in UInt8.random(in: 0...255) })) }
    private static func encode(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

/// Le jeton de Spotify, gardé dans le trousseau de macOS.
private enum Secret {
    private static var base: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: Bundle.main.bundleIdentifier ?? "Panorama", kSecAttrAccount: "spotify"]
    }
    static func save(_ value: String?) {
        SecItemDelete(base as CFDictionary)
        guard let value else { return }
        SecItemAdd(base.merging([kSecValueData: Data(value.utf8)]) { $1 } as CFDictionary, nil)
    }
    static func load() -> String? {
        var result: CFTypeRef?
        guard SecItemCopyMatching(base.merging([kSecReturnData: true]) { $1 } as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
