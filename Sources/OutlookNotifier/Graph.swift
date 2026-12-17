import AppKit
import AuthenticationServices
import CryptoKit
import Foundation
import Security

// MARK: - Microsoft Graph (used when Outlook runs in New Outlook mode)
//
// OAuth 2.0 authorization code flow with PKCE (public client, no secret) via ASWebAuthenticationSession.
// The refresh token is kept in the Keychain; access tokens only in memory.
// Entra app registration: see DEVELOPMENT.md → "Microsoft Graph (New Outlook)".

/// Fill in once the Entra app is registered; can be overridden per Mac with
/// `defaults write local.outlook-notifier GraphClientID <id>` (and `GraphTenantID <id>`).
let builtInGraphClientID = ""
let builtInGraphTenantID = "organizations"   // any work/school account; or the bytelife.com tenant ID

let graphRedirectScheme = "outlooknotifier"
let graphRedirectURI = "\(graphRedirectScheme)://auth"
// ReadWrite is needed only to dismiss Outlook's own reminder from the banner's Dismiss button
let graphScopes = "Calendars.ReadWrite offline_access"

var graphClientID: String { UserDefaults.standard.string(forKey: "GraphClientID") ?? builtInGraphClientID }
var graphTenantID: String { UserDefaults.standard.string(forKey: "GraphTenantID") ?? builtInGraphTenantID }

enum GraphError: LocalizedError {
    case notConfigured, signInRequired, failed(String)
    var errorDescription: String? {
        switch self {
        case .notConfigured: return "New Outlook: Microsoft Graph client ID not configured (see DEVELOPMENT.md)"
        case .signInRequired: return "New Outlook: sign in to Microsoft 365 required"
        case .failed(let m): return "Microsoft Graph: \(m)"
        }
    }
}

// MARK: Keychain (refresh token)

enum TokenStore {
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                               kSecAttrService as String: "local.outlook-notifier",
                                               kSecAttrAccount as String: "graph-refresh-token"]
    static func load() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
    static func save(_ token: String) {
        SecItemDelete(query as CFDictionary)
        var q = query
        q[kSecValueData as String] = Data(token.utf8)
        SecItemAdd(q as CFDictionary, nil)
    }
    static func delete() { SecItemDelete(query as CFDictionary) }
}

// MARK: Graph client

