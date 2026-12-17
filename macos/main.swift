import AppKit
import Carbon
import ApplicationServices

final class Note: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextViewDelegate {
    let panel = NSPanel(contentRect: NSMakeRect(0, 0, 416, 400),
                        styleMask: [.titled, .closable, .utilityWindow],
                        backing: .buffered, defer: false)
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let domain = NSPopUpButton(frame: .zero, pullsDown: false)
    let reader = NSPopUpButton(frame: .zero, pullsDown: false)
    let source = NSTextView()
    let result = NSTextView()
    let defaults = UserDefaults.standard
    var provider: Provider?
    var selecting: EventHotKeyRef?
    var settingsOpen = false
    let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    var cloud: Bool { provider != nil }
    let examples = offlineRows.map { $0[0] + "。" }

    @objc func settings() {
        guard !settingsOpen else { return }
        dismissQuick()
        settingsOpen = true
        defer { settingsOpen = false }
        NSApp.activate(ignoringOtherApps: true)
        let box = NSAlert()
        box.messageText = "KNOW-ALL · API 设置"
        box.informativeText = "兼容 Chat Completions。仅填写可信服务的地址。密钥仅本次有效，发送前可检查原文。"
        let form = NSView(frame: NSMakeRect(0, 0, 404, 158))
        let address = NSTextField(string: provider?.endpoint.absoluteString ?? "https://api.openai.com/v1")
        let secret = NSSecureTextField(frame: .zero)
        secret.placeholderString = "API Key"
        let model = NSTextField(string: provider?.model ?? "gpt-4o-mini")
        let fields: [NSTextField] = [address, secret, model]
        for (i, field) in fields.enumerated() {
            let y = CGFloat(124 - 40*i)
            let label = NSTextField(labelWithString: ["API URL","Key","模型"][i])
            label.frame = NSMakeRect(0,y,76,22)
            field.frame = NSMakeRect(80,y,308,26)
            form.addSubview(label)
            form.addSubview(field)
        }
        let auto = NSButton(checkboxWithTitle: "⇧⌘K 直接发送微信选区并翻译（复制时仍确认）", target: nil, action: nil)
        auto.frame = NSMakeRect(0, 1, 404, 30)
        form.addSubview(auto)
        address.nextKeyView = secret
        secret.nextKeyView = model
        box.accessoryView = form
        box.window.initialFirstResponder = secret
        box.addButton(withTitle: "启用 API")
        box.addButton(withTitle: "取消")
        box.addButton(withTitle: "切换离线")
        while true {
            let action = box.runModal()
            if action == .alertThirdButtonReturn {
                provider = nil
            } else if action == .alertFirstButtonReturn {
                guard let next = Provider(address.stringValue, secret.stringValue, model.stringValue) else {
                    box.informativeText = "请填写 HTTPS 地址、密钥和模型名。仅本机可用 HTTP。"
                    continue
                }
                provider = next
            } else { return }
            reset()
            direct = provider != nil && auto.state == .on
            panel.title = cloud ? "KNOW-ALL · API" : "KNOW-ALL · 离线示例"
            item.button?.title = cloud ? "KNOW-ALL · API" : "KNOW-ALL"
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
    private var anchor = NSPoint.zero
    private var chatPID: pid_t = 0
    private var direct = false

    private func prepareQuick() {
        quick.title = "KNOW-ALL"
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
        translate.frame = NSMakeRect(9, 9, 181, 32)
        translate.bezelStyle = .rounded
        translate.target = self
        translate.action = #selector(sendQuick)
        quick.contentView?.addSubview(translate)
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
        chatPID = 0
        preview.string = ""
        quick.orderOut(nil)
    }

    private func pop(_ title: String, _ body: String, button: String = "") {
        quick.title = "KNOW-ALL · " + title
        preview.string = body
        preview.scrollToBeginningOfDocument(nil)
        translate.title = button
        translate.isHidden = button.isEmpty
        if let area = NSScreen.screens.first(where: { $0.frame.contains(anchor) })?.visibleFrame {
            let size = quick.frame.size
            let below = anchor.y - size.height - 14
            let y = below < area.minY ? anchor.y + 14 : below
            quick.setFrameOrigin(NSPoint(x: max(area.minX, min(anchor.x + 12, area.maxX - size.width)),
                                         y: max(area.minY, min(y, area.maxY - size.height))))
        }
        quick.orderFrontRegardless()
    }

    @objc func selection() {
        guard !settingsOpen else { return }
        dismissQuick()
        anchor = NSEvent.mouseLocation
        guard let chat = NSWorkspace.shared.frontmostApplication,
              ["com.tencent.xinWeChat", "com.tencent.WeChat", "com.tencent.WeChatMac"].contains(chat.bundleIdentifier ?? "") else {
            pop("微信选句", "请在 Mac 微信里选句，再按 ⇧⌘K。当前应用：\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "未知")。")
            return
        }
        chatPID = chat.processIdentifier
        guard provider != nil else {
            pop("尚未连接 API", "请从菜单栏 KNOW-ALL → API 设置填写地址、Key 和模型，点「启用 API」。")
            return
        }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else {
            pop("需要辅助功能权限", "请在系统设置 → 隐私与安全性 → 辅助功能中允许启动程序的终端或 KNOW-ALL。也可以复制后按 ⇧⌘J。")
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
           let text = value as? String, !text.isEmpty {
            accept(text, verified: true)
        } else {
            copySelection(generation, attempts: 35)
        }
    }

    private func copySelection(_ id: Int, attempts: Int) {
        guard id == generation, inChat else { return }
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
            pop("无法复制", "请手动复制后按 ⇧⌘J。"); return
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
        if board.changeCount != before, let text = board.string(forType: .string), !text.isEmpty {
            accept(text, verified: false)
        } else if attempts > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                self.readNewCopy(id, before: before, attempts: attempts - 1)
            }
        } else {
            pop("未取得选区", "请确认微信允许复制这段文字，或右键复制消息后按 ⇧⌘J。")
        }
    }

    private func accept(_ text: String, verified: Bool) {
        guard inChat else { return }
        pending = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pending.isEmpty, pending.unicodeScalars.count <= 4000 else {
            pending = ""
            pop("请重新选句", "选区为空或超出 4000 字。")
            return
        }
        if verified && direct {
            sendQuick()
        } else {
            let host = provider?.endpoint.host ?? ""
            pop(verified ? "选区 → " + host : "核对复制内容 → " + host, pending, button: "发送并翻译")
        }
    }

    @objc private func sendQuick() {
        guard inChat, let api = provider, !pending.isEmpty else { return }
        generation += 1
        let id = generation
        let fields = ["context":pending, "focus":pending, "task":"sentence",
                      "domain":"根据原句自动识别", "level":reader.titleOfSelectedItem ?? "零背景"]
        guard let call = try? api.request(fields) else { pop("请求失败", "请重新选句。"); return }
        pop("中译中", "正在改写选中的原句…")
        task = session.dataTask(with: call) { bytes, response, error in
            DispatchQueue.main.async {
                guard id == self.generation, self.inChat else { return }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                let message = error == nil ? Provider.display(bytes, status: status) : "请求超时或连接失败。"
                self.pop("中译中", message, button: "重新翻译")
            }
        }
        task?.resume()
    }
    var hotKey: EventHotKeyRef?
    var handler: EventHandlerRef?
    var previous: NSRunningApplication?
    var request: URLSessionDataTask?
    var revision = 0
    func applicationDidFinishLaunching(_ notification: Notification) {
        prepareQuick()
        panel.delegate = self
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.title = cloud ? "know-all · 云端预览" : "know-all · 离线示例"
        item.button?.title = "know-all"
        let menu = NSMenu()
        menu.addItem(withTitle: "API 设置…", action: #selector(settings), keyEquivalent: ",").target = self
        let pick = menu.addItem(withTitle: "微信选句翻译", action: #selector(selection), keyEquivalent: "")
        pick.target = self
        let open = menu.addItem(withTitle: "读取复制的消息", action: #selector(readMessage), keyEquivalent: "")
        open.target = self
        for (index, example) in examples.enumerated() {
            let entry = menu.addItem(withTitle: "示例 · " + String(example.prefix(18)),
                                     action: #selector(sample(_:)), keyEquivalent: "")
            entry.tag = index
            entry.target = self
        }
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
            if key.id == 2 { owner.selection() } else { owner.readMessage() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        let id = EventHotKeyID(signature: 0x4B4E4F57, id: 1)
        if status == noErr && RegisterEventHotKey(UInt32(kVK_ANSI_J), UInt32(cmdKey | shiftKey),
            id, GetApplicationEventTarget(), 0, &hotKey) == noErr {
            open.title += "    ⇧⌘J"
        }
        let selectionID = EventHotKeyID(signature: 0x4B4E4F57, id: 2)
        if status == noErr && RegisterEventHotKey(UInt32(kVK_ANSI_K), UInt32(cmdKey | shiftKey),
            selectionID, GetApplicationEventTarget(), 0, &selecting) == noErr {
            pick.title += "    ⇧⌘K"
        }
        let config = NSButton(title: "API 设置", target: self, action: #selector(settings))
        config.frame = NSMakeRect(284,354,116,30)
        panel.contentView?.addSubview(config)
        domain.addItems(withTitles: ["理科", "商科", "设计", "二次元"])
        reader.addItems(withTitles: ["零背景", "略懂"])
        for (index, control) in [domain, reader].enumerated() {
            control.frame = NSMakeRect(16 + CGFloat(index) * 130, 354, 120, 30)
            control.target = self
            control.action = #selector(change(_:))
            panel.contentView?.addSubview(control)
        }
        reader.selectItem(withTitle: defaults.string(forKey: "reader") ?? "零背景")
        addText(source, y: 218, height: 125)
        source.delegate = self
        addText(result, y: 16, height: 144)
        for (index, title) in ["单词释义", "整句改写", "换消息"].enumerated() {
            let button = NSButton(title: title, target: self, action: #selector(act(_:)))
            button.tag = index
            button.bezelStyle = .rounded
            button.frame = NSMakeRect(10 + CGFloat(index) * 133, 173, 132, 34)
            panel.contentView?.addSubview(button)
        }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, let window = self?.panel, window.isKeyWindow {
                window.close()
                return nil
            }
            if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
               let key = event.charactersIgnoringModifiers,
               let action = ["v":"paste:", "c":"copy:", "a":"selectAll:", "x":"cut:"][key],
               NSApp.sendAction(NSSelectorFromString(action), to: nil, from: nil) { return nil }
            return event
        }
        DispatchQueue.main.async { self.settings() }
    }

    func addText(_ text: NSTextView, y: CGFloat, height: CGFloat) {
        let scroll = NSScrollView(frame: NSMakeRect(16, y, 384, height))
        scroll.hasVerticalScroller = true
        text.frame = NSMakeRect(0, 0, 384, height)
        text.isEditable = false
        text.isSelectable = true
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.textContainerInset = NSMakeSize(9, 10)
        text.font = .systemFont(ofSize: 15)
        scroll.documentView = text
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 10
        scroll.layer?.masksToBounds = true
        panel.contentView?.addSubview(scroll)
    }

    @objc func readMessage() {
        guard !settingsOpen else { return }
        show(NSPasteboard.general.string(forType: .string) ?? "")
    }

    @objc func sample(_ sender: NSMenuItem) { show(examples[sender.tag]) }

    func show(_ text: String) {
        dismissQuick()
        if !NSApp.isActive { previous = NSWorkspace.shared.frontmostApplication }
        source.string = text.trimmingCharacters(in: .whitespacesAndNewlines)
        source.setSelectedRange(NSMakeRange(0, 0))
        source.scrollToBeginningOfDocument(nil)
        let first = source.string.prefix { !"。！？\n".contains($0) }.lowercased()
        let hints = [["token","gpt","接口","算法","cppn","函数"], ["毛利","融资","营收","估值"],
                     ["走查","高保真","排版","原型","送印","印厂","陷印","出血","打样"], ["我推","周边","同人","番剧"]]
        let guess = hints.firstIndex { words in words.contains { first.contains($0) } }
        domain.selectItem(at: guess ?? min(3, max(0, defaults.integer(forKey: "domain"))))
        reset()
        let point = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
            let rect = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: max(rect.minX, min(point.x + 8, rect.maxX - panel.frame.width)),
                                         y: max(rect.minY, min(point.y - panel.frame.height, rect.maxY - panel.frame.height))))
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(source)
    }

    @objc func change(_ sender: NSPopUpButton) {
        defaults.set(domain.indexOfSelectedItem, forKey: "domain")
        defaults.set(reader.titleOfSelectedItem, forKey: "reader")
        reset()
    }

    func textViewDidChangeSelection(_ notification: Notification) { reset() }

    func reset() {
        revision += 1
        request?.cancel()
        let index = max(0, domain.indexOfSelectedItem)
        let colors: [NSColor] = [.systemBlue, .systemOrange, .systemGreen, .systemPurple]
        let color = colors[index]
        panel.backgroundColor = NSColor.windowBackgroundColor.blended(withFraction: 0.12, of: color)
        source.selectedTextAttributes = [.backgroundColor: color.withAlphaComponent(0.35)]
        result.enclosingScrollView?.layer?.borderWidth = index == 2 ? 2 : 1
        result.enclosingScrollView?.layer?.borderColor = color.cgColor
        result.font = index == 0 ? .systemFont(ofSize: 15, weight: .medium) : .systemFont(ofSize: 16)
        result.string = source.string.isEmpty ? "请先复制一条文字消息，再点「换消息」。" :
            "选词后点「单词释义」，或点「整句改写」。\n未选择时默认改写第一句。"
    }

    func windowWillClose(_ notification: Notification) {
        source.string = ""
        reset()
        result.string = ""
        previous?.activate(options: [])
        previous = nil
    }

    @objc func act(_ sender: NSButton) {
        if sender.tag == 2 { readMessage(); return }
        let text = source.string
        guard !text.isEmpty else { return }
        let raw = source.selectedRange()
        guard let range = Range(raw, in: text) else { return }
        let word = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        let single = sender.tag == 0
        if single && word.isEmpty { result.string = "请先拖选一个词。"; return }
        let stops = "。！？!?\n"
        let left = text[..<range.lowerBound].lastIndex { stops.contains($0) }.map { text.index(after: $0) } ?? text.startIndex
        var right = range.upperBound
        if range.isEmpty || !stops.contains(text[text.index(before: right)]) {
            right = text[right...].firstIndex { stops.contains($0) }.map { text.index(after: $0) } ?? text.endIndex
        }
        var context = String(text[left..<right]).trimmingCharacters(in: .whitespacesAndNewlines)
        if context.isEmpty || context.unicodeScalars.count > 4000 {
            result.string = "请复制一条较短的完整消息（最多 4000 字）。"
            return
        }
        reset()
        let current = revision
        guard let api = provider else {
            result.string = offline(context, word, single, reader.indexOfSelectedItem == 0)
            return
        }
        do {
            let alert = NSAlert()
            alert.messageText = single ? "解释「" + word + "」" : "改写整句"
            alert.informativeText = "发送至 \(api.endpoint.absoluteString) · \(api.model)\n同时发送选词、任务、领域和档位。可删减或补充上下文。"
            let field = NSTextField(frame: NSMakeRect(0, 0, 340, 90))
            field.stringValue = context
            field.cell?.isScrollable = false
            field.cell?.wraps = true
            alert.accessoryView = field
            alert.addButton(withTitle: "发送")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn, revision == current else { return }
            context = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !context.isEmpty && (!single || context.contains(word)) else {
                result.string = "请保留选中的词或待改写的原文。"
                return
            }
        }
        let data = ["focus": single ? word : context, "context": context,
                    "task": single ? "word" : "sentence", "domain": domain.titleOfSelectedItem ?? "理科",
                    "level": reader.titleOfSelectedItem ?? "零背景"]
        guard let call = try? api.request(data) else { result.string = "请求编码失败"; return }
        result.string = "正在解释…"
        request = session.dataTask(with: call) { bytes, response, error in
            DispatchQueue.main.async {
                guard current == self.revision else { return }
                self.result.string = error == nil
                    ? Provider.display(bytes, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
                    : "连接失败或超时，请检查地址和网络后重试。"
                self.result.scrollToBeginningOfDocument(nil)
            }
        }
        request?.resume()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let note = Note()
app.delegate = note
app.run()
