import XCTest
import WebKit
@testable import Monoscope

@MainActor
final class MonoscopeTests: XCTestCase {
    private var originalSettings: AppSettings!

    override func setUp() {
        super.setUp()
        originalSettings = SettingsStore.shared.settings
        SettingsStore.shared.settings.enableAdBlocker = false
        SettingsStore.shared.settings.escClosesWindow = true
    }

    override func tearDown() {
        SettingsStore.shared.settings = originalSettings
        originalSettings = nil
        super.tearDown()
    }

    func testClosingWindowReleasesWebKitObjects() {
        weak var weakWindowController: MiniWindowController?
        weak var weakWebViewController: WebViewController?
        weak var weakWebView: WKWebView?

        autoreleasepool {
            var windowController: MiniWindowController? = MiniWindowController(
                url: URL(string: "data:text/html,<html><body>Lifecycle</body></html>")!
            )
            let webViewController = windowController?.window?.contentViewController as? WebViewController
            _ = webViewController?.view

            weakWindowController = windowController
            weakWebViewController = webViewController
            weakWebView = webViewController?.view.firstDescendant(ofType: WKWebView.self)

            XCTAssertNotNil(weakWebView)
            windowController?.close()
            windowController = nil
        }

        waitForDeallocation(
            [
                { weakWindowController },
                { weakWebViewController },
                { weakWebView },
            ]
        )

        XCTAssertNil(weakWindowController)
        XCTAssertNil(weakWebViewController)
        XCTAssertNil(weakWebView)
    }

    func testPanelInterceptsEscapeWhenWebViewHasFocus() throws {
        let windowController = MiniWindowController(
            url: URL(string: "data:text/html,<html><body>Escape</body></html>")!
        )
        let panel = try XCTUnwrap(windowController.window as? NonActivatingPanel)
        let webViewController = try XCTUnwrap(panel.contentViewController as? WebViewController)
        _ = webViewController.view
        let webView = try XCTUnwrap(webViewController.view.firstDescendant(ofType: WKWebView.self))

        windowController.showWindow(nil)
        panel.makeFirstResponder(webView)

        let event = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: panel.windowNumber,
                context: nil,
                characters: "\u{1b}",
                charactersIgnoringModifiers: "\u{1b}",
                isARepeat: false,
                keyCode: 53
            )
        )
        panel.sendEvent(event)

        XCTAssertFalse(panel.isVisible)
    }

    private func waitForDeallocation(
        _ references: [() -> AnyObject?],
        timeout: TimeInterval = 3
    ) {
        let deadline = Date().addingTimeInterval(timeout)
        while references.contains(where: { $0() != nil }), Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
    }
}

private extension NSView {
    func firstDescendant<T: NSView>(ofType type: T.Type) -> T? {
        if let match = self as? T {
            return match
        }

        for subview in subviews {
            if let match = subview.firstDescendant(ofType: type) {
                return match
            }
        }

        return nil
    }
}
