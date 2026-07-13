//
//  BrowserDetector.swift
//  Monoscope
//
//  Detects installed browsers on the system
//

import Foundation
import AppKit

struct BrowserInfo: Identifiable, Hashable {
    let name: String
    let appURL: URL
    let bundleIdentifier: String
    let icon: NSImage?

    var id: String { appURL.path }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(bundleIdentifier)
    }
    
    static func == (lhs: BrowserInfo, rhs: BrowserInfo) -> Bool {
        return lhs.bundleIdentifier == rhs.bundleIdentifier
    }
}

class BrowserDetector {
    private static let candidates = Constants.commonBrowsers.map { name, path in
        (name: name, url: URL(fileURLWithPath: path))
    }

    /// Scans common application paths for installed browsers
    static func findInstalledBrowsers() -> [BrowserInfo] {
        var browsers: [BrowserInfo] = []

        for (name, url) in candidates {
            guard let bundle = Bundle(url: url),
                  let bundleId = bundle.bundleIdentifier else {
                continue
            }

            let icon = NSWorkspace.shared.icon(forFile: url.path)

            let browser = BrowserInfo(
                name: name,
                appURL: url,
                bundleIdentifier: bundleId,
                icon: icon
            )

            browsers.append(browser)
        }

        return browsers
    }
}
