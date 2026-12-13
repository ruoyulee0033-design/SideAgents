import AppKit

@main
private struct LauncherApp {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let launcher = Launcher()
        application.setActivationPolicy(.accessory)
        application.delegate = launcher
        withExtendedLifetime(launcher) {
            application.run()
        }
    }
}
