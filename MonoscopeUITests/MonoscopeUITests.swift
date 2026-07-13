import XCTest
import Foundation

final class MonoscopeUITests: XCTestCase {
    func testEscapeClosesWindowAfterFocusingWebContent() {
        let app = launchApp()
        let webView = app.webViews.firstMatch
        XCTAssertTrue(webView.waitForExistence(timeout: 5))

        webView.click()
        webView.typeKey(.escape, modifierFlags: [])

        XCTAssertTrue(waitForDisappearance(of: webView))
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 2) || app.state == .runningForeground)
    }

    func testRedCloseButtonClosesWindow() {
        let app = launchApp()
        let webView = app.webViews.firstMatch
        XCTAssertTrue(webView.waitForExistence(timeout: 5))

        let closeButton = app.buttons["monoscope-close-button"]
        XCTAssertTrue(closeButton.waitForExistence(timeout: 5))
        closeButton.click()

        XCTAssertTrue(waitForDisappearance(of: webView))
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 2) || app.state == .runningForeground)
    }

    func testContextMenuOpensNewWindowForLink() {
        let app = XCUIApplication()
        let suiteName = "com.monoscope.Monoscope"
        let resultsURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("monoscope-ui-test-\(UUID().uuidString).json")

        let html = """
        <html>
          <body style=\"margin:0; padding:0;\">
            <a href=\"https://example.com/target\" style=\"display:block; width:100vw; height:100vh; background:#eee; color:#111; font:16px -apple-system, sans-serif; padding:20px; box-sizing:border-box;\">Open Link</a>
          </body>
        </html>
        """
        let encodedHTML = html.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? html
        let dataURL = "data:text/html,\(encodedHTML)"

        let initialPayload: [String: Any] = ["count": 0, "lastURL": ""]
        if let data = try? JSONSerialization.data(withJSONObject: initialPayload, options: []) {
            try? data.write(to: resultsURL, options: .atomic)
        }

        app.launchArguments = ["-ui-testing"]
        app.launchEnvironment["MONO_TEST_URL"] = dataURL
        app.launchEnvironment["MONO_TEST_SUITE"] = suiteName
        app.launchEnvironment["MONO_TEST_RESULTS_PATH"] = resultsURL.path
        app.launch()

        let webView = app.webViews.firstMatch
        XCTAssertTrue(webView.waitForExistence(timeout: 5))

        let clickPoint = webView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        clickPoint.rightClick()

        let menuItem = app.menuItems["Open in new Monoscope window"]
        XCTAssertTrue(menuItem.waitForExistence(timeout: 5))
        menuItem.click()

        func readResults() -> (count: Int, lastURL: String?) {
            guard let data = try? Data(contentsOf: resultsURL),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return (0, nil)
            }
            let count = object["count"] as? Int ?? 0
            let lastURL = object["lastURL"] as? String
            return (count, lastURL)
        }

        let predicate = NSPredicate { _, _ in
            let results = readResults()
            return results.count >= 1 && results.lastURL == "https://example.com/target"
        }
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: nil)
        let result = XCTWaiter().wait(for: [expectation], timeout: 5.0)

        XCTAssertEqual(result, .completed)
    }

    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        let html = "<html><body style='width:100vw;height:100vh'>Monoscope test page</body></html>"
        let encodedHTML = html.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? html
        app.launchArguments = ["-ui-testing"]
        app.launchEnvironment["MONO_TEST_URL"] = "data:text/html,\(encodedHTML)"
        app.launch()
        return app
    }

    private func waitForDisappearance(of element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
