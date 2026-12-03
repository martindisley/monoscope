//
//  MiniWindowController.swift
//  Monoscope
//
//  Manages the frameless floating window containing a WebView
//

import Cocoa
import WebKit

final class NonActivatingPanel: NSPanel {
    var onEscapeKey: (() -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53, onEscapeKey?() == true {
            return
        }
        super.sendEvent(event)
    }
}

class MiniWindowController: NSWindowController, NSWindowDelegate {

    private static var cascadeCountsByScreen: [NSNumber: Int] = [:]
    
    private var webViewController: WebViewController!
    var onClose: ((MiniWindowController) -> Void)?
    private var cascadeScreenID: NSNumber?
    
    convenience init(url: URL?, httpFallbackURL: URL? = nil,
                     configuration: WKWebViewConfiguration? = nil,
                     authorizationSession: AuthorizationSession = AuthorizationSession()) {
        // Create the frameless panel with default size
        let usesNonActivatingWindows = SettingsStore.shared.settings.nonActivatingWindows
        var styleMask: NSWindow.StyleMask = [.titled, .closable, .resizable, .fullSizeContentView]
        if usesNonActivatingWindows {
            styleMask.insert(.nonactivatingPanel)
        }
        let panel = NonActivatingPanel(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: Constants.defaultWindowWidth,
                height: Constants.defaultWindowHeight
            ),
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        
        debugLog("🏗 Created panel with frame: \(panel.frame)")
        
        self.init(window: panel)
        
        debugLog("🏗 After init, frame: \(panel.frame)")
        
        // Configure window appearance
        setupWindowAppearance(panel)
        
        debugLog("🏗 After appearance setup, frame: \(panel.frame)")
        
        // Create and set up web view controller
        webViewController = WebViewController(url: url, httpFallbackURL: httpFallbackURL,
                                              configuration: configuration,
                                              authorizationSession: authorizationSession)
        webViewController.onRequestClose = { [weak self] in
            self?.close()
        }
        webViewController.onCreatePopup = { configuration, session in
            (NSApp.delegate as? AppDelegate)?.openAuthorizationPopup(configuration: configuration, session: session)
        }
        panel.onEscapeKey = { [weak webViewController] in
            webViewController?.handleEscapeKey() ?? false
        }
        
        panel.contentViewController = webViewController
        
        debugLog("🏗 After setting content view, frame: \(panel.frame)")
        
        // Restore saved window size if available
        restoreWindowFrame(panel)
        
        debugLog("🏗 After restore, frame: \(panel.frame)")
        
        // Center on screen with mouse pointer
        centerWindowOnActiveScreen(panel)
        
        debugLog("🏗 After centering, frame: \(panel.frame)")
        
        // Set delegate
        panel.delegate = self
    }
    
    private func setupWindowAppearance(_ panel: NSPanel) {
        // Frameless appearance
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.isMovableByWindowBackground = true
        
        // Styling
        panel.backgroundColor = .black
        panel.hasShadow = true
        panel.isOpaque = false
        
        // Hide minimize and maximize buttons (keep only close button)
        panel.standardWindowButton(.closeButton)?.setAccessibilityIdentifier("monoscope-close-button")
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        
        // Window level and space behavior
        updateWindowLevel()

        // Activation behavior
        updateActivationBehavior()
        
        // Make sure window accepts key events
        panel.isFloatingPanel = false
        panel.hidesOnDeactivate = false
        
        // Standard window behavior (specifics set in updateWindowLevel)
    }
    
    private func centerWindowOnActiveScreen(_ window: NSWindow) {
        // Get screen containing mouse pointer
        let mouseLocation = NSEvent.mouseLocation
        var targetScreen = NSScreen.main
        
        for screen in NSScreen.screens {
            if NSPointInRect(mouseLocation, screen.frame) {
                targetScreen = screen
                break
            }
        }
        
        // Center on that screen
        if let screen = targetScreen {
            let screenFrame = screen.visibleFrame
            let windowFrame = window.frame

            let screenID = screenIdentifier(for: screen)
            let offsetStep = screenID.flatMap { Self.cascadeCountsByScreen[$0] } ?? 0
            let offset = CGFloat(offsetStep) * Constants.windowOffsetStep
             
            var x = screenFrame.midX - windowFrame.width / 2 + offset
            var y = screenFrame.midY - windowFrame.height / 2 - offset

            let minX = screenFrame.minX
            let maxX = screenFrame.maxX - windowFrame.width
            let minY = screenFrame.minY
            let maxY = screenFrame.maxY - windowFrame.height

            x = min(max(x, minX), maxX)
            y = min(max(y, minY), maxY)
             
            window.setFrameOrigin(NSPoint(x: x, y: y))

            if let screenID {
                cascadeScreenID = screenID
                Self.cascadeCountsByScreen[screenID] = offsetStep + 1
            }
        }
    }

