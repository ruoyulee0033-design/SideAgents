import AppKit
import UniformTypeIdentifiers

final class LaunchButton: NSButton, NSDraggingSource {
    static let reorderType = NSPasteboard.PasteboardType("local.sideagents.reorder.item")
    var dropFocus = false {
        didSet {
            wantsLayer = true
            layer?.borderWidth = dropFocus ? 2 : 0
            layer?.cornerRadius = bounds.width * 0.27
            layer?.borderColor = NSColor.systemCyan.cgColor
        }
    }
    override func mouseDown(with event: NSEvent) {
        guard let window, event.modifierFlags.intersection([.control]).isEmpty else {
            super.mouseDown(with: event)
            return
        }
        let start = event.locationInWindow
        highlight(true)
        defer { highlight(false) }
        while let next = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) {
            let p = next.locationInWindow
            if next.type == .leftMouseUp {
                if bounds.contains(convert(p, from: nil)) { _ = sendAction(action, to: target) }
                return
            }
            guard hypot(p.x - start.x, p.y - start.y) > 4, let image else { continue }
            let data = NSPasteboardItem()
            data.setString(String(tag), forType: Self.reorderType)
            let item = NSDraggingItem(pasteboardWriter: data)
            item.setDraggingFrame(bounds.insetBy(dx: 1, dy: 1), contents: image)
            hover = false
            paint()
            beginDraggingSession(with: [item], event: next, source: self)
                .animatesToStartingPositionsOnCancelOrFail = true
            return
        }
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
        -> NSDragOperation
    {
        context == .withinApplication ? .move : []
    }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        hover = bounds.contains(convert(window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil))
        paint()
    }

    private var tracking: NSTrackingArea?
    private var hover = false
    var active = false { didSet { if active != oldValue { paint() } } }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }
    override func mouseEntered(with event: NSEvent) {
        hover = true
        paint()
    }
    override func mouseExited(with event: NSEvent) {
        hover = false
        paint()
    }

    private func paint() {
        wantsLayer = true
        layer?.cornerRadius = bounds.width * 0.27
        layer?.backgroundColor = NSColor.white.withAlphaComponent(hover ? 0.23 : (active ? 0.13 : 0)).cgColor
    }
}

final class DropSurface: NSVisualEffectView {
    weak var owner: Launcher?
    private weak var marked: LaunchButton?
    private var hoverTimer: Timer?
    private var ticket = 0
    private var files = [URL]()
    private var internalSource: LaunchButton?

