import Cocoa
import XCTest

/// A normal app host gives WKWebView a GUI run loop and the same local-network ATS
/// policy as Monoscope, without depending on Xcode's IDE plugin loader.
@main
@MainActor
struct LocalTestRunner {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let reporter = TestReporter.shared
        XCTestObservationCenter.shared.addTestObserver(reporter)

        // Do not run XCTest inside a main-dispatch-queue block: synchronous tests pump
        // nested run loops, which cannot re-enter that queue to deliver WebKit delegates.
        Timer.scheduledTimer(withTimeInterval: 0.01, repeats: false) { _ in
            guard CommandLine.arguments.count >= 2,
                  let bundle = Bundle(path: CommandLine.arguments[1]), bundle.load() else {
                fputs("Could not load test bundle\n", stderr)
                exit(1)
            }
            let filter = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : ""
            let suite = XCTestSuite(name: "Monoscope local tests")
            for name in ["MonoscopeTests.AuthorizationTests", "MonoscopeTests.MonoscopeTests"] {
                guard let testClass = NSClassFromString(name) as? XCTestCase.Type else {
                    fputs("Missing test class: \(name)\n", stderr)
                    exit(1)
                }
                let classSuite = XCTestSuite(forTestCaseClass: testClass)
                if filter.isEmpty {
                    suite.addTest(classSuite)
                } else {
                    for test in classSuite.tests where test.name.contains(filter) {
                        suite.addTest(test)
                    }
                }
            }
            guard suite.testCaseCount > 0 else { fputs("No tests matched\n", stderr); exit(1) }
            suite.run()
            exit(suite.testRun?.hasSucceeded == true ? 0 : 1)
        }
        app.run()
    }
}

private final class TestReporter: NSObject, XCTestObservation {
    static let shared = TestReporter()
    func testCaseWillStart(_ testCase: XCTestCase) {
        print("START \(testCase.name)")
    }

    func testCaseDidFinish(_ testCase: XCTestCase) {
        print("\(testCase.testRun?.hasSucceeded == true ? "PASS" : "FAIL") \(testCase.name)")
    }

    func testCase(_ testCase: XCTestCase, didFailWithDescription description: String,
                  inFile filePath: String?, atLine lineNumber: Int) {
        print("FAIL \(filePath ?? "unknown"):\(lineNumber): \(description)")
    }

    func testSuiteDidFinish(_ testSuite: XCTestSuite) {
        guard let run = testSuite.testRun else { return }
        print("\(testSuite.name): Executed \(run.executionCount) tests, \(run.totalFailureCount) failures")
    }
}
