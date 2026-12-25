import AppKit
import Carbon
import ApplicationServices

// The knob follows the pointer. Only releasing it commits a level change.
final class ReadingSlider: NSView {
    var changed: ((Background) -> Void)?
    private var committed = ReadingPosition()
    var ink = NSColor.labelColor
    var accent = NSColor.controlAccentColor
    var onPosition: ((CGFloat) -> Void)?
    private var drag: CGFloat? {
        didSet { onPosition?(drag ?? CGFloat(committed.fraction)) }
    }
    private var grabOffset: CGFloat = 0
    private var halfRail: CGFloat { max(1, bounds.midX - 47) }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
    private func position(_ event: NSEvent) -> CGFloat {
        let x = convert(event.locationInWindow, from: nil).x
        return min(1, max(0, 0.5 + (x - grabOffset - bounds.midX) / (2 * halfRail)))
    }
    override func mouseDown(with event: NSEvent) {
        let pointer = convert(event.locationInWindow, from: nil).x
        let thumb = bounds.midX + (2 * CGFloat(committed.fraction) - 1) * halfRail
        grabOffset = abs(pointer - thumb) <= 6 ? pointer - thumb : 0
        drag = position(event)
        needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        guard drag != nil else { return }
        drag = position(event)
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        guard drag != nil else { return }
        let next = committed.release(at: Double(position(event)))
        cancelDrag()
        if let next = next { changed?(next) }
    }
    func cancelDrag() {
        drag = nil
        grabOffset = 0
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        let progress = drag ?? CGFloat(committed.fraction)
        let y = bounds.midY
        let left = bounds.midX - halfRail
        let x = left + 2 * halfRail * progress
        let track = NSRect(x: left, y: y - 2, width: 2 * halfRail, height: 4)
        ink.withAlphaComponent(0.22).setFill()
        NSBezierPath(roundedRect: track, xRadius: 2, yRadius: 2).fill()
        accent.setFill()
        NSBezierPath(roundedRect: NSRect(x: left, y: y-2, width: x-left, height: 4),
                     xRadius: 2, yRadius: 2).fill()
        NSBezierPath(ovalIn: NSRect(x: x-6, y: y-6, width: 12, height: 12)).fill()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: x-2.5, y: y-2.5, width: 5, height: 5)).fill()
        for option in Background.allCases {
            let label = NSAttributedString(string: option.rawValue, attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .medium),
                .foregroundColor: ink.withAlphaComponent(0.87)])
            let size = label.size()
            let center = option == .beginner ? CGFloat(21) : bounds.width - 21
            label.draw(at: NSPoint(x: center-size.width/2, y: y-size.height/2))
        }
    }
}

// A visible, independent drag target inside the panel, even when WeChat owns focus.
final class ResizeGrip: NSView {
    var changed: ((NSSize) -> Void)?
    private var start = NSPoint.zero
    private var initial = NSSize.zero
    private var tracking: NSTrackingArea?
    private lazy var diagonal: NSCursor = {
        let image = NSImage(size: NSMakeSize(24,24), flipped: false) { _ in
            let path = NSBezierPath()
            path.move(to: NSMakePoint(4,20))
            path.line(to: NSMakePoint(20,4))
            for (x,y,d): (CGFloat,CGFloat,CGFloat) in [(4,20,7),(20,4,-7)] {
                path.move(to: NSMakePoint(x+d,y))
                path.line(to: NSMakePoint(x,y))
                path.line(to: NSMakePoint(x,y-d))
            }
            path.lineWidth = 4
            NSColor.white.setStroke()
            path.stroke()
            path.lineWidth = 2
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        return NSCursor(image: image, hotSpot: NSMakePoint(12,12))
    }()

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = tracking { removeTrackingArea(old) }
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect,
            .mouseEnteredAndExited, .mouseMoved, .cursorUpdate], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }
    override func mouseEntered(with event: NSEvent) { diagonal.set() }
    override func mouseMoved(with event: NSEvent) { diagonal.set() }
    override func cursorUpdate(with event: NSEvent) { diagonal.set() }
    override func mouseExited(with event: NSEvent) { NSCursor.arrow.set() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) {
        start = NSEvent.mouseLocation
        initial = window?.frame.size ?? .zero
        if event.clickCount == 2 { changed?(NSMakeSize(294,144)) }
    }
    override func mouseDragged(with event: NSEvent) {
        diagonal.set()
        let now = NSEvent.mouseLocation
        changed?(NSMakeSize(initial.width + round(now.x-start.x), initial.height + round(start.y-now.y)))
    }
    override func mouseUp(with event: NSEvent) {
        if !bounds.contains(convert(event.locationInWindow, from: nil)) { NSCursor.arrow.set() }
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.8).setStroke()
        for length: CGFloat in [5,10,15] {
            let path = NSBezierPath()
            path.lineWidth = 1.6
            path.move(to: NSMakePoint(20-length,5))
            path.line(to: NSMakePoint(20,5+length))
            path.stroke()
        }
    }
}

