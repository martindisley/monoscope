import XCTest
import WebKit
import Network
@testable import Monoscope

@MainActor
final class AuthorizationTests: XCTestCase {
    private var originalSettings: AppSettings!

    override func setUp() {
        super.setUp()
        _ = NSApplication.shared
        originalSettings = SettingsStore.shared.settings
        SettingsStore.shared.settings.enableAdBlocker = false
    }

    override func tearDown() {
        SettingsStore.shared.settings = originalSettings
        super.tearDown()
    }

    func testCallbackMatchingRequiresExactEndpointStateAndCode() {
        let session = AuthorizationSession()
        session.observeAuthorizationURL(authURL(callback: "http://127.0.0.1:19876/callback?client=fixture"))
        XCTAssertTrue(session.isAuthorizing)
        XCTAssertTrue(session.isSuccessfulCallback(URL(string: "http://127.0.0.1:19876/callback?client=fixture&code=fake&state=test-state")!))
        for url in [
            "http://127.0.0.1:19877/callback?client=fixture&code=fake&state=test-state",
            "http://localhost:19876/callback?client=fixture&code=fake&state=test-state",
            "http://127.0.0.1:19876/callback/extra?client=fixture&code=fake&state=test-state",
            "http://127.0.0.1:19876/callback?client=other&code=fake&state=test-state",
            "http://127.0.0.1:19876/callback?client=fixture&code=fake&state=wrong",
            "http://127.0.0.1:19876/callback?client=fixture&code=fake&state=test-state&state=wrong",
            "http://127.0.0.1:19876/callback?client=fixture&code=&state=test-state",
            "http://127.0.0.1:19876/callback?client=fixture&code=fake&state=test-state&error=access_denied",
        ] {
            XCTAssertFalse(session.isSuccessfulCallback(URL(string: url)!), url)
        }
        // An inner provider login must not replace the app's outer callback.
        session.observeAuthorizationURL(authURL(callback: "http://localhost:1234/nested"))
        XCTAssertEqual(session.callbackURL?.port, 19876)
    }

    func testUnsafeAndUncorrelatedFlowsAreNotInferred() {
        for callback in ["https://example.com/callback", "http://localhost.evil.test/callback",
                         "http://192.168.1.2/callback", "file:///callback", "javascript:alert(1)",
                         "mailto:someone@example.com", "http://user@localhost/callback"] {
            let session = AuthorizationSession()
            session.observeAuthorizationURL(authURL(callback: callback))
            XCTAssertFalse(session.isAuthorizing, callback)
        }
        let session = AuthorizationSession()
        session.observeAuthorizationURL(URL(string: "https://example.com/?redirect_uri=http://localhost/callback")!)
        XCTAssertFalse(session.isAuthorizing)
    }

    func testLoopbackHostsAreExactIncludingIPv6() {
        for host in ["localhost", "127.0.0.1", "[::1]"] {
            XCTAssertTrue(AuthorizationSession.isLoopback(URL(string: "http://\(host):1234/callback")!))
        }
        XCTAssertFalse(AuthorizationSession.isLoopback(URL(string: "http://localhost.evil.test")!))
    }

    func testCompletionClosesWindowsBeforeReturningToAppAndRunsOnlyOnce() {
        let session = AuthorizationSession()
        var events: [String] = []
        session.onCompletion { events.append("close") }
        session.returnToRequestingApplication = { events.append("activate") }
        session.complete()
        session.complete()
        XCTAssertEqual(events, ["close", "activate"])
    }

    func testHistoryRejectsOAuthParametersOutsideRecognisedFlows() {
        let history = HistoryStore.shared
        let initialHistory = history.entries().map(\.urlString)
        for suffix in ["?code=fake", "?state=fake", "?access_token=fake", "?id_token=fake",
                       "?refresh_token=fake", "?code_verifier=fake", "#access_token=fake"] {
            history.add(url: URL(string: "http://localhost/callback" + suffix)!, title: "Fake callback")
        }
        XCTAssertEqual(history.entries().map(\.urlString), initialHistory)
    }

