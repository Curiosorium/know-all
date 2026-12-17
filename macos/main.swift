import AppKit
import Carbon
import ApplicationServices

final class Note: NSObject, NSApplicationDelegate {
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
        box.informativeText = "兼容 Chat Completions。仅填写可信服务的地址。密钥仅本次有效。微信按 ⇧⌘K 将选区发给该服务，读不到选区时会复制并直接发送，可能包含整条消息。"
        let form = NSView(frame: NSMakeRect(0, 0, 404, 78))
        let address = NSTextField(string: provider?.endpoint.absoluteString ?? "https://api.openai.com/v1")
        let secret = NSSecureTextField(frame: .zero)
        secret.placeholderString = "API Key"
        let fields: [NSTextField] = [address, secret]
        for (i, field) in fields.enumerated() {
            let y = CGFloat(44 - 40*i)
            let label = NSTextField(labelWithString: ["API URL","Key"][i])
            label.frame = NSMakeRect(0,y,76,22)
            field.frame = NSMakeRect(80,y,308,26)
            form.addSubview(label)
            form.addSubview(field)
        }
        address.nextKeyView = secret
        box.accessoryView = form
        box.window.initialFirstResponder = secret
        box.addButton(withTitle: "启用 API")
        box.addButton(withTitle: "取消")
        while true {
            let action = box.runModal()
            if action == .alertFirstButtonReturn {
                guard let next = Provider(address.stringValue, secret.stringValue, ProcessInfo.processInfo.environment["KNOW_ALL_MODEL"] ?? "gpt-4o-mini") else {
                    box.informativeText = "请填写 HTTPS 地址、密钥。仅本机可用 HTTP。"
                    continue
                }
                provider = next
            } else { return }
            item.button?.title = "KNOW-ALL · API"
            return
        }
    }

    // A separate non-activating panel keeps keyboard focus in the chat.
    private let quick = NSPanel(contentRect: NSMakeRect(0, 0, 360, 188),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let card = NSView(frame: NSMakeRect(0, 0, 360, 188))
    private let wordTrack = NSView(frame: NSMakeRect(12, 11, 121, 30))
    private let levelTrack = NSView(frame: NSMakeRect(144, 11, 204, 30))
    private let accent = NSView(frame: NSMakeRect(18, 142, 45, 3))
    private let spinner = NSProgressIndicator(frame: NSMakeRect(171, 85, 18, 18))
    private let close = NSButton()
    private let preview = NSTextView()
    private let translate = NSButton()
    private var generation = 0
    private var task: URLSessionDataTask?
    private var pending = ""
    private var mode: TranslationMode = .term
    private var field: Field = .auto
    private var level: Background = .beginner
    private var choices = [NSButton]()
    private let scroll = NSScrollView(frame: NSMakeRect(13, 49, 334, 89))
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
        quick.isOpaque = false
        quick.backgroundColor = .clear
        quick.hasShadow = true
        quick.contentView = card
        card.wantsLayer = true
        card.layer?.cornerRadius = 17
        card.layer?.borderWidth = 1
        card.layer?.masksToBounds = true
        for track in [wordTrack, levelTrack, accent] {
            track.wantsLayer = true
            track.layer?.cornerRadius = track === accent ? 1.5 : 9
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
        preview.frame = NSMakeRect(0, 0, 320, 89)
        preview.isEditable = false
        preview.isVerticallyResizable = true
        preview.autoresizingMask = [.width]
        preview.textContainer?.widthTracksTextView = true
        preview.textContainerInset = NSMakeSize(2, 7)
        preview.font = .systemFont(ofSize: 16)
        preview.textContainer?.lineFragmentPadding = 4
        scroll.autohidesScrollers = true
        scroll.documentView = preview
        quick.contentView?.addSubview(scroll)
        let rows = [Field.allCases.map { $0.rawValue }, ["词义","整句"], Background.allCases.map { $0.rawValue }]
        for (row, labels) in rows.enumerated() {
            for (index, label) in labels.enumerated() {
                let b = NSButton(title: label, target: self, action: #selector(choose(_:)))
                b.tag = row * 10 + index
                b.isBordered = false
                b.wantsLayer = true
                b.layer?.cornerRadius = 7
                let x = [10,14,146][row] + index * [60,59,67][row]
                b.frame = NSMakeRect(CGFloat(x), row == 0 ? 146 : 13, CGFloat([60,58,66][row]), row == 0 ? 36 : 26)
                choices.append(b)
                quick.contentView?.addSubview(b)
            }
        }
        translate.frame = NSMakeRect(276, 75, 70, 32)
        translate.bezelStyle = .rounded
        translate.target = self
        translate.action = #selector(sendQuick)
        quick.contentView?.addSubview(translate)
        close.target = self
        close.action = #selector(dismissQuick)
        close.isBordered = false
        close.title = "×"
        close.font = .systemFont(ofSize: 21)
        close.frame = NSMakeRect(316, 148, 32, 32)
        close.setAccessibilityLabel("关闭")
        close.toolTip = "关闭"
        quick.contentView?.addSubview(close)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(switched(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
    }

    @objc private func switched(_ note: Notification) {
        if chatPID != 0 && !inChat { dismissQuick() }
    }

    private var inChat: Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == chatPID
    }

    @objc private func dismissQuick() {
        generation += 1
        task?.cancel()
        task = nil
        pending = ""
        watcher?.invalidate()
        watcher = nil
        chatPID = 0
        preview.string = ""
        spinner.stopAnimation(nil)
        quick.orderOut(nil)
    }

    private func pop(_ title: String, _ body: String, button: String = "") {
        let loading = body.isEmpty && !pending.isEmpty
        scroll.isHidden = loading
        scroll.frame.size.width = button.isEmpty ? 334 : 259
        preview.frame.size.width = scroll.contentSize.width
        let ink = styleChoices()
        if loading { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        let font = NSFont.systemFont(ofSize: body.count > 48 ? 15 : 17, weight: .medium)
        preview.textStorage?.setAttributedString(NSAttributedString(string: body, attributes: [
            .font: font, .foregroundColor: ink, .paragraphStyle: paragraph]))
        if let container = preview.textContainer, let manager = preview.layoutManager {
            manager.ensureLayout(for: container)
            let height = ceil(manager.usedRect(for: container).height)
            preview.textContainerInset = NSMakeSize(2, max(3, floor((scroll.contentSize.height - height)/2)))
            preview.setFrameSize(NSMakeSize(scroll.contentSize.width, max(scroll.contentSize.height, height + 6)))
        }
        preview.scrollToBeginningOfDocument(nil)
        translate.title = button
        translate.isHidden = button.isEmpty

        guard matchesChat(), let screen = NSScreen.screens.first(where: { $0.frame.contains(anchor) }) else {
            dismissQuick(); return
        }
        let area = screen.visibleFrame.intersection(chatBounds).insetBy(dx: 4, dy: 4)
        let size = quick.frame.size
        guard area.width >= size.width, area.height >= size.height else {
            dismissQuick(); return
        }
        let below = anchor.y - size.height - 10
        let y = below >= area.minY ? below : selectionTop + 10
        quick.setFrameOrigin(NSPoint(x: max(area.minX, min(anchor.x, area.maxX - size.width)),
                                     y: max(area.minY, min(y, area.maxY - size.height))))
        quick.orderFrontRegardless()
    }

    @objc func selection() {
        guard !settingsOpen else { return }
        dismissQuick()
        anchor = NSEvent.mouseLocation
        guard let chat = NSWorkspace.shared.frontmostApplication,
              ["com.tencent.xinWeChat", "com.tencent.WeChat", "com.tencent.WeChatMac"].contains(chat.bundleIdentifier ?? "") else {
            return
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
        guard provider != nil else {
            pop("尚未连接 API", "请从菜单栏 KNOW-ALL → API 设置填写地址和 Key，点「启用 API」。")
            return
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

    private func accept(_ text: String) {
        guard matchesChat() else { return }
        plainRetry = false
        pending = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pending.isEmpty, pending.unicodeScalars.count <= 4000 else {
            pending = ""
            pop("请重新选句", "选区为空或超出 4000 字。")
            return
        }
        mode = TranslationMode.infer(pending)
        sendQuick()
    }

    @objc private func choose(_ button: NSButton) {
        if activeTags.contains(button.tag) { return }
        let n = button.tag % 10
        switch button.tag / 10 {
        case 0: field = Field.allCases[n]
        case 1: mode = n == 0 ? .term : .sentence
        default: level = Background.allCases[n]
        }
        plainRetry = false
        generation += 1
        let ticket = generation
        task?.cancel()
        pop("", "")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self = self, self.generation == ticket else { return }
            self.sendQuick()
        }
    }

    private var activeTags: [Int] {
        [Field.allCases.firstIndex(of: field)!, mode == .term ? 10 : 11,
                      20 + Background.allCases.firstIndex(of: level)!]
    }

    private func styleChoices() -> NSColor {
        let colors: [Int]
        switch field {
        case .auto: colors = [0xF4F4FA,0xDEDDF7,0x5942C8,0x222037]
        case .science: colors = [0xE7F4FF,0x98D6FF,0x184FBF,0x102B51]
        case .business: colors = [0xFFF3DA,0xFFC614,0xC53C17,0x401E19]
        case .design: colors = [0xF5FFE9,0x70E8B6,0x056A41,0x102F29]
        case .anime: colors = [0x17133F,0x41329D,0x24D9FA,0xF6F3FF]
        }
        let palette = colors.map { v in
            NSColor(calibratedRed: CGFloat(v >> 16)/255, green: CGFloat((v >> 8) & 255)/255,
                    blue: CGFloat(v & 255)/255, alpha: 1)
        }
        quick.appearance = NSAppearance(named: field == .anime ? .darkAqua : .aqua)
        card.layer?.backgroundColor = palette[0].cgColor
        card.layer?.borderColor = palette[2].withAlphaComponent(0.36).cgColor
        for track in [wordTrack, levelTrack] {
            track.isHidden = pending.isEmpty
            track.layer?.backgroundColor = palette[3].withAlphaComponent(0.07).cgColor
        }
        accent.isHidden = pending.isEmpty
        accent.frame.origin.x = CGFloat(18 + 60 * activeTags[0])
        accent.layer?.backgroundColor = palette[2].cgColor
        preview.textColor = palette[3]
        preview.selectedTextAttributes = [.backgroundColor: palette[1], .foregroundColor: palette[3]]
        for b in choices {
            let on = activeTags.contains(b.tag)
            b.isHidden = pending.isEmpty
            let tab = b.tag < 10
            b.setAccessibilityValue(on ? "已选" : "未选")
            b.layer?.backgroundColor = (on && !tab ? palette[1] : NSColor.clear).cgColor
            let ink = tab && on ? palette[2] : palette[3]
            b.attributedTitle = NSAttributedString(string: b.title, attributes: [
                .foregroundColor: ink.withAlphaComponent(on ? 1 : 0.78),
                .font: NSFont.systemFont(ofSize: tab ? 14 : 12, weight: on ? .bold : .regular)])
        }
        return palette[3]
    }

    @objc private func sendQuick() {
        guard matchesChat(), let api = provider, !pending.isEmpty else { return }
        generation += 1
        task?.cancel()
        let id = generation
        guard let call = try? api.request(pending, mode: mode, plain: plainRetry, field: field, level: level) else {
            pop("请求失败", "未读到有效文字，请重新选句。"); return
        }
        pop("", "")
        task = session.dataTask(with: call) { bytes, response, error in
            DispatchQueue.main.async {
                guard id == self.generation, self.inChat else { return }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                let message = error == nil ? Provider.display(bytes, status: status) : "请求超时或连接失败。"
                if Provider.asksForSource(message) && message != self.pending {
                    self.plainRetry = true
                    self.pop("", "未取得有效结果。", button: "重试")
                } else {
                    self.pop("", message, button: (200..<300).contains(status) && error == nil ? "" : "重试")
                }

                self.preview.scrollToBeginningOfDocument(nil)
            }
        }
        task?.resume()
    }
    var handler: EventHandlerRef?
    func applicationDidFinishLaunching(_ notification: Notification) {
        prepareQuick()
        item.button?.title = "know-all"
        let menu = NSMenu()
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
        DispatchQueue.main.async { self.settings() }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let note = Note()
app.delegate = note
app.run()