actor GraphClient {
    static let shared = GraphClient()
    private var accessToken: String?
    private var accessTokenExpiry = Date.distantPast

    private var tokenURL: URL { URL(string: "https://login.microsoftonline.com/\(graphTenantID)/oauth2/v2.0/token")! }

    var isSignedIn: Bool { TokenStore.load() != nil }

    /// Exchanges the authorization code returned by the browser for tokens.
    func redeem(code: String, verifier: String) async throws {
        try await requestToken(["grant_type": "authorization_code", "code": code,
                                "redirect_uri": graphRedirectURI, "code_verifier": verifier])
    }

    func signOut() {
        TokenStore.delete()
        accessToken = nil
    }

    private func validAccessToken() async throws -> String {
        guard !graphClientID.isEmpty else { throw GraphError.notConfigured }
        if let t = accessToken, accessTokenExpiry > Date() + 60 { return t }
        guard let refresh = TokenStore.load() else { throw GraphError.signInRequired }
        try await requestToken(["grant_type": "refresh_token", "refresh_token": refresh])
        guard let t = accessToken else { throw GraphError.signInRequired }
        return t
    }

    private func requestToken(_ params: [String: String]) async throws {
        guard !graphClientID.isEmpty else { throw GraphError.notConfigured }
        var req = URLRequest(url: tokenURL)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let all = params.merging(["client_id": graphClientID, "scope": graphScopes]) { a, _ in a }
        var form = URLComponents()
        form.queryItems = all.map { URLQueryItem(name: $0.key, value: $0.value) }
        // URLComponents leaves "+" unescaped, which form decoding would read as a space
        req.httpBody = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)

        struct TokenResponse: Decodable {
            let access_token: String?, refresh_token: String?, expires_in: Int?
            let error: String?, error_description: String?
        }
        let (data, _) = try await URLSession.shared.data(for: req)
        let r = try JSONDecoder().decode(TokenResponse.self, from: data)
        guard let access = r.access_token else {
            if r.error == "invalid_grant" && params["grant_type"] == "refresh_token" {  // refresh token expired or revoked
                signOut()
                throw GraphError.signInRequired
            }
            // Keep "AADSTSxxxx: message", drop the trailing trace/correlation IDs
            let message = r.error_description?.components(separatedBy: " Trace ID:").first
            throw GraphError.failed(message ?? r.error ?? "token request failed")
        }
        accessToken = access
        accessTokenExpiry = Date() + TimeInterval(r.expires_in ?? 3600)
        if let refresh = r.refresh_token { TokenStore.save(refresh) }
    }

    /// Meetings of the default calendar starting in [from, to]. calendarView expands recurring series itself.
    func meetings(from: Date, to: Date) async throws -> [Meeting] {
        let token = try await validAccessToken()
        let iso = ISO8601DateFormatter()
        var comps = URLComponents(string: "https://graph.microsoft.com/v1.0/me/calendarView")!
        comps.queryItems = [
            URLQueryItem(name: "startDateTime", value: iso.string(from: from)),
            URLQueryItem(name: "endDateTime", value: iso.string(from: to)),
            URLQueryItem(name: "$select", value: "id,subject,start,isAllDay,isCancelled,isReminderOn,location,onlineMeeting,body,responseStatus"),
            URLQueryItem(name: "$orderby", value: "start/dateTime"),
            URLQueryItem(name: "$top", value: "50"),
        ]

        struct Page: Decodable {
            let value: [Event]
            let nextLink: String?
            enum CodingKeys: String, CodingKey { case value, nextLink = "@odata.nextLink" }
        }
        struct Event: Decodable {
            struct DateTime: Decodable { let dateTime: String }
            struct Location: Decodable { let displayName: String? }
            struct OnlineMeeting: Decodable { let joinUrl: String? }
            struct Body: Decodable { let content: String? }
            struct Response: Decodable { let response: String? }
            let id: String, subject: String?, start: DateTime, isAllDay: Bool, isCancelled: Bool, isReminderOn: Bool?
            let location: Location?, onlineMeeting: OnlineMeeting?, body: Body?, responseStatus: Response?
        }
        // Times come back in UTC because of the Prefer header, e.g. "2026-12-07T10:30:00.0000000"
        let utc = DateFormatter()
        utc.locale = Locale(identifier: "en_US_POSIX")
        utc.timeZone = TimeZone(identifier: "UTC")
        utc.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"

        var result: [Meeting] = []
        var next = comps.url
        while let url = next {
            var req = URLRequest(url: url)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("outlook.timezone=\"UTC\"", forHTTPHeaderField: "Prefer")
            let (data, resp) = try await URLSession.shared.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 { accessToken = nil; throw GraphError.failed("not authorized (HTTP 401)") }
            guard status == 200 else { throw GraphError.failed("HTTP \(status)") }
            let page = try JSONDecoder().decode(Page.self, from: data)
            for e in page.value where !e.isCancelled && e.responseStatus?.response != "declined" {
                // calendarView also returns meetings that started before `from`; keep only those starting in the window
                guard let start = utc.date(from: String(e.start.dateTime.prefix(19))), start >= from else { continue }
                let location = e.location?.displayName ?? ""
                let join = e.onlineMeeting?.joinUrl.flatMap(URL.init(string:))
                    ?? joinLink(in: location + "\n" + (e.body?.content ?? ""))
                result.append(Meeting(key: "graph|\(e.id)", title: (e.subject ?? "").isEmpty ? "(No title)" : e.subject!,
                                      start: start, location: location, joinURL: join, isAllDay: e.isAllDay,
                                      source: e.isReminderOn == true ? .graph(id: e.id) : .none))
            }
            next = page.nextLink.flatMap(URL.init(string:))
        }
        return result
    }

    /// Dismisses Outlook's reminder for one event (or occurrence) in every Outlook client.
    func dismissReminder(eventID: String) async throws {
        let token = try await validAccessToken()
        let id = eventID.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_.=~"))) ?? eventID
        var req = URLRequest(url: URL(string: "https://graph.microsoft.com/v1.0/me/events/\(id)/dismissReminder")!)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (_, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { accessToken = nil }
        guard (200...299).contains(status) else { throw GraphError.failed("dismissing reminder failed (HTTP \(status))") }
    }
}

// MARK: Interactive sign-in

@MainActor
final class GraphSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = GraphSignIn()
    private var window: NSWindow?

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            // Menu-bar apps have no window; give the session an invisible one to anchor to.
            if window == nil { window = NSWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: true) }
            return window!
        }
    }

    /// Opens the Microsoft sign-in page in the browser and stores the resulting tokens.
    func signIn() async throws {
        guard !graphClientID.isEmpty else { throw GraphError.notConfigured }
        // PKCE: random verifier, SHA-256 challenge, both base64url without padding
        func base64url(_ d: Data) -> String {
            d.base64EncodedString().replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let verifier = base64url(Data(bytes))
        let challenge = base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = UUID().uuidString

        var comps = URLComponents(string: "https://login.microsoftonline.com/\(graphTenantID)/oauth2/v2.0/authorize")!
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: graphClientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: graphRedirectURI),
            URLQueryItem(name: "scope", value: graphScopes),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
        ]

        let callback: URL = try await withCheckedThrowingContinuation { cont in
            let session = ASWebAuthenticationSession(url: comps.url!, callbackURLScheme: graphRedirectScheme) { url, error in
                if let url { cont.resume(returning: url) } else { cont.resume(throwing: error ?? GraphError.failed("sign-in cancelled")) }
            }
            session.presentationContextProvider = self
            NSApp.activate(ignoringOtherApps: true)
            if !session.start() { cont.resume(throwing: GraphError.failed("could not start sign-in")) }
        }

        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if let err = value("error") { throw GraphError.failed(value("error_description") ?? err) }
        guard value("state") == state, let code = value("code") else { throw GraphError.failed("invalid sign-in response") }
        try await GraphClient.shared.redeem(code: code, verifier: verifier)
    }
}