    func testHTTPRedirectDeliversCallbackBeforeClosingOnlyAuthWindow() throws {
        let receiver = try LocalOAuthServer()
        let provider = try LocalOAuthServer()
        let callback = receiver.url("/callback")
        provider.handler = { request in
            if request.path == "/approve" {
                return .redirect(callback.absoluteString + "?code=fake-code&state=test-state")
            }
            return .html("<html><body><a id='approve' href='/approve'>Approve fake sign-in</a></body></html>")
        }
        let unrelated = MiniWindowController(url: URL(string: "about:blank")!)
        unrelated.showWindow(nil)
        defer { unrelated.close() }
        let initialHistory = HistoryStore.shared.entries().map(\.urlString)
        let controller = MiniWindowController(url: authURL(callback: callback.absoluteString, base: provider.url("/authorize")))
        defer { controller.close() }
        controller.showWindow(nil)
        let webView = try XCTUnwrap(controller.popupWebView)
        waitUntil { webView.url?.path == "/authorize" && !webView.isLoading }
        webView.evaluateJavaScript("document.getElementById('approve').click()")
        waitUntil { controller.window?.isVisible == false }
        XCTAssertEqual(receiver.requests.count, 1, "The callback must actually reach the requesting app")
        XCTAssertEqual(receiver.requests.first?.query, "code=fake-code&state=test-state")
        XCTAssertEqual(receiver.requests.first?.scheme, "http", "Never upgrade loopback callbacks to HTTPS")
        XCTAssertTrue(unrelated.window?.isVisible == true)
        XCTAssertEqual(HistoryStore.shared.entries().map(\.urlString), initialHistory)
    }

    func testFailedAndRejectedCallbacksLeaveWindowOpen() throws {
        for (query, status) in [
            ("code=fake&state=test-state", 500),
            ("error=access_denied&state=test-state", 200),
            ("code=fake&state=wrong-state", 200),
            ("state=test-state", 200),
        ] {
            let server = try LocalOAuthServer()
            let callback = server.url("/callback")
            server.handler = { request in
                if request.path == "/authorize" {
                    return .redirect(callback.absoluteString + "?" + query)
                }
                return .init(status: status, headers: [:], body: "<html>Callback response</html>")
            }
            let controller = MiniWindowController(url: authURL(callback: server.url("/callback").absoluteString,
                                                                base: server.url("/authorize")))
            controller.showWindow(nil)
            let webView = try XCTUnwrap(controller.popupWebView)
            waitUntil { webView.url?.path == "/callback" && !webView.isLoading }
            XCTAssertTrue(controller.window?.isVisible == true, "query=\(query), status=\(status)")
            controller.close()
            server.stop()
        }
    }

    func testUnreachableCallbackLeavesWindowOpen() throws {
        let server = try LocalOAuthServer()
        let stoppedReceiver = try LocalOAuthServer()
        let callback = stoppedReceiver.url("/callback")
        stoppedReceiver.stop()
        server.handler = { _ in .redirect(callback.absoluteString + "?code=fake&state=test-state") }
        let controller = MiniWindowController(url: authURL(callback: callback.absoluteString, base: server.url("/authorize")))
        defer { controller.close() }
        controller.showWindow(nil)
        let webView = try XCTUnwrap(controller.popupWebView)
        var errorShown = false
        waitUntil {
            webView.evaluateJavaScript("document.body.innerText") { value, _ in
                errorShown = (value as? String)?.contains("could not be delivered") == true
            }
            return errorShown
        }
        XCTAssertTrue(controller.window?.isVisible == true)
    }

    func testAppSchemeHandoffWaitsForConfirmedOpenAndDoesNotLaunchARealApp() throws {
        for success in [false, true] {
            let server = try LocalOAuthServer()
            let callback = "monoscope-test-client://oauth/callback"
            server.handler = { _ in .redirect(callback + "?code=fake&state=test-state") }
            let controller = MiniWindowController(url: authURL(callback: callback, base: server.url("/authorize")))
            let viewController = try XCTUnwrap(controller.window?.contentViewController as? WebViewController)
            var finishOpening: ((Bool) -> Void)?
            viewController.openAppCallback = { url, completion in
                XCTAssertEqual(url.absoluteString, callback + "?code=fake&state=test-state")
                finishOpening = completion
            }
            controller.showWindow(nil)
            waitUntil { finishOpening != nil }
            XCTAssertFalse(server.requests.isEmpty, "The fake provider must be reachable from WebKit")
            XCTAssertTrue(controller.window?.isVisible == true, "Do not close before the OS confirms handoff")
            finishOpening?(success)
            XCTAssertEqual(controller.window?.isVisible, !success)
            controller.close()
        }
    }