    private func screenIdentifier(for screen: NSScreen) -> NSNumber? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return screen.deviceDescription[key] as? NSNumber
    }

    private func updateCascadeCountOnClose() {
        guard let screenID = cascadeScreenID else { return }
        let currentCount = Self.cascadeCountsByScreen[screenID] ?? 0
        let updatedCount = max(0, currentCount - 1)

        if updatedCount == 0 {
            Self.cascadeCountsByScreen.removeValue(forKey: screenID)
        } else {
            Self.cascadeCountsByScreen[screenID] = updatedCount
        }
    }
    
    func updateWindowLevel() {
        guard let window = window else { return }
        let baseBehavior: NSWindow.CollectionBehavior = [.managed, .participatesInCycle, .moveToActiveSpace]
        
        if SettingsStore.shared.settings.alwaysOnTop {
            window.level = .floating
            window.collectionBehavior = baseBehavior.union([.canJoinAllSpaces, .fullScreenAuxiliary])
        } else {
            window.level = .normal
            window.collectionBehavior = baseBehavior
        }
    }

    func updateActivationBehavior() {
        guard let panel = window as? NSPanel else { return }

        if SettingsStore.shared.settings.nonActivatingWindows {
            panel.styleMask.insert(.nonactivatingPanel)
            panel.hidesOnDeactivate = false
        } else {
            panel.styleMask.remove(.nonactivatingPanel)
        }
    }
    
    func updateFloatingButtonVisibility() {
        webViewController.updateFloatingButtonVisibility()
    }

    var popupWebView: WKWebView? { webViewController.popupWebView }
    
    // MARK: - Window Frame Persistence
    
    private func restoreWindowFrame(_ window: NSWindow) {
        let defaults = UserDefaults.standard
        if let widthValue = defaults.value(forKey: "MonoscopeWindowWidth") as? CGFloat,
           let heightValue = defaults.value(forKey: "MonoscopeWindowHeight") as? CGFloat,
           widthValue > 100 && heightValue > 100 { // Sanity check
            var frame = window.frame
            frame.size.width = widthValue
            frame.size.height = heightValue
            window.setFrame(frame, display: false)
            debugLog("📐 Restored window size: \(widthValue)x\(heightValue)")
        } else {
            debugLog("📐 Using default window size: \(Constants.defaultWindowWidth)x\(Constants.defaultWindowHeight)")
        }
    }
    
    private func saveWindowFrame() {
        guard let window = window else { return }
        let frame = window.frame
        if frame.size.width > 100 && frame.size.height > 100 { // Sanity check
            let defaults = UserDefaults.standard
            defaults.set(frame.size.width, forKey: "MonoscopeWindowWidth")
            defaults.set(frame.size.height, forKey: "MonoscopeWindowHeight")
            debugLog("💾 Saved window size: \(frame.size.width)x\(frame.size.height)")
        }
    }
    
    // MARK: - NSWindowDelegate
    
    func windowWillClose(_ notification: Notification) {
        webViewController.shutdown()
        (window as? NonActivatingPanel)?.onEscapeKey = nil
        saveWindowFrame()
        updateCascadeCountOnClose()
        onClose?(self)
    }
    
    func windowDidBecomeKey(_ notification: Notification) {
        webViewController.beginObservingContextMenus()
        // Ensure web view is first responder for keyboard shortcuts
        webViewController.view.window?.makeFirstResponder(webViewController)
    }

    func windowDidResignKey(_ notification: Notification) {
        webViewController.endObservingContextMenus()
    }
    
    func windowDidEndLiveResize(_ notification: Notification) {
        saveWindowFrame()
    }
}
