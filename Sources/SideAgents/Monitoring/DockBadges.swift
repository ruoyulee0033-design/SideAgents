import AppKit
import ApplicationServices

// Same LaunchServices "StatusLabel" that lsappinfo displays. These symbols are
// optional. Validate the session by bundle ID before accepting even a nil badge.
private enum InProcessLabels {
    typealias ASN = @convention(c) (CFAllocator?, pid_t) -> Unmanaged<CFTypeRef>?
    typealias Item = @convention(c) (Int32, CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    private static let functions: (ASN, Item)? = {
        let path =
            "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/LaunchServices"
        guard let handle = dlopen(path, RTLD_LAZY | RTLD_LOCAL),
            let create = dlsym(handle, "_LSASNCreateWithPid"),
            let copy = dlsym(handle, "_LSCopyApplicationInformationItem")
        else { return nil }
        return (unsafeBitCast(create, to: ASN.self), unsafeBitCast(copy, to: Item.self))
    }()
    static func read(_ apps: [LaunchTarget], _ pids: [String: pid_t]) -> [String: String]? {
        guard let (create, copy) = functions else { return nil }
        var result: [String: String] = [:]
        for app in apps {
            guard let pid = pids[app.bundleID], let asn = create(nil, pid)?.takeRetainedValue(),
                copy(-2, asn, "CFBundleIdentifier" as CFString)?.takeRetainedValue() as? String == app.bundleID
            else { return nil }
            guard let raw = copy(-2, asn, "StatusLabel" as CFString)?.takeRetainedValue() else { continue }
            guard let dict = raw as? [String: Any] else { return nil }
            if let value = dict["label"] { result[app.bundleID] = String(describing: value) }
        }
        return result
    }
}

enum DockBadges {
    static func fetch(_ apps: [LaunchTarget], pids: [String: pid_t]) -> [String: String]? {
        guard let raw = InProcessLabels.read(apps, pids) else { return read(for: apps) }
        var labels = raw.compactMapValues(displayLabel)
        addAccessibilityLabels(for: apps.filter { labels[$0.bundleID] == nil }, to: &labels)
        return labels
    }
    static func read(for apps: [LaunchTarget]) -> [String: String]? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/lsappinfo")
        process.arguments = apps.flatMap { ["info", "-only", "StatusLabel", $0.bundleID] }
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }

        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
        guard process.terminationStatus == 0, lines.count == apps.count else { return nil }

        var labels: [String: String] = [:]
        for (app, line) in zip(apps, lines) {
            let marker = #""label"=""#
            if let start = line.range(of: marker),
                let end = line[start.upperBound...].firstIndex(of: "\"")
            {
                labels[app.bundleID] = displayLabel(String(line[start.upperBound..<end]))
            }
        }
        addAccessibilityLabels(for: apps.filter { labels[$0.bundleID] == nil }, to: &labels)
        return labels
    }

    private static func displayLabel(_ label: String) -> String? {
        let value = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value != "0" else { return nil }
        if let count = UInt(value) { return count > 99 ? "99+" : String(count) }
        if value.hasSuffix("+"), let count = UInt(value.dropLast()), count > 0 {
            return count >= 99 ? "99+" : value
        }
        return "•"
    }

    private static func addAccessibilityLabels(for apps: [LaunchTarget], to labels: inout [String: String]) {
        guard !apps.isEmpty, AXIsProcessTrusted(),
            let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else {
            return
        }
        let application = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.3)
        let children = attribute(kAXChildrenAttribute, of: application) as? [AXUIElement] ?? []
        guard let list = children.first(where: { attribute(kAXRoleAttribute, of: $0) as? String == kAXListRole }),
            let items = attribute(kAXChildrenAttribute, of: list) as? [AXUIElement]
        else { return }

        let targets = apps.map { (app: $0, url: $0.url?.standardizedFileURL) }
        for item in items {
            guard attribute(kAXSubroleAttribute, of: item) as? String == kAXApplicationDockItemSubrole else {
                continue
            }
            let url = (attribute(kAXURLAttribute, of: item) as? URL)?.standardizedFileURL
            let title = url == nil ? attribute(kAXTitleAttribute, of: item) as? String : nil
            guard
                let app = targets.first(where: { target in
                    if let url { return target.url == url }
                    return target.app.name == title
                })?.app, let label = attribute("AXStatusLabel", of: item) as? String
            else { continue }
            labels[app.bundleID] = displayLabel(label)
        }
    }

    private static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
}