    func testMismatchedAppCallbackNeverOpensAnotherApp() throws {
        let server = try LocalOAuthServer()
        let callback = "monoscope-test-client://oauth/callback"
        server.handler = { _ in .redirect(callback + "?code=fake&state=wrong-state") }
        let controller = MiniWindowController(url: authURL(callback: callback, base: server.url("/authorize")))
        defer { controller.close() }
        let viewController = try XCTUnwrap(controller.window?.contentViewController as? WebViewController)
        viewController.openAppCallback = { _, _ in XCTFail("A mismatched callback must never launch an app") }
        controller.showWindow(nil)
        let webView = try XCTUnwrap(controller.popupWebView)
        var errorShown = false
        waitUntil {
            webView.evaluateJavaScript("document.body.innerText") { value, _ in
                errorShown = (value as? String)?.contains("could not be delivered") == true
            }
            return errorShown
        }
        XCTAssertTrue(controller.window?.isVisible == true)
    }

    func testAuthPopupPreservesOpenerAndClosesWithParentAfterCallback() throws {
        let server = try LocalOAuthServer()
        server.handler = { request in
            if request.path == "/popup" {
                return .html("<html><script>window.opener.postMessage('fixture-ready', '*');</script></html>")
            }
            if request.path == "/authorize" {
                return .html("""
                <html><body><button id='signin' onclick="window.open('/popup', 'signin')">Fake sign-in</button>
                <script>window.addEventListener('message', e => {
                  if(e.data === 'fixture-ready') location.href='/callback?code=fake&state=test-state';
                });</script></body></html>
                """)
            }
            return .html("<html>Callback received</html>")
        }
        let controller = MiniWindowController(url: authURL(callback: server.url("/callback").absoluteString,
                                                            base: server.url("/authorize")))
        let viewController = try XCTUnwrap(controller.window?.contentViewController as? WebViewController)
        var child: MiniWindowController?
        viewController.onCreatePopup = { config, session in
            let popup = MiniWindowController(url: nil, configuration: config, authorizationSession: session)
            child = popup
            popup.showWindow(nil)
            return popup.popupWebView
        }
        defer { child?.close(); controller.close() }
        controller.showWindow(nil)
        let webView = try XCTUnwrap(controller.popupWebView)
        waitUntil { webView.url?.path == "/authorize" && !webView.isLoading }
        webView.evaluateJavaScript("document.getElementById('signin').click()")
        waitUntil { child != nil && controller.window?.isVisible == false }
        XCTAssertTrue(child?.window?.isVisible == false)
        XCTAssertTrue(server.requests.contains { $0.path == "/callback" })
    }

    func testIframeCallbackCannotCloseAuthWindow() throws {
        let server = try LocalOAuthServer()
        server.handler = { request in
            if request.path == "/authorize" {
                return .html("<html><iframe src='/callback?code=fake&state=test-state'></iframe></html>")
            }
            return .html("<html>Iframe callback</html>")
        }
        let controller = MiniWindowController(url: authURL(callback: server.url("/callback").absoluteString,
                                                            base: server.url("/authorize")))
        defer { controller.close() }
        controller.showWindow(nil)
        let webView = try XCTUnwrap(controller.popupWebView)
        waitUntil { server.requests.contains { $0.path == "/callback" } && !webView.isLoading }
        XCTAssertTrue(controller.window?.isVisible == true)
    }

    func testOrdinaryLoopbackPageWithCodeAndStateDoesNotAutoClose() throws {
        let server = try LocalOAuthServer()
        let initialHistory = HistoryStore.shared.entries().map(\.urlString)
        let controller = MiniWindowController(url: server.url("/ordinary?code=not-auth&state=not-auth"))
        defer { controller.close() }
        controller.showWindow(nil)
        let webView = try XCTUnwrap(controller.popupWebView)
        waitUntil { webView.url?.path == "/ordinary" && !webView.isLoading }
        XCTAssertTrue(controller.window?.isVisible == true)
        XCTAssertEqual(HistoryStore.shared.entries().map(\.urlString), initialHistory,
                       "Even unrecognised callback-like URLs must not leak codes into history")
    }

