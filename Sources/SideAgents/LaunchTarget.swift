import AppKit

struct LaunchTarget: Sendable, Codable {
    let name: String
    let bundleID: String
    var location: String? = nil

    var url: URL? {
        if let location {
            let candidate = URL(fileURLWithPath: location, isDirectory: true)
            if Bundle(url: candidate)?.bundleIdentifier == bundleID { return candidate }
        }
        let installedURL = URL(fileURLWithPath: "/Applications/\(name).app", isDirectory: true)
        if Bundle(url: installedURL)?.bundleIdentifier == bundleID {
            return installedURL
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }
}