final class ReadingView: NSTextView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class Note: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextViewDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    var provider: Provider?
    var selecting: EventHotKeyRef?
    var settingsOpen = false
    let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    @objc func settings() {
        guard !settingsOpen else { return }
        dismissQuick()
        settingsOpen = true
        defer { settingsOpen = false }
        NSApp.activate(ignoringOtherApps: true)
        let box = NSAlert()
        box.messageText = "KNOW-ALL · API 设置"
        box.informativeText = "兼容 Chat Completions。仅填写可信服务的地址。密钥仅本次有效。⇧⌘K 会发送选区及可读取的前后文（各最多80字）。复制回退可能发送整条消息。"
        let form = NSView(frame: NSMakeRect(0, 0, 404, 118))
        let address = NSTextField(string: provider?.endpoint.absoluteString ?? "https://api.openai.com/v1")
        let secret = NSSecureTextField(frame: .zero)
        secret.placeholderString = "API Key"
        let model = NSTextField(string: provider?.model ?? ProcessInfo.processInfo.environment["KNOW_ALL_MODEL"] ?? "gpt-6.2-sol")
        let fields: [NSTextField] = [address, secret, model]
        for (i, field) in fields.enumerated() {
            let y = CGFloat(84 - 40*i)
            let label = NSTextField(labelWithString: ["API URL","Key","Model"][i])
            label.frame = NSMakeRect(0,y,76,22)
            field.frame = NSMakeRect(80,y,308,26)
            form.addSubview(label)
            form.addSubview(field)
        }
        address.nextKeyView = secret
        secret.nextKeyView = model
        box.accessoryView = form
        box.window.initialFirstResponder = secret
        box.addButton(withTitle: "启用 API")
        box.addButton(withTitle: "取消")
        while true {
            let action = box.runModal()
            if action == .alertFirstButtonReturn {
                guard let next = Provider(address.stringValue, secret.stringValue, model.stringValue) else {
                    box.informativeText = "请填写 HTTPS 地址、模型名和密钥。仅本机可用 HTTP。"
                    continue
                }
                provider = next
            } else { return }
            item.button?.title = "KNOW-ALL · API"
            return
        }
    }

    // A separate non-activating panel keeps keyboard focus in the chat.
    private let quick = NSPanel(contentRect: NSMakeRect(0, 0, 294, 144),
        styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
    private let grip = ResizeGrip(frame: NSMakeRect(265,5,26,26))
    private var preferred = NSMakeSize(378,222)
    private var sampling = false
    private var available = NSRect.zero
    private let card = NSView(frame: NSMakeRect(0, 0, 294, 144))
    private let mark = NSImageView()
    private let glass = NSVisualEffectView()
    private let wordTrack = NSView(frame: NSMakeRect(9, 8, 97, 28))
    private let levelTrack = ReadingSlider(frame: NSMakeRect(111, 8, 152, 28))
    private let sources = NSButton()
    private var sourceURLs = [URL]()
    private let web = NSButton()
    private let selector = NSPopUpButton(frame: NSMakeRect(9, 109, 158, 32), pullsDown: false)
    private var detected: Field = .auto
    private var theme: Field { field == .auto ? detected : field }
    private var controlsHidden: Bool { pending.isEmpty }
    private var context = ""
    private var cursorPoint = NSPoint.zero
    private let spinner = NSProgressIndicator(frame: NSMakeRect(138, 63, 18, 18))
    private let close = NSButton()
    private let preview = ReadingView()
    private var definitions = [String:String]()
    private var reading: NSAttributedString?
    private var readingOrigin = NSPoint.zero
    private let translate = NSButton()
    private var generation = 0
    private var task: URLSessionDataTask?
    private var pending = ""
    private var mode: TranslationMode = .term
    private var field: Field = .auto
    private var level: Background = .beginner
    private var choices = [NSButton]()
    private var answers = SelectionAnswers()
    private var online = false
    private var answerKey: AnswerKey {
        AnswerKey(field: field, mode: mode, level: level, online: online)
    }
    private let scroll = NSScrollView(frame: NSMakeRect(9, 40, 276, 66))
    private var plainRetry = false
    private var anchor = NSPoint.zero
    private var chatPID: pid_t = 0
    private var windowNumber: CGWindowID = 0
    private var chatBounds = CGRect.zero
    private var watcher: Timer?

    // Core Graphics and accessibility use a top-left origin on the primary display.
    private func cocoa(_ frame: CGRect) -> CGRect {
        CGRect(x: frame.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - frame.maxY,
               width: frame.width, height: frame.height)
    }

    private func frontWindow() -> (CGWindowID, CGRect)? {
        guard inChat, let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID) as? [[String: Any]] else { return nil }
        for row in list {
            guard row[kCGWindowOwnerPID as String] as? Int32 == chatPID,
                  row[kCGWindowLayer as String] as? Int == 0,
                  let number = row[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = row[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frame.width >= 360, frame.height >= 260 else { continue }
            return (number, cocoa(frame))
        }
        return nil
    }

    private func matchesChat() -> Bool {
        if sampling { return true }
        guard let (number, frame) = frontWindow() else { return false }
        return number == windowNumber && frame == chatBounds
    }

    private func locate(_ element: AXUIElement) {
        var range: CFTypeRef?
        var bounds: CFTypeRef?
        var rect = CGRect.zero
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &range) == .success,
              let selected = range,
              AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString,
                                                         selected, &bounds) == .success,
              let value = bounds, CFGetTypeID(value) == AXValueGetTypeID(),
              AXValueGetValue(value as! AXValue, .cgRect, &rect), !rect.isEmpty else { return }
        let message = cocoa(rect)
        if chatBounds.contains(message) {
            anchor = NSPoint(x: message.minX, y: message.minY)
            selectionTop = message.maxY
        }
    }
    private var selectionTop: CGFloat = 0

    private func prepareQuick() {
        quick.minSize = NSMakeSize(294,144)
        quick.acceptsMouseMovedEvents = true
        quick.delegate = self
        quick.isOpaque = false
        quick.backgroundColor = .clear
        quick.hasShadow = true
        quick.isMovableByWindowBackground = true
        quick.contentView = card
        card.wantsLayer = true
        card.layer?.cornerRadius = 22
        card.layer?.borderWidth = 1
        card.layer?.borderColor = NSColor.white.withAlphaComponent(0.78).cgColor
        card.layer?.backgroundColor = NSColor.clear.cgColor
        card.layer?.masksToBounds = true

        // Native macOS vibrancy: blur the actual WeChat content behind the panel.
        glass.frame = card.bounds
        glass.autoresizingMask = [.width, .height]
        glass.material = .popover
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.isEmphasized = true
        glass.wantsLayer = true
        glass.layer?.cornerRadius = 22
        glass.layer?.masksToBounds = true
        var surface: NSView = glass
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let lens = NSGlassEffectView(frame: card.bounds)
            lens.cornerRadius = 22
            lens.autoresizingMask = [.width, .height]
            surface = lens
        }
        #endif
        card.addSubview(surface, positioned: .below, relativeTo: nil)
        let veil = NSView(frame: card.bounds)
        veil.autoresizingMask = [.width, .height]
        veil.wantsLayer = true
        let sheen = CAGradientLayer()
        sheen.frame = veil.bounds
        sheen.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        sheen.colors = [0.62, 0.12, 0.04, 0.31].map {
            NSColor.white.withAlphaComponent(CGFloat($0)).cgColor
        }
        sheen.locations = [0, 0.07, 0.88, 1]
        veil.layer?.addSublayer(sheen)
        card.addSubview(veil)
        levelTrack.onPosition = { [weak veil] t in
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            veil?.layer?.backgroundColor = NSColor(calibratedWhite: 0.99 - t*0.32, alpha: 0.14 + t*0.30).cgColor
            CATransaction.commit()
        }
        levelTrack.onPosition?(0)
        for track in [wordTrack, levelTrack] {
            track.wantsLayer = true
            track.layer?.cornerRadius = 9
            card.addSubview(track)
        }
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        card.addSubview(spinner)
        quick.isReleasedWhenClosed = false
        quick.hidesOnDeactivate = false
        quick.level = .floating
        quick.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        scroll.drawsBackground = false
        preview.drawsBackground = false
        scroll.hasVerticalScroller = true
        preview.frame = NSMakeRect(0, 0, 276, 66)
        preview.isEditable = false
        preview.isSelectable = true
        preview.delegate = self
        preview.isVerticallyResizable = true
        preview.autoresizingMask = [.width]
        preview.textContainer?.widthTracksTextView = true
        preview.textContainerInset = NSMakeSize(2, 7)
        preview.font = .systemFont(ofSize: 16)
        preview.textContainer?.lineFragmentPadding = 4
        scroll.autohidesScrollers = true
        scroll.documentView = preview
        quick.contentView?.addSubview(scroll)
        selector.addItems(withTitles: Field.allCases.map { $0.rawValue + "  ▾" })
        selector.isBordered = false
        (selector.cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
        selector.font = .systemFont(ofSize: 14, weight: .semibold)
        selector.target = self
        selector.action = #selector(selectField(_:))
        selector.setAccessibilityLabel("领域")
        mark.image = NSImage(contentsOfFile: "app/mark.svg")
        mark.imageScaling = .scaleProportionallyUpOrDown
        card.addSubview(mark)
        card.addSubview(selector)
        web.frame = NSMakeRect(169, 110, 84, 30)
        web.title = "联网搜索"
        web.toolTip = "选区发送给搜索接口，核实后再结合上下文解释，可能额外计费"
        web.bezelStyle = .rounded
        web.bezelColor = NSColor(calibratedWhite: 0.88, alpha: 0.72)
        web.contentTintColor = NSColor(calibratedWhite: 0.16, alpha: 0.92)
        web.controlSize = .small
        web.target = self
        web.action = #selector(lookupWeb)
        card.addSubview(web)
        sources.title = "来源 ▾"
        sources.isBordered = false
        sources.font = .systemFont(ofSize: 12)
        sources.target = self
        sources.action = #selector(showSources)
        card.addSubview(sources)
        levelTrack.setAccessibilityElement(true)
        levelTrack.setAccessibilityRole(.slider)
        levelTrack.setAccessibilityLabel("知识背景")
        levelTrack.changed = { [weak self] next in
            guard let self = self, self.level != next, !self.pending.isEmpty else { return }
            self.level = next
            self.refreshChoice()
        }
        for (index, label) in ["词义","整句"].enumerated() {
            let b = NSButton(title: label, target: self, action: #selector(choose(_:)))
            b.tag = 10 + index
            b.isBordered = false
            b.wantsLayer = true
            b.layer?.cornerRadius = 7
            b.frame = NSMakeRect(CGFloat(11 + index * 47), 10, 46, 24)
            choices.append(b)
            card.addSubview(b)
        }
        translate.frame = NSMakeRect(218, 56, 69, 32)
        translate.bezelStyle = .rounded
        translate.target = self
        translate.action = #selector(sendQuick)
        quick.contentView?.addSubview(translate)
        close.target = self
        close.action = #selector(closeResult)
        close.isBordered = false
        close.title = "×"
        close.font = .systemFont(ofSize: 21)
        close.frame = NSMakeRect(256, 109, 32, 32)
        close.setAccessibilityLabel("关闭")
        close.toolTip = "关闭"
        quick.contentView?.addSubview(close)
        card.addSubview(grip)
        grip.toolTip = "拖动调整大小，双击恢复"
        grip.changed = { [weak self] requested in
            guard let self = self, self.quick.isVisible else { return }
            let old = self.quick.frame
            let w = min(self.available.width, max(294, requested.width))
            let h = min(self.available.height, max(144, requested.height))
            let x = min(old.minX, self.available.maxX-w)
            let y = max(self.available.minY, old.maxY-h)
            self.preferred = NSMakeSize(w,h)
            self.quick.setFrame(NSMakeRect(x,y,w,h), display: true)
            self.layoutPopup()
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(switched(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
    }

    @objc private func switched(_ note: Notification) {
        if chatPID != 0 && !inChat { dismissQuick() }
    }

    private var inChat: Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == chatPID
    }

    @objc private func closeResult() {
        sampling = false
        generation += 1
        task?.cancel()
        task = nil
        pending = ""
        answers = SelectionAnswers()
        online = false
        levelTrack.cancelDrag()
        reading = nil
        definitions.removeAll()
        preview.string = ""
        spinner.stopAnimation(nil)
        quick.orderOut(nil)
        sourceURLs = []
        context = ""
        watcher?.invalidate()
        watcher = nil
        chatPID = 0
    }

    private func dismissQuick() { closeResult() }

    func windowDidResize(_ notification: Notification) {
        guard quick.isVisible else { return }
        layoutPopup()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard quick.isVisible, !available.isEmpty else { return }
        var f = quick.frame
        f.origin.x = max(available.minX, min(f.minX, available.maxX-f.width))
        f.origin.y = max(available.minY, min(f.minY, available.maxY-f.height))
        preferred = f.size
        quick.setFrame(f, display: true)
        layoutPopup()
    }

    private func layoutPopup() {
        let w = quick.frame.width, h = quick.frame.height
        let dy = h-144
        mark.frame = NSMakeRect(14,h-31,24,24)
        selector.frame = NSMakeRect(43,h-35,min(158,w-(sourceURLs.isEmpty ? 171 : 236)),32)
        close.frame.origin = NSPoint(x:w-38, y:h-35)
        sources.frame = NSMakeRect(w-190,h-34,62,30)
        web.frame.origin = NSPoint(x:w-125, y:h-34)
        levelTrack.frame.origin.x = 12
        levelTrack.frame.size.width = w - 44
        levelTrack.needsDisplay = true
        translate.frame.origin = NSPoint(x:w-76, y:56+floor(dy/2))
        spinner.frame.origin = NSPoint(x:floor(w/2)-9, y:floor(h/2)-9)
        scroll.frame = NSMakeRect(9,40,w-(translate.isHidden ? 18 : 88),h-78)
        preview.textContainerInset = NSMakeSize(2,3)
        preview.frame.size.width = scroll.contentSize.width
        if let container = preview.textContainer, let manager = preview.layoutManager {
            manager.ensureLayout(for: container)
            let height = ceil(manager.usedRect(for: container).height)
            preview.textContainerInset = NSMakeSize(2, max(3, floor((scroll.contentSize.height - height)/2)))
            preview.setFrameSize(NSMakeSize(scroll.contentSize.width, max(scroll.contentSize.height, height + 6)))
        }
        grip.frame.origin = NSMakePoint(w-29,5)
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard textView === preview, let original = reading, matchesChat() else { return true }
        if charIndex >= 0, charIndex < original.length, let token = original.attribute(.link, at: charIndex, effectiveRange: nil) as? String, token.hasPrefix("term:"), let meaning = definitions[String(token.dropFirst(5))] {
            readingOrigin = scroll.contentView.bounds.origin
            let detail = NSMutableAttributedString(string: "返回译文\n" + meaning,
                attributes: original.attributes(at: charIndex, effectiveRange: nil))
            let all = NSRange(location: 0, length: detail.length)
            detail.removeAttribute(.link, range: all)
            detail.removeAttribute(.underlineStyle, range: all)
            detail.addAttribute(.link, value: "back", range: NSRange(location: 0, length: 4))
            preview.textStorage?.setAttributedString(detail)
            layoutPopup()
            preview.scrollToBeginningOfDocument(nil)
        } else {
            preview.textStorage?.setAttributedString(original)
            layoutPopup()
            preview.scroll(readingOrigin)
        }
        return true
    }

    private func pop(_ title: String, _ body: String, button: String = "", links: [URL] = [], notes: [String:String] = [:]) {
        web.isEnabled = provider != nil
        let loading = body.isEmpty && !controlsHidden
        scroll.isHidden = loading
        let ink = styleChoices()
        if loading { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        let font = NSFont.systemFont(ofSize: body.count > 32 ? 15 : 16, weight: .medium)
        let display = NSMutableAttributedString(string: body, attributes: [
            .font: font, .foregroundColor: ink, .paragraphStyle: paragraph])
        reading = nil
        preview.linkTextAttributes = [.foregroundColor: ink, .underlineStyle: NSUnderlineStyle.single.rawValue,
                                      .cursor: NSCursor.pointingHand]
        definitions = notes
        if mode == .sentence && button.isEmpty && !controlsHidden {
            for term in notes.keys.sorted(by: { $0.count > $1.count }) where !term.isEmpty {
                var start = body.startIndex
                while let match = body.range(of: term, range: start..<body.endIndex) {
                    let range = NSRange(match, in: body)
                    if display.attribute(.link, at: range.location, effectiveRange: nil) == nil {
                        display.addAttribute(.link, value: "term:" + term, range: range)
                        reading = display
                    }
                    start = match.upperBound
                }
            }
        }
        preview.textStorage?.setAttributedString(display)
        sourceURLs = links
        sources.isHidden = links.isEmpty
        selector.frame.size.width = links.isEmpty ? 158 : 94
        translate.title = button
        translate.isHidden = button.isEmpty

        guard matchesChat(), let screen = NSScreen.screens.first(where: { $0.frame.contains(anchor) }) else {
            dismissQuick(); return
        }
        let area = screen.visibleFrame.intersection(chatBounds).insetBy(dx: 4, dy: 4)
        available = area
        let size = NSMakeSize(min(preferred.width,area.width), min(preferred.height,area.height))
        guard !area.isNull, size.width >= 294, size.height >= 144 else {
            dismissQuick(); return
        }
        quick.maxSize = area.size
        let below = anchor.y - size.height - 10
        let y = below >= area.minY ? below : selectionTop + 10
        if !quick.isVisible {
            let x = max(area.minX, min(anchor.x, area.maxX-size.width))
            let originY = max(area.minY, min(y, area.maxY-size.height))
            quick.setFrame(NSMakeRect(x,originY,size.width,size.height), display: false)
        }
        layoutPopup()
        preview.scrollToBeginningOfDocument(nil)
        quick.orderFrontRegardless()
    }

    @objc func selection() {
        guard !settingsOpen else { return }
        closeResult()
        watcher?.invalidate()
        anchor = NSEvent.mouseLocation
        cursorPoint = anchor
        guard let chat = NSWorkspace.shared.frontmostApplication,
              ["com.tencent.xinWeChat", "com.tencent.WeChat", "com.tencent.WeChatMac"].contains(chat.bundleIdentifier ?? "") else {
            dismissQuick(); return
        }
        chatPID = chat.processIdentifier

        guard let (number, frame) = frontWindow(), frame.contains(anchor) else { dismissQuick(); return }
        windowNumber = number
        chatBounds = frame
        selectionTop = anchor.y
        watcher = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if !self.matchesChat() { self.dismissQuick() }
        }
        guard AXIsProcessTrusted() else {
            pop("需要辅助功能权限", "请在系统设置 → 隐私与安全性 → 辅助功能中允许启动程序的终端或 KNOW-ALL。")
            return
        }
        let appElement = AXUIElementCreateApplication(chatPID)
        AXUIElementSetMessagingTimeout(appElement, 0.4)
        var focused: CFTypeRef?
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString,
                                         &focused) == .success,
           let element = focused, CFGetTypeID(element) == AXUIElementGetTypeID(),
           AXUIElementCopyAttributeValue(element as! AXUIElement, kAXSelectedTextAttribute as CFString,
                                         &value) == .success,
           let raw = value as? String, let text = Provider.readable(raw) {
            context = nearby(element as! AXUIElement, text)
            locate(element as! AXUIElement)
            accept(text)
        } else {
            copySelection(generation, attempts: 35)
        }
    }

    private func copySelection(_ id: Int, attempts: Int) {
        guard id == generation, matchesChat() else { return }
        // Wait for the shortcut modifiers to lift before posting a single Copy to WeChat.
        if !NSEvent.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty {
            guard attempts > 0 else { pop("请松开按键", "请轻按一次 ⇧⌘K 后松开。"); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                self.copySelection(id, attempts: attempts - 1)
            }
            return
        }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: false) else {
            pop("无法复制", "请重新选中消息后重试。"); return
        }
        let before = NSPasteboard.general.changeCount
        for event in [down, up] {
            event.flags = .maskCommand
            event.postToPid(chatPID)
        }
        readNewCopy(id, before: before, attempts: 20)
    }

    private func readNewCopy(_ id: Int, before: Int, attempts: Int) {
        guard generation == id, inChat else { return }
        let board = NSPasteboard.general
        if board.changeCount == before + 1, board.pasteboardItems?.count == 1,
           board.availableType(from: [.fileURL, .png, .tiff]) == nil,
           let raw = board.string(forType: .string), let text = Provider.readable(raw),
           board.changeCount == before + 1 {
            accept(text)
        } else if attempts > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                self.readNewCopy(id, before: before, attempts: attempts - 1)
            }
        } else {
            pop("未取得选区", "请确认微信允许复制这段文字。")
        }
    }

    private func nearby(_ node: AXUIElement, _ text: String) -> String {
        func attr(_ e: AXUIElement, _ name: String) -> AnyObject? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success else { return nil }
            return value
        }
        func content(_ e: AXUIElement) -> String? {
            guard let role = attr(e, "AXRole") as? String,
                  ["AXStaticText","AXTextArea","AXTextField","AXGroup","AXRow"].contains(role) else { return nil }
            return (attr(e, "AXValue") as? String) ?? (attr(e, "AXDescription") as? String)
        }
        AXUIElementSetMessagingTimeout(node, 0.08)
        guard let full = content(node), full.contains(text) else { return "" }
        var previous = "", next = ""
        // Only adjacent static text siblings of the matched message, never the chat list or input field.
        if attr(node, "AXRole") as? String == "AXStaticText",
           let parent = attr(node, "AXParent"), CFGetTypeID(parent) == AXUIElementGetTypeID() {
            let group = parent as! AXUIElement
            if let role = attr(group, "AXRole") as? String,
               ["AXList","AXScrollArea","AXTable"].contains(role),
               let items = attr(group, "AXVisibleChildren") as? [AXUIElement],
               let i = items.firstIndex(where: { CFEqual($0, node) }) {
                func neighbor(_ index: Int) -> String {
                    guard items.indices.contains(index),
                          attr(items[index], "AXRole") as? String == "AXStaticText" else { return "" }
                    return content(items[index]) ?? ""
                }
                previous = neighbor(i-1)
                next = neighbor(i+1)
            }
        }
        return Provider.surrounding(text, in: full, previous: previous, next: next)
    }

    private func accept(_ text: String) {
        guard matchesChat() else { return }
        plainRetry = false
        pending = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pending.isEmpty, pending.unicodeScalars.count <= 4000 else {
            pending = ""
            pop("请重新选句", "选区为空或超出 4000 字。")
            return
        }
        if context.isEmpty {
            var hit: AXUIElement?
            let app = AXUIElementCreateApplication(chatPID)
            let y = (NSScreen.screens.first?.frame.maxY ?? 0) - cursorPoint.y
            if AXUIElementCopyElementAtPosition(app, Float(cursorPoint.x), Float(y), &hit) == .success,
               let node = hit { context = nearby(node, pending) }
        }
        detected = .auto
        mode = TranslationMode.infer(pending)
        sendQuick()
    }

    @objc private func selectField(_ sender: NSPopUpButton) {
        guard Field.allCases.indices.contains(sender.indexOfSelectedItem) else { return }
        let next = Field.allCases[sender.indexOfSelectedItem]
        guard field != next else { syncDomain(); return }
        field = next
        refreshChoice()
    }

    @objc private func choose(_ button: NSButton) {
        let next: TranslationMode = button.tag == 10 ? .term : .sentence
        guard next != mode else { return }
        mode = next
        refreshChoice()
    }

    private func show(_ saved: SavedAnswer) {
        detected = saved.detected
        pop("", saved.explanation.text, links: saved.links, notes: saved.explanation.notes)
    }

    private func refreshChoice() {
        if sampling { sampleText(); return }
        plainRetry = false
        generation += 1
        let ticket = generation
        task?.cancel()
        task = nil
        if let saved = answers[answerKey] {
            show(saved)
            return
        }
        pop("", "")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self = self, self.generation == ticket else { return }
            self.sendQuick()
        }
    }

    private func syncDomain() {
        // The displayed item follows the result. Only user actions change the automatic/manual preference.
        guard let index = Field.allCases.firstIndex(of: theme) else { return }
        selector.selectItem(at: index)
        selector.synchronizeTitleAndSelectedItem()
        for (i, option) in Field.allCases.enumerated() {
            let suffix = i == index && theme != .auto ? (field == .auto ? " · 自动" : " · 手动") : ""
            selector.item(at: i)?.title = option.rawValue + suffix + "  ▾"
        }
        selector.synchronizeTitleAndSelectedItem()
        selector.toolTip = field == .auto ? "当前领域由选区和上下文自动识别；点此可手动指定" : "当前为手动领域；选择“自动”可恢复自动识别"
    }

    private func styleChoices() -> NSColor {
        // KNOW-ALL uses one universal grayscale glass material in every domain.
        // Domain detection changes the label only; it never recolors the popup.
        let ink = NSColor(calibratedWhite: 0.10, alpha: 0.94)
        let mutedInk = NSColor(calibratedWhite: 0.28, alpha: 0.82)
        let softGlass = NSColor.white.withAlphaComponent(0.34)
        let selectedGlass = NSColor(calibratedWhite: 0.86, alpha: 0.72)

        quick.appearance = NSAppearance(named: .aqua)
        card.layer?.backgroundColor = NSColor.clear.cgColor
        card.layer?.borderColor = NSColor.white.withAlphaComponent(0.82).cgColor
        card.layer?.borderWidth = 1.0

        for track in [wordTrack, levelTrack] {
            track.isHidden = controlsHidden || track === wordTrack
            track.layer?.backgroundColor = softGlass.cgColor
            track.layer?.borderWidth = 0.7
            track.layer?.borderColor = NSColor.white.withAlphaComponent(0.46).cgColor
        }

        levelTrack.ink = mutedInk
        levelTrack.accent = NSColor(calibratedWhite: 0.63, alpha: 0.96)
        levelTrack.needsDisplay = true
        levelTrack.setAccessibilityValue(level.rawValue)

        web.title = online ? "返回普通" : "联网搜索"
        web.toolTip = online ? "查看普通解释" : "联网核实后结合上下文解释，可能额外计费"
        web.isHidden = controlsHidden || sampling
        web.isEnabled = !sampling && provider != nil
        web.bezelColor = selectedGlass
        web.contentTintColor = ink

        selector.isHidden = controlsHidden || sampling
        selector.contentTintColor = ink
        syncDomain()

        preview.textColor = ink
        preview.selectedTextAttributes = [
            .backgroundColor: NSColor(calibratedWhite: 0.80, alpha: 0.78),
            .foregroundColor: ink
        ]
        for b in choices {
            let on = b.tag == (mode == .term ? 10 : 11)
            b.isHidden = true
            b.setAccessibilityValue(on ? "已选" : "未选")
            b.layer?.backgroundColor = (on ? selectedGlass : NSColor.clear).cgColor
            b.layer?.borderWidth = on ? 0.7 : 0
            b.layer?.borderColor = NSColor.white.withAlphaComponent(0.60).cgColor
            b.attributedTitle = NSAttributedString(string: b.title, attributes: [
                .foregroundColor: on ? ink : mutedInk,
                .font: NSFont.systemFont(ofSize: 12, weight: on ? .semibold : .medium)
            ])
        }
        close.contentTintColor = mutedInk
        return ink
    }

    @objc private func showSources() {
        let menu = NSMenu()
        for (i, url) in sourceURLs.enumerated() {
            let item = menu.addItem(withTitle: "\(i+1). " + (url.host ?? "网页"), action: #selector(openSource(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = url
        }
        menu.popUp(positioning: nil, at: .zero, in: sources)
    }

    @objc private func openSource(_ item: NSMenuItem) {
        if let url = item.representedObject as? URL { NSWorkspace.shared.open(url) }
    }

    @objc private func lookupWeb() {
        online.toggle()
        refreshChoice()
    }

    private func search() {
        guard matchesChat(), let api = provider, !pending.isEmpty,
              let request = try? api.webRequest(pending, field: theme, level: level, mode: mode) else { return }
        generation += 1
        let ticket = generation
        task?.cancel()
        pop("", "")
        let searchStarted = Date()
        task = session.dataTask(with: request) { data, response, error in
            let searchStatus = (response as? HTTPURLResponse)?.statusCode ?? 0
            print("[KNOW-ALL] Web search response HTTP=\(searchStatus), elapsed=\(String(format: "%.2f", Date().timeIntervalSince(searchStarted)))s")
            DispatchQueue.main.async {
                guard self.generation == ticket, self.matchesChat() else { return }
                self.task = nil
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if error == nil, (200..<300).contains(code), let bytes = data, let answer = WebAnswer.parse(bytes) {
                    self.explain(evidence: answer)
                    return
                }
                let reason: String
                switch code {
                case 200..<300: reason = "未获得可核实的网页来源。"
                case 400, 404, 405, 422: reason = "接口或模型可能不支持联网搜索。"
                case 401, 403, 429: reason = Provider.display(data, status: code)
                default: reason = "联网搜索失败，请稍后重试。"
                }
                self.pop("", reason, button: "重试")
            }
        }
        task?.resume()
    }

    @objc private func sendQuick() {
        guard provider != nil else {
            pop("", "请从菜单栏 KNOW-ALL 打开 API 设置，填写地址和 Key。")
            return
        }
        if let saved = answers[answerKey] { show(saved); return }
        if online { search() } else { explain(evidence: nil) }
    }

    private func explain(evidence: WebAnswer?, correction: String = "") {
        guard matchesChat(), let api = provider, !pending.isEmpty else { return }
        generation += 1
        task?.cancel()
        let id = generation
        let key = answerKey
        guard let call = try? api.request(pending, mode: mode, plain: plainRetry, field: field,
                level: level, context: context, correction: correction,
                evidence: evidence?.text ?? "",
                previousLevel: answers[key.otherLevel]?.explanation.text ?? "") else {
            pop("", "未读到有效文字，请重新选句。")
            return
        }
        pop("", "")

        print("[KNOW-ALL] Model request: \(api.model), task=\(mode == .term ? "word" : "sentence"), field=\(theme.rawValue), level=\(level.rawValue)")
        let modelStarted = Date()
        task = session.dataTask(with: call) { bytes, response, error in
            let modelStatus = (response as? HTTPURLResponse)?.statusCode ?? 0
            print("[KNOW-ALL] Model response HTTP=\(modelStatus), elapsed=\(String(format: "%.2f", Date().timeIntervalSince(modelStarted)))s")
            DispatchQueue.main.async {
                guard id == self.generation, self.matchesChat() else { return }
                self.task = nil
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                let raw = error == nil ? Provider.display(bytes, status: status) : "请求超时或连接失败。"
                guard error == nil, (200..<300).contains(status), raw != Provider.invalidReply else {
                    self.pop("", raw, button: "重试")
                    return
                }
                let answer = Explanation.parse(raw)
                let issue = answer?.problem(source: self.pending, mode: self.mode, level: self.level)
                if let value = answer, issue == nil {
                    let saved = SavedAnswer(explanation: value, links: evidence?.links ?? [],
                                            detected: value.domain == .auto ? self.detected : value.domain)
                    let first = self.answers.remember(saved, for: key)
                    self.show(first)
                    return
                }
                if correction.isEmpty {
                    let reason = issue ?? "上一次没有可读的答案，请按要求返回完整内容。"
                    let draft = String((answer?.text ?? "").prefix(400))
                    self.explain(evidence: evidence, correction: reason + "\n上次回答（仅供检查）\n" + draft)
                    return
                }
                self.plainRetry = answer == nil || Provider.asksForSource(answer?.text ?? "")
                self.pop("", "没能解释清楚，请重试。", button: "重试")
            }
        }
        task?.resume()
    }
    var handler: EventHandlerRef?
    private func sampleText() {
        mode = .term
        let short = "两块布在店里颜色一样，到日光下却不一样。换了光源，色差就显出来了。"
        let long = "两种材料的光谱反射率不同，在一种光源下产生相同的三刺激值，换光源后便不再匹配。"
        pop("", "同色异谱  ·  " + (level == .beginner ? short : long))
    }

    @objc private func sampleGlass() {
        closeResult()
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) else { return }
        sampling = true
        chatBounds = screen.visibleFrame
        anchor = NSPoint(x: chatBounds.midX - preferred.width/2, y: chatBounds.midY + preferred.height/2)
        pending = "同色异谱"
        sampleText()
        web.isHidden = true
        selector.isHidden = true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        prepareQuick()
        item.button?.title = "know-all"
        let menu = NSMenu()
        menu.addItem(withTitle: "预览玻璃弹窗", action: #selector(sampleGlass), keyEquivalent: "").target = self
        menu.addItem(withTitle: "API 设置…", action: #selector(settings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, pointer in
            guard let pointer = pointer else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<Note>.fromOpaque(pointer).takeUnretainedValue()
            var key = EventHotKeyID(signature: 0, id: 0)
            guard let event = event, GetEventParameter(event, EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID), nil, numericCast(MemoryLayout<EventHotKeyID>.size),
                nil, &key) == noErr, key.signature == 0x4B4E4F57 else { return OSStatus(eventNotHandledErr) }
            owner.selection()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        let selectionID = EventHotKeyID(signature: 0x4B4E4F57, id: 2)
        if status == noErr && RegisterEventHotKey(UInt32(kVK_ANSI_K), UInt32(cmdKey | shiftKey),
            selectionID, GetApplicationEventTarget(), 0, &selecting) == noErr {
            print("微信选句翻译已就绪：⇧⌘K")
        } else {
            print("⇧⌘K 注册失败，请检查快捷键冲突。")
        }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
               let key = event.charactersIgnoringModifiers,
               let action = ["v":"paste:", "c":"copy:", "a":"selectAll:", "x":"cut:"][key],
               NSApp.sendAction(NSSelectorFromString(action), to: nil, from: nil) { return nil }
            return event
        }
        DispatchQueue.main.async {
            if CommandLine.arguments.contains("--glass") { self.sampleGlass() }
            else { self.settings() }
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let note = Note()
app.delegate = note
app.run()