    func testJavaScriptAndNewWindowCallbacksReturnToOriginalAuthWindow() throws {
        for script in [
            "location.href='/callback?code=fake&state=test-state'",
            "window.open('/callback?code=fake&state=test-state', '_blank')",
        ] {
            let server = try LocalOAuthServer()
            server.handler = { _ in .html("<html><body><button id='continue' onclick=\"\(script)\">Continue</button></body></html>") }
            let controller = MiniWindowController(url: authURL(callback: server.url("/callback").absoluteString,
                                                                base: server.url("/authorize")))
            controller.showWindow(nil)
            let webView = try XCTUnwrap(controller.popupWebView)
            waitUntil { webView.url?.path == "/authorize" && !webView.isLoading }
            webView.evaluateJavaScript("document.getElementById('continue').click()")
            waitUntil { controller.window?.isVisible == false }
            XCTAssertEqual(server.requests.filter { $0.path == "/callback" }.count, 1)
            controller.close()
        }
    }

    private func authURL(callback: String, base: URL = URL(string: "https://provider.example/authorize")!) -> URL {
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: "fake-client"),
            URLQueryItem(name: "redirect_uri", value: callback),
            URLQueryItem(name: "state", value: "test-state"),
            URLQueryItem(name: "code_challenge", value: "not-a-real-challenge"),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        return components.url!
    }

    private func waitUntil(timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line,
                           _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertTrue(condition(), "Timed out waiting for WebKit", file: file, line: line)
    }
}

/// A real HTTP fixture bound only to loopback, on an ephemeral port. No credentials or network services.
private final class LocalOAuthServer {
    struct Response {
        var status: Int
        var headers: [String: String]
        var body: String

        static func html(_ body: String) -> Response { .init(status: 200, headers: [:], body: body) }
        static func redirect(_ location: String) -> Response {
            .init(status: 302, headers: ["Location": location], body: "")
        }
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "MonoscopeTests.LocalOAuthServer")
    private let lock = NSLock()
    private var recordedRequests: [URL] = []
    private var route: (URL) -> Response = { _ in .html("<html>Authorization received</html>") }
    private var port: UInt16 = 0

    var requests: [URL] {
        lock.lock(); defer { lock.unlock() }
        return recordedRequests
    }

    var handler: (URL) -> Response {
        get { lock.lock(); defer { lock.unlock() }; return route }
        set { lock.lock(); defer { lock.unlock() }; route = newValue }
    }

    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        // Network.framework rejects start() without a connection handler (EINVAL).
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { connection.cancel(); return }
            connection.start(queue: self.queue)
            self.receive(connection, accumulated: Data())
        }
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { state in
            if case .ready = state { ready.signal() }
            if case .failed = state { ready.signal() }
        }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 5) == .success,
              case .ready = listener.state,
              let port = listener.port, port.rawValue != 0 else {
            listener.cancel()
            throw NSError(domain: "LocalOAuthServer", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Loopback listener did not bind a port: \(listener.state)"
            ])
        }
        self.port = port.rawValue
        print("Local OAuth fixture listening on 127.0.0.1:\(self.port)")
    }

    func url(_ path: String) -> URL { URL(string: "http://127.0.0.1:\(port)\(path)")! }
    func stop() { listener.cancel() }
    deinit { stop() }

    private func receive(_ connection: NWConnection, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, error in
            guard let self else { connection.cancel(); return }
            var buffer = accumulated
            buffer.append(data ?? Data())
            guard let text = String(data: buffer, encoding: .utf8), text.contains("\r\n\r\n") else {
                if !done && error == nil { self.receive(connection, accumulated: buffer) }
                else { connection.cancel() }
                return
            }
            guard let target = text.components(separatedBy: "\r\n").first?.split(separator: " ").dropFirst().first,
                  let request = URL(string: "http://127.0.0.1:\(self.port)\(target)") else {
                connection.cancel(); return
            }
            self.lock.lock()
            self.recordedRequests.append(request)
            let route = self.route
            self.lock.unlock()
            let response = route(request)
            let headers = response.headers.map { "\($0.key): \($0.value)\r\n" }.joined()
            let message = "HTTP/1.1 \(response.status) Response\r\n\(headers)Content-Type: text/html; charset=utf-8\r\nContent-Length: \(response.body.utf8.count)\r\nConnection: close\r\n\r\n\(response.body)"
            connection.send(content: Data(message.utf8), completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}
