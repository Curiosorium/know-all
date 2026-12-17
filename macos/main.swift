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
        box.informativeText = "兼容 Chat Completions。仅填写可信服务的地址。密钥仅本次有效。微信按 ⇧⌘K 将选区发给该服务，复制回退会先确认。"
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
    private let quick = NSPanel(contentRect: NSMakeRect(0, 0, 360, 210),
        styleMask: [.titled, .nonactivatingPanel, .utilityWindow], backing: .buffered, defer: false)
    private let preview = NSTextView()
    private let translate = NSButton()
    private var generation = 0
    private var task: URLSessionDataTask?
    private var pending = ""
    private var mode: TranslationMode = .term
    private let switchMode = NSButton()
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
        quick.titleVisibility = .hidden
        quick.titlebarAppearsTransparent = true
        quick.isReleasedWhenClosed = false
        quick.hidesOnDeactivate = false
        quick.level = .floating
        quick.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let scroll = NSScrollView(frame: NSMakeRect(12, 50, 336, 148))
        scroll.hasVerticalScroller = true
        preview.frame = NSMakeRect(0, 0, 320, 148)
        preview.isEditable = false
        preview.isVerticallyResizable = true
        preview.autoresizingMask = [.width]
        preview.textContainer?.widthTracksTextView = true
        preview.textContainerInset = NSMakeSize(9, 9)
        preview.font = .systemFont(ofSize: 16)
        scroll.documentView = preview
        quick.contentView?.addSubview(scroll)
        translate.frame = NSMakeRect(9, 9, 116, 32)
        translate.bezelStyle = .rounded
        translate.target = self
        translate.action = #selector(sendQuick)
        quick.contentView?.addSubview(translate)
        switchMode.frame = NSMakeRect(126, 9, 123, 32)
        switchMode.bezelStyle = .rounded
        switchMode.target = self
        switchMode.action = #selector(toggleMode)
        quick.contentView?.addSubview(switchMode)
        let close = NSButton(title: "关闭", target: self, action: #selector(dismissQuick))
        close.frame = NSMakeRect(254, 9, 96, 32)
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
        quick.orderOut(nil)
    }

    private func pop(_ title: String, _ body: String, button: String = "") {
        switchMode.isHidden = true
        quick.title = ""
        preview.string = body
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
            accept(text, verified: true)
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
        if board.changeCount != before, let raw = board.string(forType: .string), let text = Provider.readable(raw) {
            accept(text, verified: false)
        } else if attempts > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                self.readNewCopy(id, before: before, attempts: attempts - 1)
            }
        } else {
            pop("未取得选区", "请确认微信允许复制这段文字。")
        }
    }

    private func accept(_ text: String, verified: Bool) {
        guard matchesChat() else { return }
        plainRetry = false
        pending = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pending.isEmpty, pending.unicodeScalars.count <= 4000 else {
            pending = ""
            pop("请重新选句", "选区为空或超出 4000 字。")
            return
        }
        mode = TranslationMode.infer(pending)
        if verified {
            sendQuick()
        } else {
            pop("", pending, button: mode == .term ? "发送并查词" : "发送并改写")
        }
    }

    private func offerSwitch() {
        switchMode.title = mode == .term ? "改写整句" : "查词义"
        switchMode.isHidden = false
    }

    @objc private func toggleMode() {
        mode = mode == .term ? .sentence : .term
        plainRetry = false
        sendQuick()
    }


    @objc private func sendQuick() {
        guard matchesChat(), let api = provider, !pending.isEmpty else { return }
        generation += 1
        let id = generation
        guard let call = try? api.request(pending, mode: mode, plain: plainRetry) else {
            pop("请求失败", "未读到有效文字，请重新选句。"); return
        }
        pop("", "…")
        task = session.dataTask(with: call) { bytes, response, error in
            DispatchQueue.main.async {
                guard id == self.generation, self.inChat else { return }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                let message = error == nil ? Provider.display(bytes, status: status) : "请求超时或连接失败。"
                if Provider.asksForSource(message) && message != self.pending {
                    self.plainRetry = true
                    self.pop("", "未取得有效结果。", button: "兼容重试")
                } else {
                    self.pop("", message, button: "重试")
                }
                self.offerSwitch()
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
