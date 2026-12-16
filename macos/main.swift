import AppKit
import Carbon

struct Answer: Decodable {
    let text: String
    let needs_context: Bool
}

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
    let cloud = ProcessInfo.processInfo.environment["KNOW_ALL_CLOUD"] == "1"
    var hotKey: EventHotKeyRef?
    var handler: EventHandlerRef?
    var previous: NSRunningApplication?
    var request: URLSessionDataTask?
    var revision = 0
    let examples = [
        "四周要留出血，可能得改完才能送印。", "已经排好了，等印厂打样。",
        "目前token不太够用了，可能要等gpt今天的额度重置之后再继续完成工作栈的搭建",
        "这个接口要带token", "这版先别出高保真，明天走查完再收口",
        "本季毛利率下降了", "我推今天出新周边了"
    ]

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel.delegate = self
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.title = cloud ? "know-all · 云端预览" : "know-all · 离线示例"
        item.button?.title = "know-all"
        let menu = NSMenu()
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
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, _, pointer in
            guard let pointer = pointer else { return OSStatus(eventNotHandledErr) }
            Unmanaged<Note>.fromOpaque(pointer).takeUnretainedValue().readMessage()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        let id = EventHotKeyID(signature: 0x4B4E4F57, id: 1)
        if status == noErr && RegisterEventHotKey(UInt32(kVK_ANSI_J), UInt32(cmdKey | shiftKey),
            id, GetApplicationEventTarget(), 0, &hotKey) == noErr {
            open.title += "    ⇧⌘J"
        }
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
        for (index, title) in ["Single word", "Full sentence", "换消息"].enumerated() {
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
            return event
        }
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
                     ["走查","高保真","排版","原型","送印","印厂","打样"], ["我推","周边","同人","番剧"]]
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
        let selected = (source.string as NSString).substring(with: source.selectedRange())
        let hue = CGFloat(selected.utf8.reduce(0) { ($0 + Int($1)) % 360 }) / 360
        let colors: [NSColor] = [.systemBlue, .systemOrange, .systemPink,
                                 NSColor(calibratedHue: hue, saturation: 0.65, brightness: 0.85, alpha: 1)]
        let color = colors[index]
        panel.backgroundColor = NSColor.windowBackgroundColor.blended(withFraction: 0.12, of: color)
        source.selectedTextAttributes = [.backgroundColor: color.withAlphaComponent(0.35)]
        result.enclosingScrollView?.layer?.borderWidth = index == 2 ? 2 : 1
        result.enclosingScrollView?.layer?.borderColor = color.cgColor
        result.font = index == 0 ? .systemFont(ofSize: 15, weight: .medium) : .systemFont(ofSize: 16)
        result.string = source.string.isEmpty ? "请先复制一条文字消息，再点「换消息」。" :
            "拖选术语查词，或选择 Full sentence 改写所在句。\n未选择时默认改写第一句。"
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
        if cloud {
            let alert = NSAlert()
            alert.messageText = single ? "解释「" + word + "」" : "改写整句"
            alert.informativeText = "以下文字、行业和熟悉程度将发给 OpenAI。可删减上下文。"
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
        var call = URLRequest(url: URL(string: "http://127.0.0.1:18764/explain")!)
        call.httpMethod = "POST"
        call.timeoutInterval = 25
        call.setValue("application/json", forHTTPHeaderField: "Content-Type")
        call.setValue("mac", forHTTPHeaderField: "X-Know-All")
        call.httpBody = try? JSONEncoder().encode(data)
        result.string = "正在解释…"
        request = URLSession.shared.dataTask(with: call) { bytes, response, error in
            DispatchQueue.main.async {
                guard current == self.revision else { return }
                if let bytes = bytes, let answer = try? JSONDecoder().decode(Answer.self, from: bytes) {
                    self.result.string = (answer.needs_context && self.cloud ? "需要更多上下文 · " : "") + answer.text
                } else {
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    self.result.string = "请求失败（" + String(status) + "）。检查服务或密钥，点击原按钮重试。"
                }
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
