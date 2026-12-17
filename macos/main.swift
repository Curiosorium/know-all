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
        settingsOpen = true
        defer { settingsOpen = false }
        NSApp.activate(ignoringOtherApps: true)
        let box = NSAlert()
        box.messageText = "KNOW-ALL · API 设置"
        box.informativeText = "兼容 Chat Completions。仅填写可信服务的地址。密钥仅本次有效，发送前可检查原文。"
        let form = NSView(frame: NSMakeRect(0, 0, 390, 118))
        let address = NSTextField(string: provider?.endpoint.absoluteString ?? "https://api.openai.com/v1")
        let secret = NSSecureTextField(frame: .zero)
        secret.placeholderString = "API Key"
        let model = NSTextField(string: provider?.model ?? "gpt-4o-mini")
        let fields: [NSTextField] = [address, secret, model]
        for (i, field) in fields.enumerated() {
            let y = CGFloat(84 - 40*i)
            let label = NSTextField(labelWithString: ["API URL","Key","模型"][i])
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
            panel.title = cloud ? "KNOW-ALL · API" : "KNOW-ALL · 离线示例"
            item.button?.title = cloud ? "KNOW-ALL · API" : "KNOW-ALL"
            return
        }
    }

    @objc func selection() {
        guard !settingsOpen else { return }
        guard AXIsProcessTrusted() else {
            show("")
            result.string = "请在系统设置 → 隐私与安全性 → 辅助功能中允许本程序或启动它的终端。也可复制消息按 ⇧⌘J。"
            return
        }
        var focused: CFTypeRef?
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(),
              kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let element = focused, CFGetTypeID(element) == AXUIElementGetTypeID(),
              AXUIElementCopyAttributeValue(element as! AXUIElement,
              kAXSelectedTextAttribute as CFString, &value) == .success,
              let text = value as? String, !text.isEmpty else {
            show("")
            result.string = "未取得当前选区。请复制完整消息，按 ⇧⌘J 后在便签中选词。"
            return
        }
        show(text)
        source.setSelectedRange(NSRange(location: 0, length: (source.string as NSString).length))
    }

    var hotKey: EventHotKeyRef?
    var handler: EventHandlerRef?
    var previous: NSRunningApplication?
    var request: URLSessionDataTask?
    var revision = 0
    func applicationDidFinishLaunching(_ notification: Notification) {
        panel.delegate = self
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.title = cloud ? "know-all · 云端预览" : "know-all · 离线示例"
        item.button?.title = "know-all"
        let menu = NSMenu()
        menu.addItem(withTitle: "API 设置…", action: #selector(settings), keyEquivalent: ",").target = self
        let pick = menu.addItem(withTitle: "读取当前选区", action: #selector(selection), keyEquivalent: "")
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
