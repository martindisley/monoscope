import Foundation

/// Browser-side bookkeeping only. The requesting app still validates OAuth and exchanges tokens.
final class AuthorizationSession {
    private(set) var callbackURL: URL?
    private var state: String?
    private var completionHandlers: [UUID: () -> Void] = [:]
    private var isComplete = false
    var returnToRequestingApplication: (() -> Void)?

    var isAuthorizing: Bool { callbackURL != nil }

    func observeAuthorizationURL(_ url: URL) {
        // Keep the outer flow when a provider starts a nested SSO authorization.
        guard callbackURL == nil,
              ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              Self.singleValue("response_type", in: items) == "code",
              let redirect = Self.singleValue("redirect_uri", in: items),
              let callback = URL(string: redirect),
              let scheme = callback.scheme?.lowercased(),
              let state = Self.singleValue("state", in: items), !state.isEmpty,
              callback.user == nil, callback.password == nil, callback.fragment == nil else { return }

        // Do not infer completion for arbitrary websites or executable/internal schemes.
        let isLoopback = scheme == "http" && Self.isLoopback(callback)
        let isAppCallback = !Self.blockedCallbackSchemes.contains(scheme)
        guard isLoopback || isAppCallback else { return }
        callbackURL = callback
        self.state = state
    }

    func isCallbackEndpoint(_ url: URL) -> Bool {
        guard let callbackURL,
              let expected = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
              let actual = URLComponents(url: url, resolvingAgainstBaseURL: false),
              actual.scheme?.lowercased() == expected.scheme?.lowercased(),
              actual.host?.lowercased() == expected.host?.lowercased(),
              actual.port == expected.port,
              actual.percentEncodedPath == expected.percentEncodedPath,
              actual.user == nil, actual.password == nil else { return false }
        // Registered redirect URIs may already contain query parameters. Preserve them exactly.
        let actualItems = actual.queryItems ?? []
        return (expected.queryItems ?? []).allSatisfy { item in
            actualItems.filter { $0.name == item.name } == [item]
        }
    }

    func isSuccessfulCallback(_ url: URL) -> Bool {
        guard !isComplete, isCallbackEndpoint(url),
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              Self.singleValue("state", in: items) == state,
              let code = Self.singleValue("code", in: items), !code.isEmpty,
              !items.contains(where: { $0.name == "error" }) else { return false }
        return true
    }

    @discardableResult
    func onCompletion(_ handler: @escaping () -> Void) -> UUID {
        let id = UUID()
        completionHandlers[id] = handler
        return id
    }

    func removeCompletionHandler(_ id: UUID) {
        completionHandlers.removeValue(forKey: id)
    }

    func complete() {
        guard !isComplete else { return }
        isComplete = true
        let handlers = Array(completionHandlers.values)
        completionHandlers.removeAll()
        let returnToApp = returnToRequestingApplication
        returnToRequestingApplication = nil
        handlers.forEach { $0() }
        returnToApp?()
    }

    static func isLoopback(_ url: URL) -> Bool {
        // Exact hosts only: never localhost.example.com, userinfo, or arbitrary private networks.
        ["localhost", "127.0.0.1", "[::1]", "::1"].contains(url.host?.lowercased() ?? "")
    }

    private static func singleValue(_ name: String, in items: [URLQueryItem]) -> String? {
        let matches = items.filter { $0.name == name }
        return matches.count == 1 ? matches.first?.value : nil
    }

    private static let blockedCallbackSchemes: Set<String> = [
        "http", "https", "file", "about", "data", "blob", "javascript", "ftp",
        "mailto", "tel", "sms", "facetime", "maps"
    ]
}
