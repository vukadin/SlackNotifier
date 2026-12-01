//
//  Utils.swift
//  SlackNotifier
//
//  Created by huikai on 2022/6/11.
//

import Foundation
import AppKit

enum Utils {

    static func getAppIcon(bundleId: String) -> NSImage {
        let defaultIcon = NSImage(named: "StatusIcon")!
        guard let appFullPath = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)?.absoluteURL.path else {
            return defaultIcon
        }

        return NSWorkspace.shared.icon(forFile: appFullPath)
    }

    static var appVersion: String {
        let shortVersionString = Bundle.main.infoDictionary!["CFBundleShortVersionString"] as! String
        let buildNumber = Bundle.main.infoDictionary!["CFBundleVersion"] as? String

        if let buildNumber {
            return "\(shortVersionString) build \(buildNumber)"
        }

        return shortVersionString
    }

}
