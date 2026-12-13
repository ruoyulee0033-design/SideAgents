import AppKit
import ApplicationServices
import QuartzCore
import ServiceManagement
import UniformTypeIdentifiers

extension NSScreen {
    fileprivate var identifier: String? {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
            let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
        else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}

@MainActor
final class Launcher: NSObject, NSApplicationDelegate, NSMenuDelegate {

    private var attachment: NSPanel?
    private var expiry: Timer?
    private var lastSpring: (id: String, time: TimeInterval)?
    private static let fileAgents: Set<String> = [
        "com.openai.codex", "com.google.GeminiMacOS", "com.google.antigravity",
    ]

    func acceptsFiles(at index: Int) -> Bool {
        apps.indices.contains(index) && Self.fileAgents.contains(apps[index].bundleID) && apps[index].url != nil
    }
    func reorder(from: Int, to: Int) -> Bool {
        guard apps.indices.contains(from), apps.indices.contains(to) else { return false }
        if from != to {
            let app = apps.remove(at: from)
            apps.insert(app, at: to)
            saveList()
        }
        return true
    }
    func bringForward(at index: Int) {
        guard acceptsFiles(at: index), let url = apps[index].url else { return }
        let app = apps[index]
        let now = ProcessInfo.processInfo.systemUptime
        if let prior = lastSpring, prior.id == app.bundleID && now - prior.time < 0.8 { return }
        lastSpring = (app.bundleID, now)
        let live = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID)
            .first { $0.bundleURL?.standardizedFileURL == url.standardizedFileURL }
        present(app, url: url, runningApp: live)
    }
    func stageFiles(_ files: [URL], at index: Int) -> Bool {
        guard !files.isEmpty, acceptsFiles(at: index), let panel, let screen = panel.screen,
            dockItems.indices.contains(index)
        else { return false }
        clearCard()
        let card = AttachmentCard(files, app: apps[index].name)
        let visible = screen.visibleFrame
        let origin = NSPoint(
            x: min(visible.maxX - card.bounds.width - 6, panel.frame.maxX + 9),
            y: max(
                visible.minY + 6,
                min(
                    panel.frame.minY + dockItems[index].button.frame.midY - card.bounds.midY,
                    visible.maxY - card.bounds.height - 6)))
        let floating = NSPanel(
            contentRect: NSRect(origin: origin, size: card.bounds.size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        floating.title = L(.shelfTitle)
        floating.level = .floating
        floating.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        floating.hidesOnDeactivate = false
        floating.isOpaque = false
        floating.hasShadow = true
        floating.backgroundColor = .clear
        floating.contentView = card
        card.dismiss = { [weak self, weak floating] in
            if self?.attachment === floating { self?.clearCard() }
        }
        attachment = floating
        floating.orderFrontRegardless()
        startExpiry()
        bringForward(at: index)
        return true
    }
    private func startExpiry() {
        expiry?.invalidate()
        expiry = Timer.scheduledTimer(
            timeInterval: 60, target: self, selector: #selector(expireCard), userInfo: nil, repeats: false)
    }
    @objc private func expireCard() {
        if (attachment?.contentView as? AttachmentCard)?.isDragging == true { startExpiry() } else { clearCard() }
    }
    private func clearCard() {
        expiry?.invalidate()
        expiry = nil
        attachment?.orderOut(nil)
        attachment = nil
    }

    private func updateLogin(_ enable: Bool) {
        let main = SMAppService.mainApp
        do {
            if enable {
                if main.status != .enabled && main.status != .requiresApproval { try main.register() }
                if main.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            } else if main.status != .notRegistered {
                try main.unregister()
            }
        } catch {
            let notice = NSAlert()
            notice.messageText = L(.loginError)
            notice.informativeText = error.localizedDescription
            notice.runModal()
        }
    }
    @objc private func switchLogin() {
        updateLogin(SMAppService.mainApp.status != .enabled)
    }

    private static let initial = [
        LaunchTarget(name: "ChatGPT", bundleID: "com.openai.codex"),
        LaunchTarget(name: "Gemini", bundleID: "com.google.GeminiMacOS"),
        LaunchTarget(name: "Antigravity", bundleID: "com.google.antigravity"),
        LaunchTarget(name: "Cockpit Tools", bundleID: "com.jlcodes.cockpit-tools"),
        LaunchTarget(name: "T3 Code (Beta)", bundleID: "com.t3tools.t3code"),
    ]
    private var apps = Launcher.loadList()
    private static func loadList() -> [LaunchTarget] {
        guard let data = UserDefaults.standard.data(forKey: "targets"),
            let list = try? JSONDecoder().decode([LaunchTarget].self, from: data),
            !list.isEmpty, Set(list.map(\.bundleID)).count == list.count
        else { return initial }
        return list
    }
    private var panel: NSPanel?
    private var minimizedWindows: [String: AXUIElement] = [:]
    private let agentQueue = DispatchQueue(label: "SideAgents.balance", qos: .utility)
    private let watcher = RequestWatcher()
    private var balances = [String: [Balance]]()
    private var checking = false
    private var lastGood = [String: TimeInterval]()
    private var heartbeat: Timer?
    private var badgeTurn = false
    private var refreshQueued = false
    private var forceRead = true
    private lazy var feed = ChangeFeed(queue: agentQueue) { [weak self] in
        DispatchQueue.main.async { [weak self] in self?.checkAgents() }
    }
    private func startClock() {
        guard heartbeat == nil && !paused else { return }
        badgeTurn = false
        let timer = Timer(timeInterval: 2, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        timer.tolerance = 0.15
        timer.fireDate = Date(timeIntervalSinceNow: 2)
        RunLoop.main.add(timer, forMode: .common)
        heartbeat = timer
    }
    private func stopClock() {
        heartbeat?.invalidate()
        heartbeat = nil
        refreshQueued = false
        let feed = self.feed
        agentQueue.async { feed.stop() }
    }
    @objc private func tick() {
        checkAgents()
        badgeTurn.toggle()
        if !badgeTurn { refreshBadges() }
    }
    private func checkAgents() {
        guard !paused else { return }
        guard !checking else {
            refreshQueued = true
            return
        }
        let seeCodex = apps.contains { $0.bundleID == Agents.codex }
        let seeAnti = apps.contains { $0.bundleID == Agents.anti }
        let feed = self.feed
        guard seeCodex || seeAnti else {
            if forceRead {
                agentQueue.async { feed.stop() }
                forceRead = false
            }
            return
        }
        let pid =
            seeCodex
            ? NSRunningApplication.runningApplications(withBundleIdentifier: Agents.codex).first?.processIdentifier
            : nil
        let antiLive =
            seeAnti && !NSRunningApplication.runningApplications(withBundleIdentifier: Agents.anti).isEmpty
        let now = ProcessInfo.processInfo.systemUptime
        let force = forceRead
        forceRead = false
        checking = true
        let watcher = self.watcher
        agentQueue.async { [weak self] in
            let question = pid.map { watcher.codex(pid: $0) } ?? false
            let review = antiLive && watcher.anti(force: force)
            feed.observe(watcher.monitoredPaths(codex: pid != nil, anti: antiLive))
            let codex = seeCodex ? watcher.balances(codex: true, force: force) : nil
            let anti = seeAnti ? watcher.balances(codex: false, force: force) : nil
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.checking = false
                guard !self.paused else { return }
                var changed = false
                @MainActor func apply(_ id: String, _ bars: [Balance]?) {
                    guard let bars else { return }
                    if bars.contains(where: { $0.level != nil }) {
                        self.lastGood[id] = now
                    } else if let t = self.lastGood[id], now - t < 40 {
                        return
                    }
                    if self.balances[id] != bars {
                        self.balances[id] = bars
                        changed = true
                    }
                }
                apply(Agents.codex, codex)
                apply(Agents.anti, anti)
                if changed { self.showState() }
                if question { self.bounce(Agents.codex) }
                if review { self.bounce(Agents.anti) }
                if self.refreshQueued {
                    self.refreshQueued = false
                    self.checkAgents()
                }
            }
        }
    }
    private func bounce(_ id: String) {
        guard let i = apps.firstIndex(where: { $0.bundleID == id }), dockItems.indices.contains(i),
            !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
        else { return }
        let button = dockItems[i].button
        button.wantsLayer = true
        let motion = CAKeyframeAnimation(keyPath: "transform.translation.y")
        let height: CGFloat = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1.5 : 5
        motion.values = [0, height, 0, height * 0.55, 0, 0]
        motion.keyTimes = [0, 0.21, 0.4, 0.55, 0.72, 1]
        motion.duration = 0.8
        motion.repeatCount = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1 : 3
        motion.calculationMode = .cubic
        button.layer?.add(motion, forKey: "needsAction")
    }

    private let connections = ConnectionMonitor()
    @objc private func refreshConnection() { connections.retry() }
    func applicationWillTerminate(_ notification: Notification) {
        stopClock()
        connections.stop()
    }
    private var dockItems:
        [(button: LaunchButton, badge: NotificationBadge, meter: BalanceView, mark: RunningMark)] = []
    private var badgePIDs = [String: pid_t]()
    private var fetchingBadges = false
    private var refreshPending = false
    private var paused = false
    private var picker: NSOpenPanel?
    private var labels: [String: String] = [:]
    private var screen: NSScreen? {
        let screens = NSScreen.screens
        if let id = UserDefaults.standard.string(forKey: "screenID"),
            let chosen = screens.first(where: { $0.identifier == id })
        {
            return chosen
        }
        return screens.min { $0.frame.minX < $1.frame.minX } ?? NSScreen.main
    }
    private var step: CGFloat {
        min(48, floor(((screen?.visibleFrame.height ?? 800) - 32) / CGFloat(apps.count)))
    }
    private var panelSize: NSSize { NSSize(width: 66, height: CGFloat(apps.count) * step + 16) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: panelSize),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "SideAgents"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        self.panel = panel
        connections.onChange = { [weak self] in self?.showState() }
        connections.start()
        rebuild()
        if CommandLine.arguments.contains("--enable-login") { updateLogin(true) }
        startClock()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenLayoutChanged(_:)),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let center = NSWorkspace.shared.notificationCenter
        for event in [
            NSWorkspace.didActivateApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didLaunchApplicationNotification, NSWorkspace.screensDidSleepNotification,
            NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification,
        ] {
            center.addObserver(self, selector: #selector(workspaceChanged(_:)), name: event, object: nil)
        }
    }

    private func menu(for index: Int) -> NSMenu {
        let menu = NSMenu()
        menu.title = String(index)
        menu.delegate = self
        return menu
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let index = Int(menu.title) ?? -1
        func add(_ title: String, _ symbol: String, _ action: Selector, enabled: Bool = true) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            item.target = enabled ? self : nil
            item.tag = index
            item.isEnabled = enabled
            menu.addItem(item)
        }
        menu.autoenablesItems = false
        if apps.indices.contains(index) {
            menu.addItem(.sectionHeader(title: apps[index].name))
            add(L(.up), "arrow.up", #selector(moveUp(_:)), enabled: index > 0)
            add(L(.down), "arrow.down", #selector(moveDown(_:)), enabled: index < apps.count - 1)
            add(L(.remove), "minus.circle", #selector(remove(_:)), enabled: apps.count > 1)
            menu.addItem(.separator())
        }
        add(L(.addApps), "plus.circle", #selector(addApplication))
        let location = NSMenuItem(title: L(.display), action: nil, keyEquivalent: "")
        location.image = NSImage(systemSymbolName: "display", accessibilityDescription: nil)
        let choices = NSMenu()
        let saved = UserDefaults.standard.string(forKey: "screenID")
        func option(_ title: String, _ id: String?) {
            let item = NSMenuItem(title: title, action: #selector(selectScreen(_:)), keyEquivalent: "")
            item.representedObject = id
            item.target = self
            item.state = id == saved ? .on : .off
            choices.addItem(item)
        }
        option(L(.automatic), nil)
        for (n, screen) in NSScreen.screens.enumerated() {
            if let id = screen.identifier { option("\(n+1) · \(screen.localizedName)", id) }
        }
        if let saved, !NSScreen.screens.contains(where: { $0.identifier == saved }) {
            let offline = NSMenuItem(
                title: L(.unavailable), action: nil, keyEquivalent: "")
            choices.addItem(offline)
        }
        location.submenu = choices
        menu.addItem(location)
        let language = NSMenuItem(title: L(.language), action: nil, keyEquivalent: "")
        language.image = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        let options = NSMenu()
        for locale in AppLanguage.allCases {
            let option = NSMenuItem(title: locale.title, action: #selector(selectLanguage(_:)), keyEquivalent: "")
            option.representedObject = locale.rawValue
            option.state = locale == AppLanguage.current ? .on : .off
            option.target = self
            options.addItem(option)
        }
        language.submenu = options
        menu.addItem(language)
        if !AXIsProcessTrusted() {
            add(L(.minimize), "macwindow", #selector(requestAccessibility(_:)))
        }
        menu.addItem(.separator())
        let login = SMAppService.mainApp.status
        add(
            login == .requiresApproval ? L(.loginPending) : L(.login), "power.circle",
            #selector(switchLogin))
        menu.items.last?.state = login == .enabled ? .on : (login == .requiresApproval ? .mixed : .off)
        add(L(.checkNetwork), "arrow.clockwise", #selector(refreshConnection))
        add(L(.about), "info.circle", #selector(about))
        add(L(.quit), "power", #selector(quit))
    }

    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func about() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(
                string: L(.aboutText)
            )
        ])
    }
    @objc private func selectLanguage(_ item: NSMenuItem) {
        guard let code = item.representedObject as? String, let language = AppLanguage(rawValue: code),
            language != AppLanguage.current
        else { return }
        language.select()
        showState()
        if let shelf = attachment, let oldCard = shelf.contentView as? AttachmentCard {
            let replacement = AttachmentCard(oldCard.files, app: oldCard.appName)
            replacement.dismiss = oldCard.dismiss
            shelf.title = L(.shelfTitle)
            shelf.contentView = replacement
        }
        picker?.title = L(.addTitle)
        picker?.prompt = L(.add)
        picker?.message = L(.addHint)
    }

    @objc private func selectScreen(_ item: NSMenuItem) {
        UserDefaults.standard.set(item.representedObject as? String, forKey: "screenID")
        rebuild()
    }
    @objc private func moveUp(_ item: NSMenuItem) {
        guard apps.indices.contains(item.tag), item.tag > 0 else { return }
        apps.swapAt(item.tag, item.tag - 1)
        saveList()
    }
    @objc private func moveDown(_ item: NSMenuItem) {
        guard apps.indices.contains(item.tag), item.tag + 1 < apps.count else { return }
        apps.swapAt(item.tag, item.tag + 1)
        saveList()
    }
    @objc private func remove(_ item: NSMenuItem) {
        guard apps.indices.contains(item.tag), apps.count > 1 else { return }
        let removed = apps.remove(at: item.tag)
        minimizedWindows[removed.bundleID] = nil
        labels[removed.bundleID] = nil
        saveList()
    }
    @objc private func addApplication() {
        if let picker {
            picker.makeKeyAndOrderFront(nil)
            return
        }
        let dialog = NSOpenPanel()
        dialog.title = L(.addTitle)
        dialog.prompt = L(.add)
        dialog.message =
            L(.addHint)
        dialog.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        dialog.allowedContentTypes = [.applicationBundle]
        dialog.canChooseDirectories = false
        dialog.allowsMultipleSelection = true
        dialog.treatsFilePackagesAsDirectories = false
        picker = dialog
        NSApp.activate(ignoringOtherApps: true)
        dialog.begin { [weak self] response in
            guard let self else { return }
            self.picker = nil
            guard response == .OK else { return }
            var skipped = [String]()
            for url in dialog.urls {
                guard let id = Bundle(url: url)?.bundleIdentifier, id != Bundle.main.bundleIdentifier,
                    !self.apps.contains(where: { $0.bundleID == id })
                else {
                    skipped.append(url.lastPathComponent)
                    continue
                }
                let name = url.deletingPathExtension().lastPathComponent
                self.apps.append(LaunchTarget(name: name, bundleID: id, location: url.path))
            }
            self.saveList()
            if !skipped.isEmpty {
                let notice = NSAlert()
                notice.messageText = L(.skipped)
                notice.informativeText = skipped.joined(separator: "\n")
                notice.runModal()
            }
        }
    }
    private func saveList() {
        if let data = try? JSONEncoder().encode(apps) { UserDefaults.standard.set(data, forKey: "targets") }
        rebuild()
    }
    private func rebuild() {
        guard let panel else { return }
        clearCard()
        dockItems.removeAll()
        panel.setContentSize(panelSize)
        let background = DropSurface(frame: NSRect(origin: .zero, size: panelSize))
        background.owner = self
        background.registerForDraggedTypes([LaunchButton.reorderType, .fileURL])
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 17
        background.layer?.masksToBounds = true
        background.layer?.borderWidth = 1
        background.layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        background.menu = menu(for: -1)
        let stride = step
        let size = min(42, max(4, stride - 4))
        for (index, app) in apps.enumerated() {
            let middle = panelSize.height - 8 - stride * (CGFloat(index) + 0.5)
            let frame = NSRect(x: (60 - size) / 2, y: middle - size / 2, width: size, height: size)
            let button = LaunchButton(frame: frame)
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleProportionallyDown
            button.setAccessibilityLabel(app.name)
            button.tag = index
            button.target = self
            button.action = #selector(toggleApp(_:))
            button.menu = menu(for: index)
            if let url = app.url {
                let icon = NSWorkspace.shared.icon(forFile: url.path)
                icon.size = NSSize(width: size - 2, height: size - 2)
                button.image = icon
            } else {
                button.image = NSImage(systemSymbolName: "app", accessibilityDescription: app.name)
            }
            let barHeight = max(4, min(size - 3, 37))
            let meter = BalanceView(frame: NSRect(x: 56, y: middle - barHeight / 2, width: 5, height: barHeight))
            let mark = RunningMark(frame: .zero)
            mark.isHidden = true
            background.addSubview(mark)
            background.addSubview(meter)
            background.addSubview(button)
            let badge = NotificationBadge(frame: .zero)
            badge.isHidden = true
            background.addSubview(badge, positioned: .above, relativeTo: button)
            dockItems.append((button, badge, meter, mark))
        }
        panel.contentView = background
        positionPanel()
        panel.orderFrontRegardless()
        forceRead = true
        checkAgents()
        showState()
        refreshBadges()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        positionPanel()
        panel?.orderFrontRegardless()
        return false
    }
    @objc private func screenLayoutChanged(_ notification: Notification) { rebuild() }
    private func positionPanel() {
        guard let frame = screen?.visibleFrame else { return }
        panel?.setFrameOrigin(NSPoint(x: frame.minX + 9, y: round(frame.midY - panelSize.height / 2)))
    }

    @objc private func workspaceChanged(_ event: Notification) {
        if event.name == NSWorkspace.screensDidSleepNotification {
            paused = true
            stopClock()
            connections.suspend()
            clearCard()
            return
        }
        if event.name == NSWorkspace.screensDidWakeNotification || event.name == NSWorkspace.didWakeNotification {
            paused = false
            startClock()
            connections.resume()
            forceRead = true
            checkAgents()
            positionPanel()
        }
        if event.name == NSWorkspace.didTerminateApplicationNotification,
            let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
            let id = app.bundleIdentifier
        {
            minimizedWindows[id] = nil
            labels[id] = nil
        }
        guard !paused else { return }
        if event.name == NSWorkspace.didLaunchApplicationNotification
            || event.name == NSWorkspace.didTerminateApplicationNotification
        {
            guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                let id = app.bundleIdentifier, apps.contains(where: { $0.bundleID == id })
            else { return }
            if id == Agents.codex || id == Agents.anti { checkAgents() }
        }
        showState()
        if event.name != NSWorkspace.didActivateApplicationNotification { refreshBadges() }
    }
    private func showState() {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        connections.updateRunning(running.intersection(apps.map(\.bundleID)))
        for (app, item) in zip(apps, dockItems) {
            let live = running.contains(app.bundleID)
            let active = front == app.bundleID
            let state = active ? L(.active) : (live ? L(.running) : L(.stopped))
            let label = live ? labels[app.bundleID] : nil
            let button = item.button
            button.active = active
            let target = NetworkTarget(bundleID: app.bundleID)
            item.mark.update(
                running: live, front: active, offline: connections.offline(target), middle: button.frame.midY)
            let network = live ? " · " + connections.message(target) : ""
            let readings = balances[app.bundleID] ?? []
            item.meter.bars = readings
            var suffix = ""
            if app.bundleID == Agents.codex, let one = readings.first {
                suffix = " · " + one.text
            } else if app.bundleID == Agents.anti, readings.count == 2 {
                suffix = "\n" + L(.top) + " · " + readings[0].text + "\n" + L(.bottom) + " · " + readings[1].text
            }
            let value =
                state + network + (label.map { " · " + ($0 == "•" ? L(.notification) : L(.badge, $0)) } ?? "")
            let tip = app.name + " · " + value + suffix
            if button.toolTip != tip {
                button.toolTip = tip
                button.setAccessibilityValue(value + suffix)
                item.badge.update(label, at: button.frame)
            }
        }
    }
    @objc private func refreshBadges() {
        guard !paused else { return }
        guard !fetchingBadges else {
            refreshPending = true
            return
        }
        var lookup = [String: pid_t]()
        for target in apps {
            lookup[target.bundleID] =
                NSRunningApplication.runningApplications(withBundleIdentifier: target.bundleID).first?
                .processIdentifier
        }
        let pids = lookup
        if pids != badgePIDs {
            badgePIDs = pids
            showState()
        }
        let running = apps.filter { pids[$0.bundleID] != nil }
        guard !running.isEmpty else {
            if !labels.isEmpty {
                labels = [:]
                showState()
            }
            return
        }
        fetchingBadges = true
        DispatchQueue.global(qos: .utility).async {
            let result = DockBadges.fetch(running, pids: pids)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.fetchingBadges = false
                if let result, result != self.labels {
                    self.labels = result
                    if !self.paused { self.showState() }
                }
                if self.refreshPending {
                    self.refreshPending = false
                    self.refreshBadges()
                }
            }
        }
    }

    @objc private func toggleApp(_ button: NSButton) {
        guard apps.indices.contains(button.tag) else { return }
        button.layer?.removeAnimation(forKey: "needsAction")
        let app = apps[button.tag]
        guard let url = app.url else {
            showError(for: app, reason: L(.missing))
            return
        }
        let workspace = NSWorkspace.shared
        let runningApp = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID)
            .first { $0.bundleURL?.standardizedFileURL == url.standardizedFileURL }
        if let runningApp, !runningApp.isHidden,
            workspace.frontmostApplication?.processIdentifier == runningApp.processIdentifier
        {
            if let window = minimizeFocusedWindow(of: runningApp) {
                minimizedWindows[app.bundleID] = window
            } else {
                runningApp.hide()
            }
            return
        }

        present(app, url: url, runningApp: runningApp)
    }

    private func present(_ app: LaunchTarget, url: URL, runningApp: NSRunningApplication?) {
        let workspace = NSWorkspace.shared
        if AXIsProcessTrusted(), let window = minimizedWindows.removeValue(forKey: app.bundleID) {
            if AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success
            {
                AXUIElementPerformAction(window, kAXRaiseAction as CFString)
            }
        }

        if let runningApp, runningApp.isHidden {
            runningApp.unhide()
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = false
        workspace.openApplication(at: url, configuration: configuration) { [weak self] _, error in
            guard let error else { return }
            Task { @MainActor in
                self?.showError(for: app, reason: error.localizedDescription)
            }
        }
    }

    private func minimizeFocusedWindow(of app: NSRunningApplication) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.3)

        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(application, kAXFocusedWindowAttribute as CFString, &value)
        guard result == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }

        let window = value as! AXUIElement
        guard AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success
        else {
            return nil
        }
        return window
    }

    @objc private func requestAccessibility(_ item: NSMenuItem) {
        if AXIsProcessTrusted() {
            item.menu?.removeItem(item)
            return
        }
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    private func showError(for app: LaunchTarget, reason: String) {
        let alert = NSAlert()
        alert.messageText = L(.openError, app.name)
        alert.informativeText = reason
        alert.runModal()
    }
}
