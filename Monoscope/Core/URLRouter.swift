//
//  URLRouter.swift
//  Monoscope
//
//  Routes external URL opens to new windows
//

import Foundation
import AppKit

class URLRouter {
    
    weak var appDelegate: AppDelegate?
    
    /// Opens a URL in a new mini window
    func openInNewWindow(_ url: URL, httpFallbackURL: URL? = nil,
                         requestingApplication: NSRunningApplication? = nil) {
        debugLog("🌐 Opening URL in new window")
        
        let scheme = url.scheme?.lowercased() ?? ""
        
        // Only open http(s) URLs in Monoscope windows
        guard scheme == "http" || scheme == "https" else {
            debugLog("⚠️ Invalid URL scheme for Monoscope: \(scheme)")
            
            // Forward external schemes (mailto:, tel:, etc.) to system
            if Constants.externalURLSchemes.contains(scheme) {
                debugLog("📤 Forwarding external URL to system")
                NSWorkspace.shared.open(url)
            }
            // Ignore internal schemes like about:, data:, javascript:
            return
        }
        
        recordTestOpenIfNeeded(url)

        // Create new window
        let session = AuthorizationSession()
        session.returnToRequestingApplication = {
            requestingApplication?.activate(options: [])
        }
        let windowController = MiniWindowController(url: url, httpFallbackURL: httpFallbackURL,
                                                    authorizationSession: session)
        
        // Register with app delegate for tracking
        appDelegate?.registerWindow(windowController)
        
        // Show window with optional activation behavior
        windowController.showWindow(nil)
        if SettingsStore.shared.settings.nonActivatingWindows {
            windowController.window?.orderFrontRegardless()
        } else {
            windowController.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        
        // Debug: Print window frame
        if let window = windowController.window {
            debugLog("🪟 Window frame: \(window.frame)")
            debugLog("🪟 Window visible: \(window.isVisible)")
            debugLog("🪟 Window on screen: \(window.isOnActiveSpace)")
        }
    }

    private func recordTestOpenIfNeeded(_ url: URL) {
        guard ProcessInfo.processInfo.arguments.contains(Constants.Testing.uiTestingArgument) else {
            return
        }

        if let suiteName = ProcessInfo.processInfo.environment[Constants.Testing.testSuiteKey],
           let defaults = UserDefaults(suiteName: suiteName) {
            let currentCount = defaults.integer(forKey: Constants.Testing.openedWindowCountKey)
            defaults.set(currentCount + 1, forKey: Constants.Testing.openedWindowCountKey)
            defaults.set(url.absoluteString, forKey: Constants.Testing.lastOpenedURLKey)
            defaults.synchronize()
        }

        let defaults = UserDefaults.standard
        let currentCount = defaults.integer(forKey: Constants.Testing.openedWindowCountKey)
        defaults.set(currentCount + 1, forKey: Constants.Testing.openedWindowCountKey)
        defaults.set(url.absoluteString, forKey: Constants.Testing.lastOpenedURLKey)
        defaults.synchronize()

        if let resultsPath = ProcessInfo.processInfo.environment[Constants.Testing.testResultsPathKey] {
            let resultsURL = URL(fileURLWithPath: resultsPath)
            var count = 0
            if let data = try? Data(contentsOf: resultsURL),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let existingCount = object["count"] as? Int {
                count = existingCount
            }

            let payload: [String: Any] = [
                "count": count + 1,
                "lastURL": url.absoluteString
            ]

            if let data = try? JSONSerialization.data(withJSONObject: payload, options: []) {
                try? data.write(to: resultsURL, options: .atomic)
            }
        }
    }
    
    /// Opens multiple URLs (each in its own window)
    func openURLs(_ urls: [URL], requestingApplication: NSRunningApplication? = nil) {
        for url in urls {
            openInNewWindow(url, requestingApplication: requestingApplication)
        }
    }
}
