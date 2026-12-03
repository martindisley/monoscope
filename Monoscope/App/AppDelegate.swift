//
//  AppDelegate.swift
//  Monoscope
//
//  Main application delegate
//

import Cocoa
import SwiftUI
import WebKit
import Carbon

class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    
    private var openWindows: [MiniWindowController] = []
    private var urlRouter: URLRouter!
    private var menuBarManager: MenuBarManager!
    private var pendingURLs: [(url: URL, requestingApplication: NSRunningApplication?)] = []
    private var isReady = false
    private var welcomeWindow: NSWindow?

    private var isUITesting: Bool {
        ProcessInfo.processInfo.arguments.contains(Constants.Testing.uiTestingArgument)
    }
    
    func applicationDidFinishLaunching(_ aNotification: Notification) {
        debugLog("🚀 Monoscope launching...")

        // Keep Monoscope out of the Dock and avoid app activation
        NSApp.setActivationPolicy(.accessory)
        
        // Initialize URL router
        urlRouter = URLRouter()
        urlRouter.appDelegate = self
        
        // Setup menu bar
        menuBarManager = MenuBarManager()
        menuBarManager.appDelegate = self
        menuBarManager.setupMenuBar()
        
        // Setup notification observers
        setupNotificationObservers()

        if isUITesting {
            SettingsStore.shared.markWelcomeSeen()
        }
        
        // Check if first launch
        if !isUITesting && !SettingsStore.shared.hasSeenWelcome() {
            showWelcomeScreen()
        }
        
        // Mark as ready
        isReady = true
        
        // Process any pending URLs that arrived during launch
        if !pendingURLs.isEmpty {
            debugLog("📦 Processing \(pendingURLs.count) pending URLs")
            for pending in pendingURLs {
                urlRouter.openInNewWindow(pending.url, requestingApplication: pending.requestingApplication)
            }
            pendingURLs.removeAll()
        }

        if isUITesting, let testURL = testingURLFromEnvironment() {
            openWindowForTesting(url: testURL)
        }
        
        debugLog("✅ Monoscope ready")
    }
    
    func applicationWillTerminate(_ aNotification: Notification) {
        debugLog("👋 Monoscope terminating")
    }
    
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Don't quit when all windows are closed - stay running in menu bar
        return false
    }
    
    // MARK: - URL Handling
    
    func application(_ application: NSApplication, open urls: [URL]) {
        debugLog("📬 Received \(urls.count) URL(s) to open")
        // Use the Apple event's sender, not whichever unrelated app happens to be frontmost.
        let senderPID = NSAppleEventManager.shared().currentAppleEvent?
            .attributeDescriptor(forKeyword: keySenderPIDAttr)?.int32Value
        let sender = senderPID.flatMap { NSRunningApplication(processIdentifier: $0) }
        let requestingApplication = sender?.bundleIdentifier == Bundle.main.bundleIdentifier ? nil : sender
        
        if isReady {
            urlRouter.openURLs(urls, requestingApplication: requestingApplication)
        } else {
            // Queue URLs if app not yet ready
            debugLog("⏳ App not ready, queuing URLs")
            pendingURLs.append(contentsOf: urls.map { ($0, requestingApplication) })
        }
    }

    func openURLInMonoscope(_ url: URL, httpFallbackURL: URL? = nil) {
        urlRouter.openInNewWindow(url, httpFallbackURL: httpFallbackURL)
    }

    func openAuthorizationPopup(configuration: WKWebViewConfiguration, session: AuthorizationSession) -> WKWebView? {
        let controller = MiniWindowController(url: nil, configuration: configuration, authorizationSession: session)
        registerWindow(controller)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        return controller.popupWebView
    }
    
    // MARK: - Window Management
    
    func registerWindow(_ windowController: MiniWindowController) {
        windowController.onClose = { [weak self] closedController in
            self?.unregisterWindow(closedController)
        }
        openWindows.append(windowController)
        debugLog("📝 Registered window (total: \(openWindows.count))")
    }
    
    private func unregisterWindow(_ windowController: MiniWindowController) {
        openWindows.removeAll { $0 === windowController }
        debugLog("🗑 Unregistered window (remaining: \(openWindows.count))")
    }
    
    // MARK: - Welcome Screen
    
    private func showWelcomeScreen() {
        let welcomeView = WelcomeView()
        let hostingController = NSHostingController(rootView: welcomeView)
        
        let window = NSWindow(contentViewController: hostingController)
        window.title = "Welcome to Monoscope"
        window.styleMask = [.titled, .closable]
        window.center()
        window.isReleasedWhenClosed = true
        window.delegate = self
        window.makeKeyAndOrderFront(nil)
        
        welcomeWindow = window
    }

    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === welcomeWindow else { return }
        welcomeWindow = nil
    }
    
    // MARK: - Notification Observers
    
    private func setupNotificationObservers() {
        // Listen for settings changes to update open windows
        NotificationCenter.default.addObserver(
            forName: .settingsDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateAllWindowsUI()
        }
        
        NotificationCenter.default.addObserver(
            forName: .windowLevelDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateAllWindowLevels()
        }

        NotificationCenter.default.addObserver(
            forName: .windowActivationDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateAllWindowActivationBehavior()
        }
    }
    
    private func updateAllWindowsUI() {
        for windowController in openWindows {
            windowController.updateFloatingButtonVisibility()
        }
    }
    
    private func updateAllWindowLevels() {
        for windowController in openWindows {
            windowController.updateWindowLevel()
        }
    }

    private func updateAllWindowActivationBehavior() {
        for windowController in openWindows {
            windowController.updateActivationBehavior()
        }
    }

    private func testingURLFromEnvironment() -> URL? {
        guard let urlString = ProcessInfo.processInfo.environment[Constants.Testing.testURLKey],
              let url = URL(string: urlString) else {
            return nil
        }
        return url
    }

    private func openWindowForTesting(url: URL) {
        let windowController = MiniWindowController(url: url)
        registerWindow(windowController)
        windowController.showWindow(nil)
        windowController.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
