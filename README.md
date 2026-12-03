<img src="Monoscope/Resources/monoscope-icon.png" alt="Monoscope logo" width="160" />

# Monoscope 

A minimal macOS browser designed as a quick preview layer before opening links in your main browser.

## Features

- **Frameless floating windows** – Distraction-free web content viewing
- **Keyboard-first workflow** – Press `Cmd+O` to open the current page in your main browser
- **Zero clutter** – No address bar, no toolbars, just content
- **Always available** – Stays running in menu bar for instant link opens
- **Privacy-focused** – No telemetry, no URL logging
- **Smart navigation** – Links open in the same window, external clicks create new windows
- **Authorization handoff** – Complete OAuth sign-in for local apps, deliver their callback, and automatically close the sign-in window

## Quick Start

Download released versions from [GitHub Releases](https://github.com/martindisley/monoscope/releases).
See [RELEASING.md](RELEASING.md) for installation, signing limitations, and the release process.

### Requirements

- macOS 13.0 (Ventura) or later
- Apple's Command Line Tools (`xcode-select --install`)

### Building

**Build via Terminal** (does not require the Xcode app)

```bash
cd ~/workspace/monoscope
./rebuild.sh
```

This creates an ad-hoc-signed app at `.build/Release/Monoscope.app`. To copy it to `/Applications` and register it with LaunchServices, run:

```bash
./rebuild.sh --install
```

The app can be built with Command Line Tools alone. Xcode remains optional for its graphical debugger and test runner.

If the build reports that Command Line Tools cannot compile macOS frameworks, reinstall the Command Line Tools for your installed macOS version from [Apple Developer Downloads](https://developer.apple.com/download/all/). This repairs a mismatched compiler/SDK installation without upgrading macOS or installing Xcode.

### Installation

1. Build the app using one of the methods above
2. Find `Monoscope.app` in the build products
3. Drag it to `/Applications`
4. Launch Monoscope
5. Follow the welcome screen instructions

## Setting as Default Browser

1. Open **System Settings**
2. Navigate to **Desktop & Dock**
3. Scroll down to **Default web browser**
4. Select **Monoscope**

Now when you click links in Mail, Messages, Slack, or any other app, they'll open in Monoscope!

## ⌨️ Keyboard Shortcuts

| Shortcut | Action |
|----------|--------|
| `Cmd+O` | Open current page in main browser |
| `Shift+Cmd+C` | Copy current URL to clipboard |
| `Cmd+W` | Close window |
| `Cmd+R` | Reload page |
| `Cmd+[` | Go back |
| `Cmd+]` | Go forward |
| `Esc` | Close window (configurable) |

## Settings

Access settings via the menu bar icon (network symbol).

### Main Browser
Choose which browser to use when you press `Cmd+O`:
- Safari (default fallback)
- Chrome, Firefox, Arc, Zen, Brave, Edge, etc.

### Appearance
- **Show floating Open button** – Toggle the overlay button in the top-right
- **Always on top** – Keep windows above other apps

### Behavior
- **Close after open** – Auto-close window after sending to main browser
- **Esc closes window** – Enable/disable Escape key shortcut

## Architecture

```
Monoscope/
├── App/
│   ├── main.swift                 # Entry point
│   ├── AppDelegate.swift          # URL handling, window tracking
│   ├── Info.plist                 # URL scheme registration
│   └── Monoscope.entitlements # Sandbox permissions
├── Core/
│   ├── URLRouter.swift            # Routes URLs to windows
│   ├── MiniWindowController.swift # Frameless window management
│   └── WebViewController.swift    # WebKit integration
├── Settings/
│   ├── SettingsStore.swift        # UserDefaults persistence
│   ├── SettingsView.swift         # Settings UI
│   ├── BrowserDetector.swift      # Find installed browsers
│   └── WelcomeView.swift          # First-launch welcome
├── UI/
│   ├── FloatingButton.swift       # Overlay open button
│   ├── AboutView.swift            # About dialog
│   └── MenuBarManager.swift       # Menu bar icon
└── Utilities/
    ├── BrowserOpener.swift        # Open URLs in specific browsers
    └── Constants.swift            # App constants
```

## Testing

See [TESTING.md](TESTING.md) for the manual test checklist.

### Signing in to another app

Open the app's authorization link in Monoscope, sign in, and approve access. Monoscope
recognises authorization-code flows containing `redirect_uri` and `state`:

- **Local callbacks** (`http://127.0.0.1:<port>/…`, `localhost`, or `[::1]`) load unchanged,
  without an HTTPS upgrade. The auth window closes after a matching code/state callback
  finishes loading with an HTTP 2xx response.
- **App-scheme callbacks** prompt before opening the registered app. The window closes
  only once macOS confirms the handoff. Unknown schemes outside the expected auth
  callback remain blocked.
- Sign-in popups preserve their opener relationship and close with the completed flow.
  Other Monoscope windows stay open. Where macOS identifies the requesting application,
  Monoscope brings it forward after handoff.
- Failed, denied, or mismatched callbacks leave the window open. Auth flows are excluded
  from Monoscope's browsing history; URLs are not printed in navigation debug logs.

The requesting app—not Monoscope—validates OAuth and exchanges the code for tokens.
A successful HTTP response or OS handoff confirms delivery, not the final token exchange.
HTTPS website callbacks and flows without `state` do not trigger automatic closing.
OpenCode running on a different machine needs its own remote callback workflow.

Test this entirely locally with `bash scripts/test-local.sh`; no real service login is used.

### Quick Smoke Test

1. Set Monoscope as default browser
2. Click a link in Mail → should open in Monoscope
3. Click link within page → should navigate in same window
4. Press `Cmd+O` → should open in your main browser (not loop back)
5. Test `mailto:` link → should open Mail app
6. Open Settings → change preferences

## Development

### Code Structure

- **AppDelegate** – Main coordinator, owns window array and URL router
- **URLRouter** – Creates new windows for external URL opens
- **MiniWindowController** – Manages frameless NSPanel
- **WebViewController** – WKWebView with navigation/UI delegates
- **SettingsStore** – Observable singleton for app settings

### Key Implementation Details

#### Preventing New Windows
```swift
// WKUIDelegate
func webView(_ webView: WKWebView, createWebViewWith...) -> WKWebView? {
    // Load in existing window instead of creating new
    webView.load(URLRequest(url: url))
    return nil
}
```

#### Opening in Main Browser (No Loop)
```swift
// Open in specific app, bypassing default browser
NSWorkspace.shared.open([url], 
                        withApplicationAt: browserAppURL,
                        configuration: config)
```

#### External vs Internal Navigation
- External: URLs from `application(_:open:)` → new window
- Internal: WKNavigationDelegate → same window