    static func localFiles(_ board: NSPasteboard) -> [URL] {
        let items =
            board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard items.count == board.pasteboardItems?.count,
            items.allSatisfy({ url in
                url.isFileURL && (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            })
        else { return [] }
        return items
    }
    private func target(_ info: NSDraggingInfo) -> LaunchButton? {
        let point = convert(info.draggingLocation, from: nil)
        guard bounds.contains(point) else { return nil }
        return subviews.compactMap { $0 as? LaunchButton }.first {
            $0.frame.insetBy(dx: -6, dy: -3).contains(point)
        }
    }
    private func clearHighlight() {
        hoverTimer?.invalidate()
        hoverTimer = nil
        marked?.dropFocus = false
        marked = nil
    }
    private func reset() {
        clearHighlight()
        ticket = 0
        files.removeAll()
        internalSource = nil
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        reset()
        ticket = sender.draggingSequenceNumber
        if let source = sender.draggingSource as? LaunchButton, source.superview === self {
            internalSource = source
        } else if sender.draggingSourceOperationMask.contains(.copy) {
            files = Self.localFiles(sender.draggingPasteboard)
        }
        return draggingUpdated(sender)
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard ticket == sender.draggingSequenceNumber, let button = target(sender),
            internalSource != nil || (!files.isEmpty && owner?.acceptsFiles(at: button.tag) == true)
        else {
            clearHighlight()
            return []
        }
        if marked !== button {
            clearHighlight()
            marked = button
            button.dropFocus = true
            if internalSource == nil {
                let timer = Timer(
                    timeInterval: 0.45, target: self, selector: #selector(springOpen), userInfo: nil,
                    repeats: false)
                hoverTimer = timer
                RunLoop.main.add(timer, forMode: .common)
            }
        }
        return internalSource == nil ? .copy : .move
    }
    @objc private func springOpen() {
        guard let button = marked, button.superview === self, !files.isEmpty else { return }
        owner?.bringForward(at: button.tag)
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { reset() }
    override func draggingEnded(_ sender: NSDraggingInfo) { reset() }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        !draggingUpdated(sender).isEmpty
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { reset() }
        guard ticket == sender.draggingSequenceNumber, let button = target(sender), button === marked,
            let owner, window != nil
        else { return false }
        if let source = internalSource, source.superview === self {
            return owner.reorder(from: source.tag, to: button.tag)
        }
        guard !files.isEmpty, Self.localFiles(sender.draggingPasteboard) == files else { return false }
        return owner.stageFiles(files, at: button.tag)
    }
}

// The user finishes the drag in the selected conversation. Never synthesize
// paste/return, inspect a file's contents, or send a message from SideAgents.
final class AttachmentCard: NSView, NSDraggingSource {
    let files: [URL]
    let appName: String
    var dismiss: (() -> Void)?
    var isDragging = false
    init(_ files: [URL], app: String) {
        self.appName = app
        self.files = files
        super.init(frame: NSRect(x: 0, y: 0, width: 284, height: 78))
        wantsLayer = true
        layer?.backgroundColor = NSColor(srgbRed: 0.095, green: 0.12, blue: 0.18, alpha: 0.97).cgColor
        layer?.cornerRadius = 16
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.2).cgColor
        let icon = NSImageView(frame: NSRect(x: 14, y: 19, width: 38, height: 40))
        icon.image = NSWorkspace.shared.icon(forFile: files[0].path)
        icon.imageScaling = .scaleProportionallyUpOrDown
        addSubview(icon)
        func label(_ text: String, _ y: CGFloat, _ size: CGFloat, _ color: NSColor) {
            let field = NSTextField(labelWithString: text)
            field.frame = NSRect(x: 60, y: y, width: 194, height: 18)
            field.font = .systemFont(ofSize: size, weight: size >= 13 ? .semibold : .medium)
            field.textColor = color
            field.lineBreakMode = .byTruncatingMiddle
            field.maximumNumberOfLines = 1
            addSubview(field)
        }
        label(app + "  ·  " + L(.ready), 49, 11, .systemCyan)
        label(files.count == 1 ? files[0].lastPathComponent : L(.fileCount, String(files.count)), 30, 13, .white)
        label(L(.dragHint), 9, 11, NSColor.white.withAlphaComponent(0.8))
        let close = NSButton(
            image: NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: L(.closeShelf))!,
            target: self, action: #selector(closeCard))
        close.frame = NSRect(x: 250, y: 44, width: 28, height: 28)
        close.contentTintColor = .lightGray
        close.isBordered = false
        addSubview(close)
        setAccessibilityLabel(L(.dragLabel, app, String(files.count)))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    @objc private func closeCard() { dismiss?() }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit is NSButton ? hit : self
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {
        guard !isDragging else { return }
        let point = convert(event.locationInWindow, from: nil)
        let items = files.enumerated().map { index, url -> NSDraggingItem in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let shift = CGFloat(min(index, 3)) * 3
            item.setDraggingFrame(
                NSRect(x: point.x - 20 + shift, y: point.y - 20 - shift, width: 40, height: 40),
                contents: NSWorkspace.shared.icon(forFile: url.path))
            return item
        }
        isDragging = true
        beginDraggingSession(with: items, event: event, source: self).draggingFormation = .pile
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
        -> NSDragOperation
    {
        context == .outsideApplication ? [.copy, .link] : []
    }
    func draggingSession(_ session: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation) {
        isDragging = false
        if !operation.isEmpty { dismiss?() }
    }
}
